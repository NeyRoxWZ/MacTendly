import AppKit
import MacTendlyKit
import SwiftUI

/// Mesures du menu. Aucune tant que le menu est fermé, sauf un test de débit déjà lancé : il se termine et son résultat est gardé.
@MainActor
final class MenuModel: ObservableObject {
    static let shared = MenuModel()
    /// Tuile dont le détail est ouvert. Un test de débit non consulté garde le sien à la réouverture.
    @Published var detail: MenuTile?
    /// Résultat arrivé panneau fermé, à montrer à la prochaine ouverture.
    private var unseenSpeed = false
    var keepsSpeed: Bool {
        defer { unseenSpeed = false }
        return detail == .network && (isTestingSpeed || unseenSpeed)
    }
    @Published private(set) var cores: [Double] = []
    @Published private(set) var memory = MemoryUsage.now()
    @Published private(set) var battery = BatteryInfo.now()
    @Published private(set) var volumes: [VolumeInfo] = []
    @Published private(set) var down = 0.0
    @Published private(set) var up = 0.0
    @Published private(set) var wifi: WiFi.Security?
    @Published private(set) var devices: [ConnectedDevice]?
    @Published private(set) var issues: [HealthIssue]?
    @Published private(set) var diskHealthy: Bool?
    /// Une valeur par seconde, une minute au plus.
    @Published private(set) var userLoad: [Double] = []
    @Published private(set) var systemLoad: [Double] = []
    @Published private(set) var downHistory: [Double] = []
    @Published private(set) var upHistory: [Double] = []
    @Published private(set) var byCPU: [RunningApp] = []
    @Published private(set) var byMemory: [RunningApp] = []
    @Published private(set) var folders: Folders?
    @Published private(set) var isMeasuringFolders = false
    private var foldersDate = Date.distantPast
    @Published private(set) var trash: Int64?
    @Published private(set) var speed: SpeedTest?
    @Published private(set) var isTestingSpeed = false
    @Published private(set) var speedFailed = false

    struct Folders: Sendable { let desktop, downloads, applications, documents: Int64 }
    struct RunningApp: Identifiable {
        let id: pid_t
        let name: String
        let icon: NSImage
        let memory: Int64
        /// En % d'un cœur.
        let cpu: Double
    }

    let macName = SystemInfo.modelName
    let chip = SystemInfo.chip
    /// Vrais disques et clés, sans les images disque ouvertes.
    var externalDisks: [VolumeInfo] { volumes.filter { externalPaths.contains($0.path) } }
    private var externalPaths: Set<String> = []
    var disk: VolumeInfo? { volumes.first { $0.path == "/" } }
    static var antivirusLabel: String {
        Antivirus().signaturesDate.map { String(localized: "Signatures du \($0.formatted(date: .abbreviated, time: .omitted))") } ?? String(localized: "antivirus non activé")
    }

    var cpu: Double { cores.isEmpty ? 0 : cores.reduce(0, +) / Double(cores.count) }

