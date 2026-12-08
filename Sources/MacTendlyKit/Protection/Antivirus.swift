import CryptoKit
import Darwin
import Foundation

public struct Threat: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    /// Nom donné par la signature (ClamAV ou règle YARA).
    public let name: String
    public var isPotentiallyUnwanted: Bool { name.lowercased().hasPrefix("pua.") }

    /// Ce qui part en quarantaine : l'app entière si le fichier est dans une app, sinon le fichier.
    public var target: String { path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" } ?? path }
}

public struct AntivirusScan: Sendable {
    public var threats: [Threat] = []
    /// Fichiers contrôlés, y compris ceux déjà vérifiés et inchangés.
    public var scanned = 0
    /// Déjà trouvés sains depuis moins de 7 jours et inchangés : non relus.
    public var reused = 0
    /// Illisibles ou trop gros : jamais comptés comme sains.
    public var skipped = 0
    public var cancelled = false
    public var failed = false
    public internal(set) var elapsedSeconds: TimeInterval?
    public internal(set) var peakEngineBytes: Int64?
    public var defaultSelectedThreatIDs: Set<String> { Set(threats.filter { !$0.isPotentiallyUnwanted }.map(\.id)) }
    public init() {}
}

/// Antivirus à la demande : ClamAV officiel, installé dans le dossier de MacTendly seulement si
/// l'utilisateur l'active. Ne tourne que pendant une analyse.
public struct Antivirus: Sendable {
    public enum Failure: Error { case download, checksum, extraction, signatures }
    public enum Mode: String, CaseIterable, Sendable { case quick, intermediate, full }

    static let version = "1.4.7" // branche à support long
    static let package = URL(string: "https://github.com/Cisco-Talos/clamav/releases/download/clamav-1.4.7/clamav-1.4.7.macos.universal.pkg")!
    static let checksum = "283368d9c4c3a44308caf3ed1924cc88612d5a0513301f1b0a199379c96613e1"
    /// Au-delà, ClamAV est très lent et gourmand (3 Go mesurés avec 500 Mo) : ces fichiers sont comptés « non analysés ».
    static func maxFileSize(_ mode: Mode) -> Int64 { (mode == .full ? 250 : 100) * 1_048_576 }

