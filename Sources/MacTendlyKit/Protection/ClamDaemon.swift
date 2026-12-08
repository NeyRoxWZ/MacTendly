import Darwin
import Foundation

/// Moteur d'une analyse. `check` est appelé par plusieurs fils à la fois.
protocol ScanEngine: Sendable {
    func start() async throws
    /// Réponse au format de ClamAV : « chemin: OK », « chemin: Nom FOUND » ou « … ERROR ». nil si le moteur ne répond plus.
    func check(_ path: String) -> String?
    func cancel()
    /// Arrête le moteur et renvoie son pic de mémoire.
    func stop() async -> Int64?
}

/// `clamd`, lancé pour une seule analyse et arrêté avec elle. Il charge les signatures une fois et contrôle plusieurs
/// fichiers en parallèle. Il n'écoute que sur un canal local réservé à l'utilisateur, jamais sur le réseau.
final class ClamDaemon: ScanEngine, @unchecked Sendable {
    private let process: Process
    private let folder: URL
    private let database: URL
    private let options: [String]
    private let socketPath = NSTemporaryDirectory() + "mt-" + UUID().uuidString.prefix(8) + ".sock"
    private let exit: AsyncStream<Never>
    private var cleanup: Finding?

    init(process: Process, root: URL, database: URL, options: [String]) {
        self.process = process
        self.database = database
        self.options = options
        folder = root.resolvingSymlinksInPath().appendingPathComponent("run-" + UUID().uuidString)
        // waitUntilExit() peut attendre sans fin après un await : le signal de fin est plus sûr.
        let (stream, signal) = AsyncStream.makeStream(of: Never.self)
        exit = stream
        process.terminationHandler = { _ in signal.finish() }
    }

    func start() async throws {
        let fm = FileManager.default, db = folder.appendingPathComponent("db")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        cleanup = Finding(url: folder, ruleID: "antivirus-run", identity: try FileInspector.identity(atPath: folder.path), allocatedBytes: 0, risk: .safe,
                          regenerable: true, mode: .delete, preselected: false, allowedRoot: folder.deletingLastPathComponent())
        try fm.createDirectory(at: db, withIntermediateDirectories: true)
        // clamd n'accepte qu'un dossier de signatures : liens vers la base officielle, et nos règles à côté.
        for name in try fm.contentsOfDirectory(atPath: database.path) where ["cvd", "cld", "cud"].contains((name as NSString).pathExtension) {
            try fm.createSymbolicLink(at: db.appendingPathComponent(name), withDestinationURL: database.appendingPathComponent(name))
        }
        guard let rules = Antivirus.rules else { throw Antivirus.Failure.signatures }
        try rules.write(to: db.appendingPathComponent("macos.yara"))
        let conf = folder.appendingPathComponent("clamd.conf")
        // ScanImageFuzzyHash décode chaque image des PDF et archives pour reconnaître celles d'hameçonnage :
        // jusqu'à 4 Go de mémoire et 30 s par fichier mesurés, sans intérêt contre les programmes malveillants.
        let lines = ["LocalSocket " + socketPath, "LocalSocketMode 600", "DatabaseDirectory " + db.path, "Foreground yes", "MaxThreads \(Antivirus.workers)", "MaxQueue 100",
                     "FollowDirectorySymlinks no", "FollowFileSymlinks no", "SelfCheck 0", "ScanImageFuzzyHash no"] + options
        try (lines.joined(separator: "\n") + "\n").write(to: conf, atomically: true, encoding: .utf8)
        process.arguments = ["--config-file=" + conf.path]
        try process.run()
        // Le chargement des signatures prend quelques secondes.
        let limit = Date().addingTimeInterval(90)
        while send("PING") != "PONG" {
            guard process.isRunning, Date() < limit, !Task.isCancelled else { throw Antivirus.Failure.signatures }
            try await Task.sleep(for: .milliseconds(150))
        }
    }

    func check(_ path: String) -> String? { send("SCAN " + path) }

    func cancel() { if process.isRunning { process.terminate() } }

    func stop() async -> Int64? {
        let peak = process.isRunning ? Self.peak(process.processIdentifier) : nil
        if process.isRunning {
            process.terminate()
            let p = process
            // Un fichier en cours peut retarder l'arrêt : passé 3 secondes, il est forcé.
            let force = Task.detached { try await Task.sleep(for: .seconds(3)); if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
            await Task { for await _ in exit {} }.value
            force.cancel()
        }
        unlink(socketPath) // notre canal temporaire, s'il reste après un arrêt forcé
        if let cleanup { _ = FileSafety().execute([cleanup], policy: .userExplicit) }
        return peak
    }

    /// Une connexion par question. Le zéro final délimite : un nom de fichier peut contenir un retour à la ligne.
    private func send(_ command: String) -> String? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var on: Int32 = 1, wait = timeval(tv_sec: 180, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = Array(socketPath.utf8)
        guard path.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { return nil }
        let message = Array(("z" + command).utf8) + [0]
        var sent = 0
        while sent < message.count {
            let n = message.withUnsafeBytes { write(fd, $0.baseAddress! + sent, message.count - sent) }
            guard n > 0 else { return nil }
            sent += n
        }
        var reply: [UInt8] = [], buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = read(fd, &buffer, buffer.count)
            if n <= 0 { break }
            reply += buffer.prefix(n)
        }
        while reply.last == 0 || reply.last == 10 { reply.removeLast() }
        return reply.isEmpty ? nil : String(decoding: reply, as: UTF8.self)
    }

    private static func peak(_ pid: pid_t) -> Int64? {
        var usage = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return status == 0 ? Int64(clamping: usage.ri_lifetime_max_phys_footprint) : nil
    }
}
