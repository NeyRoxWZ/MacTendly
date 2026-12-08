import Darwin
import Foundation

/// Tâches de maintenance : liste fermée, commandes fixes.
public enum MaintenanceTask: String, Codable, Sendable, CaseIterable, Identifiable {
    case flushDNS, reindexSpotlight, repairHomePermissions, purgeMemory, deleteSnapshots
    public var id: String { rawValue }

    func commands(uid: uid_t) -> [(String, [String])] {
        switch self {
        case .flushDNS: [("/usr/bin/dscacheutil", ["-flushcache"]), ("/usr/bin/killall", ["-HUP", "mDNSResponder"])]
        case .reindexSpotlight: [("/usr/bin/mdutil", ["-E", "/"])]
        case .repairHomePermissions: [("/usr/sbin/diskutil", ["resetUserPermissions", "/", String(uid)])]
        case .purgeMemory: [("/usr/sbin/purge", [])]
        case .deleteSnapshots: [("/usr/bin/tmutil", ["deletelocalsnapshots", "/"])] // locaux seulement, jamais les sauvegardes
        }
    }
}

/// Ce que l'app peut demander au processus administrateur. Rien d'autre n'est possible.
public struct AdminRequest: Codable, Sendable {
    public var tasks: [MaintenanceTask] = []
    /// Filtre sur ce que les règles système retrouvent elles-mêmes : jamais une cible directe.
    public var remove: [String] = []
    public var exclusions: [String] = []
    /// Apps de /Applications appartenant à root, à rendre déplaçables vers la Corbeille.
    public var releaseApps: [String] = []
    /// Services de /Library/LaunchDaemons : identifiant → actif.
    public var daemons: [String: Bool] = [:]
    public init() {}
}

public struct AdminResponse: Codable, Sendable {
    public var failedTasks: [MaintenanceTask] = []
    public var failedDaemons: [String] = []
    public var report = OperationReport()
}

/// Côté administrateur : exécute une demande déjà typée, en revérifiant tout.
public struct AdminService {
    typealias Runner = (String, [String]) -> Int32
    let uid: uid_t
    let knowledgeBase: KnowledgeBase
    let daemonDir: String
    let run: Runner

    init(uid: uid_t, knowledgeBase: KnowledgeBase, daemonDir: String = "/Library/LaunchDaemons",
         run: @escaping Runner = { Tool.run($0, $1).status }) {
        self.uid = uid
        self.knowledgeBase = knowledgeBase
        self.daemonDir = daemonDir
        self.run = run
    }

    /// Point d'entrée de `MacTendly --admin <demande>`. Renvoie la réponse JSON, ou nil si refusé.
    public static func main(_ encoded: String) -> String? {
        guard geteuid() == 0, setuid(0) == 0, let data = Data(base64Encoded: encoded),
              let request = try? JSONDecoder().decode(AdminRequest.self, from: data),
              let kb = try? KnowledgeBase.bundled() else { return nil }
        var console = stat() // l'utilisateur de la session, constaté et non déclaré par la demande
        guard stat("/dev/console", &console) == 0, console.st_uid >= 500 else { return nil }
        let response = AdminService(uid: console.st_uid, knowledgeBase: kb).perform(request)
        return (try? JSONEncoder().encode(response)).map { String(decoding: $0, as: UTF8.self) }
    }

    func perform(_ r: AdminRequest) -> AdminResponse {
        var out = AdminResponse()
        for task in r.tasks where task.commands(uid: uid).contains(where: { run($0.0, $0.1) != 0 }) { out.failedTasks.append(task) }
        if !r.remove.isEmpty {
            let wanted = Set(r.remove)
            let found = knowledgeBase.rules.filter(\.requiresAdmin).flatMap { RuleScanner().scan($0).findings }
            out.report = FileSafety(exclusions: r.exclusions).execute(found.filter { wanted.contains($0.id) }, policy: .automatic)
        }
        r.releaseApps.forEach(release)
        for (label, enabled) in r.daemons where !setDaemon(label, enabled) { out.failedDaemons.append(label) }
        return out
    }

    /// Change le propriétaire du seul dossier .app (pas de son contenu) : suffisant pour le déplacer.
    private func release(_ path: String) {
        let url = URL(fileURLWithPath: path)
        guard url.pathExtension == "app", url.deletingLastPathComponent().path == "/Applications",
              let id = Bundle(path: path)?.bundleIdentifier, !id.hasPrefix("com.apple.") else { return }
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return }
        fchown(fd, uid, gid_t.max)
        close(fd)
    }

    private func setDaemon(_ label: String, _ enabled: Bool) -> Bool {
        guard let item = StartupItems.read(dir: daemonDir, scope: .daemon).first(where: { $0.label == label }) else { return false }
        return StartupItems.set(item, enabled: enabled, domain: "system", run: run)
    }
}

/// Côté app : macOS affiche sa propre fenêtre de mot de passe ; MacTendly ne le voit jamais.
public enum AdminClient {
    public enum Failure: Error { case cancelled, invalidSignature, failed }

    // Seuls endroits variables : le chemin de l'app et une demande en base64, tous deux protégés par « quoted form ».
    static let script = """
    on run argv
    do shell script (quoted form of item 1 of argv) & " --admin " & (quoted form of item 2 of argv) with prompt (item 3 of argv) with administrator privileges
    end run
    """

    public static func run(_ request: AdminRequest, prompt: String) async throws -> AdminResponse {
        // Ne jamais donner les droits administrateur à une app modifiée.
        guard let exe = Bundle.main.executablePath, UpdateInstaller.signingInfo(Bundle.main.bundleURL) != nil else { throw Failure.invalidSignature }
        let encoded = try JSONEncoder().encode(request).base64EncodedString()
        let result = await Task.detached { Tool.run("/usr/bin/osascript", ["-e", script, exe, encoded, prompt]) }.value
        // shortcut: osascript renvoie 1 pour une annulation comme pour une erreur, à distinguer si des échecs réels apparaissent.
        guard result.status == 0 else { throw Failure.cancelled }
        guard let response = try? JSONDecoder().decode(AdminResponse.self, from: Data(result.output.utf8)) else { throw Failure.failed }
        return response
    }
}
