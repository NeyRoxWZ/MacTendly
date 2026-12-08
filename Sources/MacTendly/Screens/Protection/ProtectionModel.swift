import AppKit
import MacTendlyKit
import SwiftUI

@MainActor
final class ProtectionModel: ObservableObject {
    enum Phase { case start, scanning, results }
    /// Catégories du gestionnaire Protection, dans leur ordre d’affichage.
    enum Section: String, CaseIterable, Identifiable {
        case threats, privacy, permissions, startup, system, passwords
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .threats: "Logiciels malveillants"
            case .privacy: "Confidentialité"
            case .permissions: "Autorisations des applications"
            case .startup: "Éléments lancés au démarrage"
            case .system: "Protections de macOS"
            case .passwords: "Générateur de mots de passe"
            }
        }
        var symbol: String {
            switch self {
            case .threats: "ladybug"
            case .privacy: "hand.raised"
            case .permissions: "lock.app.dashed"
            case .startup: "power"
            case .system: "lock.shield"
            case .passwords: "key"
            }
        }
    }
    enum Target: Hashable {
        case quick, intermediate, full, folder(String)

        var mode: Antivirus.Mode {
            switch self {
            case .quick: .quick
            case .intermediate: .intermediate
            case .full, .folder: .full
            }
        }
    }

    @Published var phase: Phase = .start
    @Published var section: Section = .threats
    @Published var showManager = false
    @Published var target: Target = .quick
    @Published var detectUnwantedApps = false
    @Published private(set) var progress: Double?
    @Published private(set) var timePrediction: ScanTimeEstimate.Prediction?
    @Published private(set) var step = ""
    @Published private(set) var isInstalled = Antivirus().isInstalled
    @Published private(set) var isInstalling = false
    @Published private(set) var signaturesDate = Antivirus().signaturesDate
    /// nil : antivirus non activé, donc aucune analyse faite.
    @Published private(set) var scan: AntivirusScan?
    @Published private(set) var scannedTarget: Target?
    @Published var selectedThreats: Set<String> = []
    @Published private(set) var quarantine = Quarantine().items()
    @Published private(set) var traces: [BrowserTrace] = []
    @Published var selectedTraces: Set<String> = []
    @Published private(set) var startup: [(item: StartupItem, signature: ProgramSignature)] = []
    @Published private(set) var system: [(SystemProtection, Bool?)] = []
    @Published private(set) var fullDiskAccess = PermissionProbe.fullDiskAccess()
    @Published var message: String?
    private(set) var task: Task<Void, Never>?
    private var scanID = UUID()
    private var isStopping = false
    private var timeEstimate = ScanTimeEstimate()

    // MARK: Antivirus

    func install() async {
        isInstalling = true
        message = nil
        do { try await Antivirus().install() } catch {
            message = String(localized: "L'antivirus n'a pas pu être installé. Vérifiez la connexion, puis réessayez.")
        }
        isInstalling = false
        refreshEngine()
    }

    func uninstall() {
        try? Antivirus().uninstall()
        refreshEngine()
    }

    /// L'antivirus a pu être activé ou retiré depuis un autre écran.
    func refreshEngine() {
        isInstalled = Antivirus().isInstalled
        signaturesDate = Antivirus().signaturesDate
    }

    /// `focus` : ouvre directement une rubrique ; l'antivirus ne tourne que pour les menaces.
    func startScan(exclusions: [String], focus: Section? = nil, playSound: Bool = true) {
        refreshEngine()
        phase = .scanning
        showManager = false
        progress = nil
        timePrediction = nil
        timeEstimate = ScanTimeEstimate()
        let scanID = UUID()
        self.scanID = scanID
        isStopping = false
        step = String(localized: "Éléments d’ouverture et protections de macOS")
        message = nil
        scan = nil
        scannedTarget = nil
        fullDiskAccess = PermissionProbe.fullDiskAccess()
        let allowed = fullDiskAccess == .granted, installed = isInstalled && (focus == nil || focus == .threats)
        let target = target, detectUnwantedApps = detectUnwantedApps, model = self
        task = Task.detached(priority: .userInitiated) {
            let startup = StartupItems.scan().map { ($0, ProgramSignature.of($0.program)) }
            let system = SystemProtection.allCases.map { ($0, $0.isOn()) }
            // Sans accès complet au disque, lire ces dossiers ouvrirait une fenêtre par app.
            let traces = allowed ? BrowserPrivacy().scan() : []
            let protected = allowed ? [] : ProtectedLocations.paths()
            var scan: AntivirusScan?
            if installed {
                if (Antivirus().signaturesDate ?? .distantPast) < Date().addingTimeInterval(-86_400) {
                    await MainActor.run { model.step = String(localized: "Mise à jour des signatures…") }
                    try? await Antivirus().updateSignatures()
                }
                await MainActor.run { model.step = String(localized: "Préparation de l'analyse…") }
                let targets = switch target {
                case .folder(let path): [ScanZone(path)]
                default: Antivirus.zones(target.mode)
                }
                scan = await Antivirus().scan(targets.filter { !ProtectedLocations.contains($0.path, in: protected) },
                                              mode: target.mode, exclusions: exclusions + protected,
                                              detectUnwantedApps: detectUnwantedApps) { p, path in
                    let sampledAt = ProcessInfo.processInfo.systemUptime
                    Task { @MainActor in
                        guard model.phase == .scanning, model.scanID == scanID, !model.isStopping,
                              p > (model.progress ?? 0) else { return }
                        model.progress = p
                        model.timeEstimate.record(p, at: sampledAt)
                        if model.timePrediction?.updatedAt != model.timeEstimate.prediction?.updatedAt {
                            model.timePrediction = model.timeEstimate.prediction
                        }
                        model.step = p < 1 ? path : String(localized: "Finalisation de l’analyse…")
                    }
                }
            }
            let final = scan
            await MainActor.run {
                guard model.scanID == scanID else { return }
                model.timePrediction = nil
                model.startup = startup
                model.system = system
                model.traces = traces
                model.scan = final
                model.scannedTarget = final == nil ? nil : target
                model.selectedThreats = final?.defaultSelectedThreatIDs ?? []
                model.selectedTraces = []
                model.refreshEngine()
                model.phase = .results
                CompletionSound.play(.scan, completed: !Task.isCancelled && final?.cancelled != true && final?.failed != true, requested: playSound)
                if let focus {
                    model.section = focus
                    model.showManager = true
                }
            }
        }
    }

    /// Menaces trouvées par la surveillance ou l'analyse planifiée, à examiner.
    func present(_ found: AntivirusScan, exclusions: [String]) {
        guard phase != .scanning else { return }
        startScan(exclusions: exclusions, focus: .privacy, playSound: false)
        let running = task
        Task {
            await running?.value
            scan = found
            scannedTarget = nil
            selectedThreats = found.defaultSelectedThreatIDs
            section = .threats
        }
    }

    func stop() {
        isStopping = true
        timePrediction = nil
        task?.cancel()
    }

    func restart() {
        showManager = false
        phase = .start
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.prompt = String(localized: "Choisir")
        if panel.runModal() == .OK, let url = panel.url { target = .folder(url.path) }
    }

    func isolateSelection(playSound: Bool = true) {
        guard let threats = scan?.threats.filter({ selectedThreats.contains($0.id) }) else { return }
        // Un programme malveillant ne se ferme pas toujours poliment.
        let targets = Set(threats.map(\.target))
        NSWorkspace.shared.runningApplications.filter { $0.bundleURL.map { targets.contains($0.path) } ?? false }.forEach { $0.forceTerminate() }
        let report = Quarantine().isolate(threats)
        let gone = Set(report.trashed.map(\.path))
        scan?.threats.removeAll { gone.contains($0.target) }
        finish(report, playSound: playSound)
        quarantine = Quarantine().items()
    }

    func restore(_ item: QuarantinedItem) {
        do { try Quarantine().restore(item); message = nil } catch {
            message = String(localized: "Restauration impossible : un fichier existe déjà à cet endroit, ou le dossier a disparu.")
        }
        quarantine = Quarantine().items()
    }

    func delete(_ item: QuarantinedItem) {
        message = Quarantine().delete(item) ? nil : String(localized: "La suppression a échoué.")
        quarantine = Quarantine().items()
    }

    // MARK: Confidentialité

    func removeTraces() {
        let chosen = traces.filter { selectedTraces.contains($0.id) }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let (report, open) = BrowserPrivacy().remove(chosen, runningBundleIDs: running)
        finish(report)
        if !open.isEmpty { message = String(localized: "Fermez d'abord : \(open.sorted().joined(separator: ", ")). Ses données n'ont pas été touchées.") }
        traces = BrowserPrivacy().scan()
        selectedTraces = []
    }

    // MARK: Autorisations

    /// macOS redemandera chaque autorisation à la prochaine utilisation.
    func resetPermissions(_ app: URL) {
        guard let id = Bundle(url: app)?.bundleIdentifier else { return }
        message = Tool.run("/usr/bin/tccutil", ["reset", "All", id]).status == 0
            ? String(localized: "Autorisations retirées. macOS les redemandera si l'app en a besoin.")
            : String(localized: "macOS a refusé de retirer les autorisations de cette app.")
    }

    private func finish(_ report: OperationReport, playSound: Bool = true) {
        try? ActivityLog().append(ActivityEntry(module: AppSection.protection.rawValue, report: report))
        CompletionSound.play(.cleanup, completed: !report.trashed.isEmpty || !report.deleted.isEmpty, requested: playSound)
        message = report.failures.isEmpty ? nil : String(localized: "\(report.failures.count) éléments n'ont pas pu être retirés (protégés ou appartenant à l'administrateur).")
    }

    // MARK: Libellés

    static func title(_ k: BrowserTrace.Kind) -> LocalizedStringKey {
        switch k {
        case .history: "Historique"
        case .downloads: "Liste des téléchargements"
        case .cookies: "Cookies"
        case .siteData: "Données de sites"
        case .cache: "Cache"
        case .session: "Onglets de la dernière session"
        case .recentItems: "Éléments récents"
        }
    }

    static func detail(_ t: BrowserTrace) -> LocalizedStringKey {
        switch t.kind {
        case .history: t.bundleID == "com.apple.Safari" ? "Pages visitées. Peut revenir par iCloud si la synchronisation est activée." : "Pages visitées et liste des téléchargements. Peut revenir si la synchronisation est activée."
        case .downloads: "La liste seulement : les fichiers téléchargés restent."
        case .cookies: "Vous serez déconnecté de vos sites."
        case .siteData: "Réglages et données hors ligne des sites, y compris des travaux non envoyés."
        case .cache: "Sans conséquence : les pages se rechargent."
        case .session: "Les onglets ne seront pas rouverts."
        case .recentItems: "Apps, documents et serveurs récents du menu Pomme. Effet complet à la prochaine ouverture de session."
        }
    }

    static func text(_ p: SystemProtection) -> (title: LocalizedStringKey, detail: LocalizedStringKey, pane: String) {
        switch p {
        case .gatekeeper: ("Gatekeeper", "Bloque les apps qui ne viennent pas d'un éditeur vérifié.", "com.apple.preference.security")
        case .sip: ("Protection de l'intégrité du système", "Empêche la modification des fichiers de macOS.", "com.apple.preference.security")
        case .fileVault: ("FileVault", "Chiffre le disque : illisible sans votre mot de passe en cas de vol.", "com.apple.preference.security?FileVault")
        case .firewall: ("Pare-feu", "Filtre les connexions entrantes. Surtout utile sur les réseaux publics.", "com.apple.Network-Settings.extension?Firewall")
        case .securityUpdates: ("Mises à jour de sécurité automatiques", "Installe les correctifs d'Apple dès leur sortie.", "com.apple.Software-Update-Settings.extension")
        }
    }

    static let permissionPanes: [(LocalizedStringKey, String, String)] = [
        ("Caméra", "camera", "Privacy_Camera"), ("Microphone", "mic", "Privacy_Microphone"),
        ("Enregistrement de l'écran", "rectangle.dashed.badge.record", "Privacy_ScreenCapture"), ("Localisation", "location", "Privacy_LocationServices"),
        ("Accessibilité", "accessibility", "Privacy_Accessibility"), ("Accès complet au disque", "internaldrive", "Privacy_AllFiles"),
        ("Fichiers et dossiers", "folder", "Privacy_FilesAndFolders"), ("Automatisation", "gearshape.2", "Privacy_Automation"),
    ]

    static func openPane(_ pane: String) { if let url = URL(string: "x-apple.systempreferences:" + pane) { NSWorkspace.shared.open(url) } }
}
