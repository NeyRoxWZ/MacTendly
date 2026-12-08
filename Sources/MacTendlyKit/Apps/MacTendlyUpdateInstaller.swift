import CoreServices
import Darwin
import Foundation
import Security

/// Télécharge et valide une mise à jour avant que l'application ne prépare sa relance.
public struct MacTendlyUpdateInstaller: Sendable {
    public enum Failure: Error, Equatable, Sendable {
        case invalidInstallation
        case badDownload
        case invalidSignature
        case incompatibleVersion
        case relaunchFailed
        case rollbackFailed(URL)
    }

    private static let bundleID = "app.mactendly.MacTendly"
    private static let assetHosts: Set<String> = ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"]
    private static let signingFlags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)

    public init() {}

    public func prepare(_ release: MacTendlyReleaseChecker.Release, replacing installed: URL,
                        installedVersion: String) async throws -> PreparedUpdate {
        let parent = installed.deletingLastPathComponent()
        let original = try Self.finding(for: installed, in: parent)
        try FileSafety().validate(original, policy: .userExplicit)
        guard let bundle = Bundle(url: installed), bundle.bundleIdentifier == Self.bundleID,
              bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == installedVersion,
              MacTendlyReleaseChecker.isVersion(installedVersion),
              MacTendlyReleaseChecker.isVersion(release.version),
              UpdateChecker.isNewer(release.version, than: installedVersion) else { throw Failure.invalidInstallation }
        // Créé sur le même volume que l'application afin de permettre un échange atomique.
        let work = try UpdateInstaller.makeWorkDirectory(in: parent)
        do {
            let archive = try await Self.download(release, into: work.url)
            let staged = try UpdateInstaller(workRoot: work.url).extract(archive, into: work.url.appendingPathComponent("extracted"))
            try Self.validateCandidate(staged, replacing: installed, version: release.version)
            try Self.quarantine(staged, from: release)
            let candidate = try Self.finding(for: staged, in: work.url)
            return PreparedUpdate(installed: original, candidate: candidate, work: work)
        } catch {
            UpdateInstaller.discard(work)
            throw error
        }
    }

    private static func download(_ release: MacTendlyReleaseChecker.Release, into work: URL) async throws -> URL {
        let session = UpdateTransport.session(hosts: assetHosts)
        defer { session.finishTasksAndInvalidate() }
        let (checksumFile, checksumResponse) = try await session.download(from: release.archive.appendingPathExtension("sha256"))
        guard acceptsAsset(checksumResponse),
              let size = try checksumFile.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 1024,
              let checksum = digest(in: try Data(contentsOf: checksumFile), archiveName: release.archiveName) else {
            throw Failure.badDownload
        }
        let (download, response) = try await session.download(from: release.archive)
        guard acceptsAsset(response), UpdateInstaller.matchesSHA256(download, expected: checksum) else {
            throw Failure.badDownload
        }
        let archive = work.appendingPathComponent(release.archiveName)
        try FileManager.default.moveItem(at: download, to: archive)
        return archive
    }

    private static func acceptsAsset(_ response: URLResponse) -> Bool {
        UpdateTransport.accepts(response) && response.url?.host.map { assetHosts.contains($0.lowercased()) } == true
    }

    static func digest(in data: Data, archiveName: String) -> String? {
        guard let line = String(data: data, encoding: .utf8) else { return nil }
        let fields = line.split(whereSeparator: \.isWhitespace)
        guard fields.count == 2, fields[1] == archiveName else { return nil }
        return HomebrewCatalog.digest(String(fields[0]))
    }

    static func validateCandidate(_ candidate: URL, replacing installed: URL, version: String) throws {
        let original = try signedCode(installed)
        let replacement = try signedCode(candidate)
        var requirement: SecRequirement?
        guard original.certificate == replacement.certificate,
              SecCodeCopyDesignatedRequirement(original.code, [], &requirement) == errSecSuccess,
              let requirement,
              SecStaticCodeCheckValidity(replacement.code, signingFlags, requirement) == errSecSuccess else {
            throw Failure.invalidSignature
        }
        let native = HomebrewCatalog.Platform.current.architecture == .arm ? "arm64" : "x86_64"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let currentOS = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        guard let bundle = Bundle(url: candidate), bundle.bundleIdentifier == bundleID,
              bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version,
              let executable = bundle.executablePath, AppInventory.architectures(executable).contains(native),
              let minimumOS = bundle.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String,
              !UpdateChecker.isNewer(minimumOS, than: currentOS) else { throw Failure.incompatibleVersion }
    }

    private static func signedCode(_ url: URL) throws -> (code: SecStaticCode, certificate: Data) {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, signingFlags, nil) == errSecSuccess,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dictionary = info as? [String: Any],
              let leaf = (dictionary[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first else {
            throw Failure.invalidSignature
        }
        return (code, SecCertificateCopyData(leaf) as Data)
    }

    /// Conserve le contrôle de macOS lors de l'ouverture du code téléchargé.
    private static func quarantine(_ candidate: URL, from release: MacTendlyReleaseChecker.Release) throws {
        var url = candidate
        var values = try url.resourceValues(forKeys: [.quarantinePropertiesKey])
        if values.quarantineProperties?.isEmpty != false {
            values.quarantineProperties = [
                kLSQuarantineAgentNameKey as String: "MacTendly",
                kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload,
                kLSQuarantineOriginURLKey as String: release.page,
                kLSQuarantineDataURLKey as String: release.archive,
            ]
            try url.setResourceValues(values)
        }
    }

    static func finding(for bundle: URL, in root: URL) throws -> Finding {
        let identity = try FileInspector.identity(atPath: bundle.path)
        guard identity.kind == .directory, bundle.pathExtension == "app" else { throw Failure.invalidInstallation }
        return Finding(url: bundle, ruleID: "mactendly-update", identity: identity, allocatedBytes: 0,
                       risk: .manual, regenerable: false, mode: .trash, preselected: false, allowedRoot: root)
    }

    public struct PreparedUpdate: Sendable {
        let installed: Finding
        let candidate: Finding
        let work: Finding

        public func discard() { UpdateInstaller.discard(work) }

        @MainActor
        public func installAndRelaunch(open: @MainActor (URL) async throws -> Void) async throws {
            let parent = installed.url.deletingLastPathComponent()
            let directory = Darwin.open(parent.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            defer { if directory >= 0 { close(directory) } }
            // Un échec du premier échange laisse la version installée à sa place.
            do {
                guard directory >= 0, flock(directory, LOCK_EX | LOCK_NB) == 0 else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                try FileSafety().validate(installed, policy: .userExplicit)
                try FileSafety().validate(candidate, policy: .userExplicit)
                try exchange()
            } catch {
                discard()
                throw error
            }
            do {
                try await open(installed.url)
            } catch {
                do {
                    try restoreOriginal()
                } catch {
                    throw Failure.rollbackFailed(candidate.url)
                }
                discard()
                throw Failure.relaunchFailed
            }
            discard()
        }

        private func exchange() throws {
            guard renameatx_np(AT_FDCWD, installed.url.path, AT_FDCWD, candidate.url.path, UInt32(RENAME_SWAP)) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }

        private func restoreOriginal() throws {
            guard try FileInspector.identity(atPath: candidate.url.path).matches(installed.identity),
                  FileInspector.canonicalPath(installed.url.path) == installed.url.path,
                  FileInspector.canonicalPath(candidate.url.path) == candidate.url.path else {
                throw Failure.rollbackFailed(candidate.url)
            }
            let current: FileIdentity
            do {
                current = try FileInspector.identity(atPath: installed.url.path)
            } catch FileSafetyError.notFound {
                // L’utilisateur peut avoir choisi la Corbeille dans l’alerte de macOS.
                guard renameatx_np(AT_FDCWD, candidate.url.path, AT_FDCWD, installed.url.path, UInt32(RENAME_EXCL)) == 0 else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                return
            }
            guard current.matches(candidate.identity) else { throw Failure.rollbackFailed(candidate.url) }
            try exchange()
        }
    }
}
