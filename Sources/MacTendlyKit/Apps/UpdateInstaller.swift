import CryptoKit
import Foundation
import Security

/// Installe une mise à jour Sparkle ou Homebrew après des vérifications strictes. Ne remplace jamais une app
/// signée par un binaire non vérifié : en cas de doute, refus et l'app installée reste intacte.
public struct UpdateInstaller: Sendable {
    public enum Failure: Error, Equatable, Sendable {
        case notInstallable
        case download(String)
        case badSignature
        case checksumMismatch
        case unsupportedArchive
        case noAppInArchive
        case codeSignatureInvalid
        case teamMismatch(expected: String?, found: String?)
        case bundleIDMismatch
        case versionNotNewer
        case incompatibleArchitecture
        case gatekeeperRejected
        case replaceFailed(String)
    }

    /// Dossier de travail privé (jamais le dossier Téléchargements de l'utilisateur).
    let workRoot: URL
    /// Mise à la Corbeille de l'ancienne version ; renvoie son nouvel emplacement (pour le retour arrière).
    let trash: @Sendable (URL) throws -> URL?
    private static let replacementLock = NSLock()

    public init(workRoot: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("MacTendly/Updates"),
                trash: @escaping @Sendable (URL) throws -> URL? = { url in
                    var result: NSURL?
                    try FileManager.default.trashItem(at: url, resultingItemURL: &result)
                    return result as URL?
                }) {
        self.workRoot = workRoot
        self.trash = trash
    }

    /// Télécharge, vérifie, puis remplace. L'app doit être quittée avant.
    public func install(_ update: AppUpdate) async throws {
        try await run(update, replacing: true)
    }

    /// Essai à blanc : téléchargement et toutes les vérifications, sans rien remplacer.
    /// Renvoie la version vérifiée.
    public func dryRun(_ update: AppUpdate) async throws -> String {
        try await run(update, replacing: false)
    }

    @discardableResult
    private func run(_ update: AppUpdate, replacing: Bool) async throws -> String {
        guard update.isInstallable, let url = update.download else { throw Failure.notInstallable }
        let installed = URL(fileURLWithPath: update.app.path)
        let original = try FileInspector.identity(atPath: installed.path)
        guard original.kind == .directory else { throw Failure.notInstallable }
        try FileManager.default.createDirectory(at: workRoot, withIntermediateDirectories: true)
        let work = try Self.makeWorkDirectory(in: workRoot.resolvingSymlinksInPath())
        defer { Self.discard(work) }

        let archive = work.url.appendingPathComponent("update").appendingPathExtension(url.pathExtension)
        let session = UpdateTransport.session()
        defer { session.finishTasksAndInvalidate() }
        do {
            let (tmp, response) = try await session.download(from: url)
            guard UpdateTransport.accepts(response) else { throw URLError(.badServerResponse) }
            try FileManager.default.moveItem(at: tmp, to: archive)
        } catch {
            throw Failure.download(error.localizedDescription)
        }
        let candidate = try prepare(archive: archive, update: update, in: work.url)
        let version = Bundle(url: candidate)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        if replacing { try replace(installed: installed, with: candidate, original: original) }
        return version
    }

    /// Toutes les vérifications, sans rien modifier hors du dossier de travail. Renvoie l'app vérifiée.
    func prepare(archive: URL, update: AppUpdate, in work: URL) throws -> URL {
        if update.source == .homebrew {
            guard let digest = HomebrewCatalog.digest(update.sha256),
                  Self.matchesSHA256(archive, expected: digest) else { throw Failure.checksumMismatch }
        }
        // 1. Signature EdDSA de l'éditeur (si l'app en déclare la clé, elle est obligatoire).
        let publicKey = Bundle(path: update.app.path)?.object(forInfoDictionaryKey: "SUPublicEDKey") as? String
        if let publicKey {
            guard let sig = update.edSignature, Self.verifyEdDSA(file: archive, signature: sig, publicKey: publicKey) else {
                throw Failure.badSignature
            }
        }
        // 2. Extraction (zip ou dmg), en lecture seule pour le dmg.
        let app = try extract(archive, into: work.appendingPathComponent("extracted"))
        // 3. Signature de code, même éditeur, même identifiant, version plus récente.
        let installed = Self.signingInfo(URL(fileURLWithPath: update.app.path))
        guard let found = Self.signingInfo(app) else { throw Failure.codeSignatureInvalid }
        guard found.team != nil, found.team == installed?.team else { throw Failure.teamMismatch(expected: installed?.team, found: found.team) }
        guard let bundle = Bundle(url: app), bundle.bundleIdentifier == update.app.bundleID else { throw Failure.bundleIDMismatch }
        let newBuild = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        guard UpdateChecker.isNewer(newBuild, than: update.app.build) else { throw Failure.versionNotNewer }
        if update.source == .homebrew {
            let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            guard UpdateChecker.isNewer(version, than: update.app.version) else { throw Failure.versionNotNewer }
            let native = HomebrewCatalog.Platform.current.architecture == .arm ? "arm64" : "x86_64"
            guard let executable = bundle.executablePath,
                  AppInventory.architectures(executable).contains(native) else { throw Failure.incompatibleArchitecture }
        }
        // 4. Gatekeeper (notarisation).
        guard Self.run("/usr/sbin/spctl", ["--assess", "--type", "execute", app.path]) == 0 else { throw Failure.gatekeeperRejected }
        return app
    }