    /// Fichiers contrôlés en même temps.
    static var workers: Int { min(8, max(2, ProcessInfo.processInfo.activeProcessorCount)) }
    /// Un gros fichier peut demander plusieurs centaines de Mo au moteur : quatre à la fois au plus.
    static let heavySize: Int64 = 12 * 1_048_576
    static let heavyWorkers = 4
    /// Règles YARA de `rules/macos.yara`, livrées compressées : en clair, elles contiennent ce qu'elles recherchent,
    /// et MacTendly ou son DMG passerait pour un virus aux yeux des antivirus, le nôtre compris.
    static let rules: Data? = Bundle.module.url(forResource: "macos.yara", withExtension: "lzfse")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? (($0 as NSData).decompressed(using: .lzfse) as Data) }

    /// Types qui peuvent porter un programme malveillant. Les autres sont jugés sur leur contenu.
    static let riskyExtensions: Set<String> = [
        "dmg", "pkg", "mpkg", "iso", "zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "jar", "sh", "command", "tool", "py", "rb", "pl", "js",
        "scpt", "applescript", "terminal", "mobileconfig", "plist", "dylib", "so", "doc", "docm", "xls", "xlsm", "ppt", "pptm", "rtf", "pdf", "html", "htm", "exe", "apk",
    ]

    /// Dans une app, ce sont des pages d'aide, par dizaines de milliers : l'analyse rapide les laisse.
    static let appContent: Set<String> = ["html", "htm", "pdf", "rtf"]

    /// Programme macOS (sauf fichier intermédiaire de compilation), script, archive, installeur ou exécutable Windows.
    /// `isExecutable` : un fichier texte marqué exécutable est aussi un script. Une image copiée d'une clé USB porte la même marque, sans rien lancer.
    static func isProgram(_ path: String, isExecutable: Bool = false) -> Bool {
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return true } // illisible : ClamAV le signalera
        defer { close(fd) }
        var b = [UInt8](repeating: 0, count: 16)
        let n = read(fd, &b, 16)
        guard n >= 2 else { return false }
        b.removeLast(16 - n)
        if isExecutable && b.allSatisfy({ (9...13).contains($0) || (32...126).contains($0) }) { return true }
        if b.starts(with: [0x23, 0x21]) || b.starts(with: [0x4D, 0x5A]) || b.starts(with: [0x50, 0x4B, 3, 4]) || b.starts(with: Array("xar!".utf8)) { return true }
        if b.starts(with: [0xCA, 0xFE, 0xBA, 0xBE]) || b.starts(with: [0xCA, 0xFE, 0xBA, 0xBF]) { return true }
        // Mach-O : le type est au 13e octet ; 1 = fichier objet, qui ne se lance pas.
        guard b.count == 16, b[0] == 0xCF || b[0] == 0xCE, b[1...3].elementsEqual([0xFA, 0xED, 0xFE]) else { return false }
        return b[12] != 1
    }

    public let root: URL

    /// Moteur de remplacement, pour les tests.
    var makeEngine: (@Sendable ([String]) -> ScanEngine)?

    public init(root: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacTendly/Antivirus")) {
        self.root = root
    }

    private var bin: URL { root.appendingPathComponent("bin") }
    private var lib: URL { root.appendingPathComponent("lib") }
    private var database: URL { root.appendingPathComponent("db") }

    public static var engineName: String { "ClamAV \(version)" }
    /// Le binaire officiel exige macOS 14.8.
    public static var isSupported: Bool { ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 14, minorVersion: 8, patchVersion: 0)) }

    public var isInstalled: Bool { FileManager.default.isExecutableFile(atPath: bin.path + "/clamd") && signaturesDate != nil }

    public var signaturesDate: Date? {
        ["daily.cvd", "daily.cld"].compactMap { try? FileManager.default.attributesOfItem(atPath: database.path + "/" + $0)[.modificationDate] as? Date }.max()
    }

    // MARK: Installation

    public func install() async throws {
        let fm = FileManager.default
        let work = root.appendingPathComponent("install-" + UUID().uuidString)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let pkg = work.appendingPathComponent("clamav.pkg")
        do {
            let (tmp, response) = try await URLSession.shared.download(from: Self.package)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.download }
            try fm.moveItem(at: tmp, to: pkg)
        } catch { throw Failure.download }
        guard Self.sha256(pkg) == Self.checksum else { throw Failure.checksum }
        let out = work.appendingPathComponent("x")
        guard Tool.run("/usr/sbin/pkgutil", ["--expand-full", pkg.path, out.path]).status == 0 else { throw Failure.extraction }
        let payload = { (part: String) in out.appendingPathComponent("clamav-\(Self.version).macos.universal-\(part).pkg/Payload/usr/local/clamav") }
        let newBin = work.appendingPathComponent("bin")
        try fm.createDirectory(at: newBin, withIntermediateDirectories: true)
        for (source, tool) in [("sbin/clamd", "clamd"), ("bin/freshclam", "freshclam")] {
            let dest = newBin.appendingPathComponent(tool)
            try fm.copyItem(at: payload("programs").appendingPathComponent(source), to: dest)
            // Resigné localement : la signature d'origine interdit de charger ses bibliothèques hors de /usr/local.
            guard Tool.run("/usr/bin/codesign", ["--force", "--sign", "-", dest.path]).status == 0 else { throw Failure.extraction }
        }
        // Seules les bibliothèques dynamiques servent : 400 Mo de bibliothèques de développement en moins.
        let newLib = payload("libraries").appendingPathComponent("lib")
        for f in try fm.contentsOfDirectory(at: newLib, includingPropertiesForKeys: nil) where f.pathExtension != "dylib" { try fm.removeItem(at: f) }
        for (new, old) in [(newBin, bin), (newLib, lib)] {
            try? fm.removeItem(at: old)
            try fm.moveItem(at: new, to: old)
        }
        try await updateSignatures()
    }

    /// Serveurs officiels de ClamAV ; freshclam vérifie lui-même la signature des bases.
    public func updateSignatures() async throws {
        try FileManager.default.createDirectory(at: database, withIntermediateDirectories: true)
        let conf = root.appendingPathComponent("freshclam.conf")
        try "DatabaseMirror database.clamav.net\n".write(to: conf, atomically: true, encoding: .utf8)
        let process = process("freshclam", ["--config-file=" + conf.path, "--datadir=" + database.path, "--quiet"])
        let ok = await Task.detached { () -> Bool in
            do { try process.run() } catch { return false }
            process.waitUntilExit()
            return process.terminationStatus == 0
        }.value
        guard ok, signaturesDate != nil else { throw Failure.signatures }
        // La date affichée est celle de la dernière vérification réussie.
        for name in ["daily.cvd", "daily.cld"] {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: database.path + "/" + name)
        }
    }

    public func uninstall() throws {
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }

    // MARK: Analyse

    /// Dossiers ou fichiers choisis : tout leur contenu.
    public func scan(_ paths: [String], mode: Mode = .full, exclusions: [String] = [], detectUnwantedApps: Bool = false, background: Bool = false,
                     progress: @escaping @Sendable (Double, String) -> Void = { _, _ in }) async -> AntivirusScan {
        await scan(paths.map { ScanZone($0) }, mode: mode, exclusions: exclusions, detectUnwantedApps: detectUnwantedApps, background: background, progress: progress)
    }

    /// `background` : lancée sans l'utilisateur, l'analyse se fait discrète (priorité basse, deux fichiers à la fois).
    public func scan(_ zones: [ScanZone], mode: Mode, exclusions: [String] = [], detectUnwantedApps: Bool = false, background: Bool = false,
                     progress: @escaping @Sendable (Double, String) -> Void = { _, _ in }) async -> AntivirusScan {
        var result = AntivirusScan()
        let start = ProcessInfo.processInfo.systemUptime
        let (found, skipped) = files(in: zones, mode: mode, exclusions: exclusions)
        result.skipped = skipped
        let limit = Self.maxFileSize(mode)
        let options = ["MaxFileSize \(limit)", "MaxScanSize \(limit)"] + (detectUnwantedApps ? ["DetectPUA yes"] : [])
        let rulesID = Self.rules.map(Self.sha256) ?? ""
        var verified = VerifiedFiles(url: root.appendingPathComponent("verified.bin"), context: [Self.version, rulesID, "\(detectUnwantedApps)"].joined(separator: "|"))
        let known = mode == .full ? [] : found.filter(verified.contains)
        let knownPaths = Set(known.map(\.path))
        let list = known.isEmpty ? found : found.filter { !knownPaths.contains($0.path) }
        result.reused = known.count
        result.scanned = known.count
        guard !list.isEmpty, !Task.isCancelled else {
            result.cancelled = Task.isCancelled
            result.elapsedSeconds = ProcessInfo.processInfo.systemUptime - start
            return result
        }
        let engine = makeEngine?(options) ?? ClamDaemon(process: process("clamd", [], background: background), root: root, database: database, options: options)
        let tally = Tally(sizes: list.map(\.size), rulesID: rulesID, progress: progress)
        await withTaskCancellationHandler {
            do {
                try await engine.start()
                await withCheckedContinuation { done in
                    DispatchQueue.global(qos: background ? .utility : .userInitiated).async {
                        DispatchQueue.concurrentPerform(iterations: background ? 2 : Self.workers) { worker in
                            while let i = tally.next(heavy: worker < (background ? 1 : Self.heavyWorkers)) { tally.record(i, list[i].path, engine.check(list[i].path)) }
                        }
                        done.resume()
                    }
                }
            } catch { result.failed = true }
        } onCancel: { tally.cancel(); engine.cancel() }
        result.peakEngineBytes = await engine.stop()
        result.cancelled = Task.isCancelled
        result.scanned += tally.answered
        result.skipped += tally.errors
        result.threats = tally.threats.filter { detectUnwantedApps || !$0.isPotentiallyUnwanted }.sorted { $0.path < $1.path }
        // Un moteur arrêté en route, ou qui n'a rien pu lire, ne prouve rien.
        if !result.cancelled && (tally.silent > 0 || tally.answered == 0) { result.failed = true }
        for i in tally.clean { verified.insert(list[i]) }
        if !tally.clean.isEmpty { verified.save() }
        result.elapsedSeconds = ProcessInfo.processInfo.systemUptime - start
        return result
    }

    /// « /chemin/fichier: Nom-De-Signature FOUND »
    static func threat(_ line: String) -> Threat? {
        guard line.hasSuffix(" FOUND"), let sep = line.range(of: ": ", options: .backwards) else { return nil }
        return Threat(path: String(line[..<sep.lowerBound]), name: String(line[sep.upperBound...].dropLast(6)))
    }

    private func process(_ tool: String, _ args: [String], background: Bool = true) -> Process {
        let p = Process()
        p.executableURL = bin.appendingPathComponent(tool)
        p.arguments = args
        p.environment = ["DYLD_LIBRARY_PATH": lib.path, "LANG": "en_US.UTF-8", "HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory()]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.qualityOfService = background ? .utility : .userInitiated
        return p
    }

    static func sha256(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return sha256(data)
    }

    static func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}