    /// À lancer avec `.task` : s'arrête dès que le menu se ferme.
    func run() async {
        var ticks = CPUTicks.now(), net = NetworkCounters.now(), date = Date(), wait = 0.5
        var usage: [String: AppUsage] = [:], usageDate = Date.distantPast
        (userLoad, systemLoad, downHistory, upHistory, byCPU) = ([], [], [], [], [])
        Task { await slow() }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(wait))
            wait = 1
            if Task.isCancelled { return }
            let t = CPUTicks.now(), n = NetworkCounters.now(), now = Date(), seconds = now.timeIntervalSince(date)
            cores = t.usage(since: ticks)
            let load = t.split(since: ticks)
            down = Double(NetworkCounters.delta(n.received, net.received)) / seconds
            up = Double(NetworkCounters.delta(n.sent, net.sent)) / seconds
            Self.push(load.user, &userLoad)
            Self.push(load.system, &systemLoad)
            Self.push(down, &downHistory)
            Self.push(up, &upHistory)
            (ticks, net, date) = (t, n, now)
            memory = .now()
            battery = .now()
            // Les apps : seulement si une page les montre, toutes les 3 secondes après les deux premiers relevés.
            if [.memory, .battery, .cpu].contains(detail), usage.isEmpty || byCPU.isEmpty || now.timeIntervalSince(usageDate) >= 3 {
                let fresh = await Task.detached(priority: .utility) { AppUsage.now() }.value
                rank(fresh, since: usage, seconds: Date().timeIntervalSince(usageDate))
                (usage, usageDate) = (fresh, Date())
            }
        }
    }

    private static func push(_ v: Double, _ list: inout [Double]) {
        list.append(v)
        if list.count > 60 { list.removeFirst() }
    }

    /// Apps ouvertes seulement : elles ont un nom, une icône et savent se fermer. Ni MacTendly, ni les services de macOS.
    private func rank(_ now: [String: AppUsage], since old: [String: AppUsage], seconds: Double) {
        let me = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.compactMap { a -> RunningApp? in
            guard a.processIdentifier != me, let path = a.bundleURL?.path, !path.hasPrefix("/System/Library/"), let u = now[path], let name = a.localizedName else { return nil }
            let cpu = old[path].map { max(0, u.cpuSeconds - $0.cpuSeconds) / seconds * 100 } ?? 0
            return RunningApp(id: a.processIdentifier, name: name, icon: a.icon ?? NSWorkspace.shared.icon(forFile: path), memory: u.memory, cpu: cpu)
        }
        byMemory = Array(apps.sorted { $0.memory > $1.memory }.prefix(5))
        if !old.isEmpty { byCPU = Array(apps.sorted { $0.cpu > $1.cpu }.prefix(5)) }
    }

    func quit(_ app: RunningApp) { NSRunningApplication(processIdentifier: app.id)?.terminate() }

    /// Taille des dossiers principaux, gardée 10 minutes. Exige l'accès complet au disque, sinon macOS poserait des questions.
    func measureFolders() async {
        guard !isMeasuringFolders, Date().timeIntervalSince(foldersDate) > 600, PermissionProbe.fullDiskAccess() == .granted else { return }
        isMeasuringFolders = true
        let home = NSHomeDirectory()
        folders = await Task.detached(priority: .utility) {
            func size(_ p: String) -> Int64 { FileInspector.allocatedSize(atPath: p).bytes }
            return Folders(desktop: size(home + "/Desktop"), downloads: size(home + "/Downloads"), applications: size("/Applications"), documents: size(home + "/Documents"))
        }.value
        foldersDate = Date()
        isMeasuringFolders = false
    }

    /// Informations lentes ou stables : une fois par ouverture.
    private func slow() async {
        let mounted = VolumeInfo.mounted()
        externalPaths = Set(mounted.map(\.path).filter { ExternalVolume.connected(at: URL(fileURLWithPath: $0, isDirectory: true)) != nil })
        volumes = mounted
        wifi = WiFi.security()
        let allowed = PermissionProbe.fullDiskAccess() == .granted
        let (issues, healthy) = await Task.detached(priority: .utility) { (HealthIssue.current(), DiskHealth.isHealthy()) }.value
        self.issues = issues
        diskHealthy = healthy
        devices = await Task.detached(priority: .utility) { ConnectedDevice.bluetooth() }.value
        if allowed { trash = await Task.detached(priority: .utility) { FileInspector.allocatedSize(atPath: NSHomeDirectory() + "/.Trash").bytes }.value }
    }

    func testSpeed() async {
        guard !isTestingSpeed else { return }
        isTestingSpeed = true
        speed = await Task.detached { SpeedTest.run() }.value
        speedFailed = speed == nil
        isTestingSpeed = false
        unseenSpeed = !MenuPanel.shared.isOpen
    }

    func eject(_ v: VolumeInfo) {
        try? NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: v.path))
        let mounted = VolumeInfo.mounted()
        externalPaths = Set(mounted.map(\.path).filter { ExternalVolume.connected(at: URL(fileURLWithPath: $0, isDirectory: true)) != nil })
        volumes = mounted
    }

    static func text(_ i: HealthIssue) -> (title: LocalizedStringKey, detail: LocalizedStringKey, section: AppSection) {
        switch i {
        case .diskFailing: ("Le disque signale une panne", "Sauvegardez vos fichiers dès maintenant, puis faites vérifier le Mac.", .storageMap)
        case .diskFull(let free): ("Le disque est presque plein", "Il reste \(Bytes.string(free)). Ici, un nettoyage aidera réellement.", .cleanup)
        case .memory(let critical): (critical ? "La mémoire est saturée" : "La mémoire est sous pression", "Fermez les apps ou onglets dont vous ne vous servez pas.", .performance)
        case .hot: ("Le Mac est chaud et se ralentit", "macOS réduit la vitesse pour refroidir. Dégagez les aérations et fermez les apps exigeantes.", .performance)
        case .battery(let health): ("La batterie est usée", "Elle garde environ \(health) % de sa capacité d'origine.", .performance)
        case .protection(let p): ("\(Text(ProtectionModel.text(p).title)) : désactivé", ProtectionModel.text(p).detail, .protection)
        }
    }
}