    func extract(_ archive: URL, into dir: URL) throws -> URL {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        switch archive.pathExtension.lowercased() {
        case "zip":
            guard Self.run("/usr/bin/ditto", ["-x", "-k", archive.path, dir.path]) == 0 else { throw Failure.unsupportedArchive }
        case "dmg":
            let mount = dir.appendingPathComponent("mount")
            try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
            guard Self.run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, archive.path]) == 0
            else { throw Failure.unsupportedArchive }
            defer { _ = Self.run("/usr/bin/hdiutil", ["detach", "-force", mount.path]) }
            guard let app = Self.findApp(in: mount) else { throw Failure.noAppInArchive }
            let copy = dir.appendingPathComponent(app.lastPathComponent)
            guard Self.run("/usr/bin/ditto", [app.path, copy.path]) == 0 else { throw Failure.unsupportedArchive }
            return copy
        default:
            throw Failure.unsupportedArchive
        }
        guard let app = Self.findApp(in: dir) else { throw Failure.noAppInArchive }
        return app
    }

    /// Remplacement : l'ancienne version va à la Corbeille (via FileSafety), la nouvelle prend sa place.
    /// Si la mise en place échoue, l'ancienne est remise depuis la Corbeille.
    func replace(installed: URL, with candidate: URL, original: FileIdentity? = nil) throws {
        try Self.replacementLock.withLock {
            let parent = installed.deletingLastPathComponent()
            let box = TrashBox()
            let trash = self.trash
            let safety = FileSafety(trasher: { url in box.set(try trash(url)) })
            let identity = try original ?? FileInspector.identity(atPath: installed.path)
            guard identity.kind == .directory else { throw Failure.notInstallable }
            let finding = Finding(url: installed, ruleID: "update", identity: identity, allocatedBytes: 0,
                                  risk: .manual, regenerable: false, mode: .trash, preselected: false, allowedRoot: parent)
            try safety.validate(finding, policy: .userExplicit)
            let work = try Self.makeWorkDirectory(in: parent)
            defer { Self.discard(work) }
            let staged = work.url.appendingPathComponent(installed.lastPathComponent)
            guard Self.run("/usr/bin/ditto", [candidate.path, staged.path]) == 0 else { throw Failure.replaceFailed("copie") }
            let report = safety.execute([finding], policy: .userExplicit)
            if let error = report.failures.first {
                if let old = box.url { try? FileManager.default.moveItem(at: old, to: installed) }
                throw Failure.replaceFailed("\(error.reason)")
            }
            do {
                try FileManager.default.moveItem(at: staged, to: installed)
            } catch {
                if let old = box.url { try? FileManager.default.moveItem(at: old, to: installed) }
                throw Failure.replaceFailed(error.localizedDescription)
            }
        }
    }

    // MARK: Outils

    static func findApp(in dir: URL) -> URL? {
        let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        let apps = items.filter {
            $0.pathExtension.lowercased() == "app" && (try? FileInspector.identity(atPath: $0.path))?.kind == .directory
        }
        return apps.count == 1 ? apps.first : nil
    }

    static func matchesSHA256(_ file: URL, expected: String) -> Bool {
        guard let digest = HomebrewCatalog.digest(expected), let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        var hash = SHA256()
        do {
            while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty { hash.update(data: chunk) }
        } catch { return false }
        return hash.finalize().map { String(format: "%02x", $0) }.joined() == digest
    }

    private static func makeWorkDirectory(in parent: URL) throws -> Finding {
        let url = parent.appendingPathComponent(".mactendly-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        let identity = try FileInspector.identity(atPath: url.path)
        return Finding(url: url, ruleID: "update-work", identity: identity, allocatedBytes: 0, risk: .safe,
                       regenerable: true, mode: .delete, preselected: false, allowedRoot: parent)
    }

    private static func discard(_ work: Finding) {
        _ = FileSafety().execute([work], policy: .userExplicit)
    }

    /// Signature EdDSA (Ed25519) du fichier, clé publique et signature en base64 (format Sparkle).
    public static func verifyEdDSA(file: URL, signature: String, publicKey: String) -> Bool {
        guard let keyData = Data(base64Encoded: publicKey), let sig = Data(base64Encoded: signature),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
              let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return false }
        return key.isValidSignature(sig, for: data)
    }

    /// Signature de code valide (toutes architectures) et son Team ID.
    static func signingInfo(_ app: URL) -> (team: String?, id: String?)? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate), nil) == errSecSuccess
        else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return nil }
        return (dict[kSecCodeInfoTeamIdentifier as String] as? String, dict[kSecCodeInfoIdentifier as String] as? String)
    }

    @discardableResult
    static func run(_ tool: String, _ args: [String]) -> Int32 { Tool.run(tool, args).status }
}

private final class TrashBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: URL?
    var url: URL? { lock.withLock { value } }
    func set(_ u: URL?) { lock.withLock { value = u } }
}