/// Répartit les fichiers entre les fils et rassemble les réponses.
private final class Tally: @unchecked Sendable {
    private let lock = NSLock()
    private let total: Int
    private let rulesID: String
    private let progress: @Sendable (Double, String) -> Void
    private var light: [Int]
    private var heavy: [Int]
    private var stopped = false
    private(set) var answered = 0
    private(set) var errors = 0
    /// Questions restées sans réponse : moteur arrêté.
    private(set) var silent = 0
    private(set) var threats: [Threat] = []
    private(set) var clean: [Int] = []

    init(sizes: [Int64], rulesID: String, progress: @escaping @Sendable (Double, String) -> Void) {
        total = sizes.count
        light = sizes.indices.filter { sizes[$0] < Antivirus.heavySize }.reversed()
        heavy = sizes.indices.filter { sizes[$0] >= Antivirus.heavySize }
        self.progress = progress
        self.rulesID = rulesID
    }

    func cancel() { lock.withLock { stopped = true } }

    /// Les fils chargés des gros fichiers commencent par eux, puis aident les autres.
    func next(heavy takesHeavy: Bool) -> Int? {
        lock.withLock { stopped ? nil : (takesHeavy ? heavy.popLast() : nil) ?? light.popLast() }
    }

    func record(_ i: Int, _ path: String, _ reply: String?) {
        // Copie en clair de nos propres règles (code source, ancienne version) : reconnue à son contenu exact, jamais à son nom.
        let reply = reply?.hasSuffix(" FOUND") == true && !rulesID.isEmpty && Antivirus.sha256(URL(fileURLWithPath: path)) == rulesID ? path + ": OK" : reply
        let report: Double? = lock.withLock {
            guard let reply else {
                silent += 1
                stopped = true
                return nil
            }
            if let t = Antivirus.threat(reply) { threats.append(Threat(path: path, name: t.name)); answered += 1 }
            else if reply.hasSuffix(": OK") { clean.append(i); answered += 1 }
            else { errors += 1 }
            let done = answered + errors
            return done % 25 == 0 || done == total ? Double(done) / Double(total) : nil
        }
        if let report { progress(report, path) }
    }
}
