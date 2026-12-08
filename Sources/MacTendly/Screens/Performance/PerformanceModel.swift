import AppKit
import MacTendlyKit
import SwiftUI

@MainActor
final class PerformanceModel: ObservableObject {
    enum Phase { case start, scanning, results }
    /// Le diagnostic et les rapports de plantage sont affichés en dernier.
    enum Section: String, CaseIterable, Identifiable {
        case maintenance, login, background, diagnosis, crashes
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .maintenance: "Tâches d'entretien"
            case .login: "Éléments d'ouverture"
            case .background: "Éléments d'arrière-plan"
            case .diagnosis: "Diagnostic des ralentissements"
            case .crashes: "Apps qui plantent"
            }
        }
        var symbol: String {
            switch self {
            case .maintenance: "wrench.adjustable"
            case .login: "power"
            case .background: "gearshape.2"
            case .diagnosis: "waveform.path.ecg"
            case .crashes: "exclamationmark.triangle"
            }
        }
    }

    @Published var phase: Phase = .start
    @Published var progress = 0.0
    @Published var section: Section = .maintenance
    @Published var showManager = false
    @Published private(set) var startup: [StartupItem] = []
    @Published private(set) var crashes: [CrashSummary] = []
    /// nil : mesure interrompue trop tôt pour conclure.
    @Published private(set) var diagnoses: [Diagnosis]?
    @Published private(set) var snapshots = 0
    @Published var selected: Set<MaintenanceTask> = []
    @Published private(set) var results: [MaintenanceTask: Bool] = [:]
    @Published private(set) var isWorking = false
    @Published var problem: String?
    /// Faux quand l'écran a été ouvert depuis un outil qui n'a pas besoin des 30 secondes de mesures.
    @Published private(set) var measured = true
    private(set) var task: Task<Void, Never>?

    private nonisolated static let sampleCount = 11 // 10 intervalles de 3 s

    var measurementStep: String {
        guard progress > 0 else { return String(localized: "Éléments d’ouverture et rapports d’incident") }
        let count = Int((progress * Double(Self.sampleCount)).rounded())
        return String(localized: "Relevé \(count) sur \(Self.sampleCount) · processeur, mémoire et disque")
    }

    func startScan(focus: Section? = nil, playSound: Bool = true) {
        phase = .scanning
        showManager = false
        let measure = focus == nil || focus == .diagnosis
        measured = measure
        progress = 0
        results = [:]
        problem = nil
        let model = self
        task = Task.detached(priority: .utility) {
            let startup = StartupItems.scan(), crashes = CrashSummary.recent()
            let snapshots = Tool.run("/usr/bin/tmutil", ["listlocalsnapshots", "/"]).output.split(separator: "\n").filter { $0.contains("com.apple.TimeMachine") }.count
            var samples: [PerformanceSample] = []
            for i in 0..<(measure ? Self.sampleCount : 0) where !Task.isCancelled {
                if i > 0 { try? await Task.sleep(for: .seconds(3)) }
                samples.append(.now())
                await MainActor.run { model.progress = Double(i + 1) / Double(Self.sampleCount) }
            }
            let disk = VolumeInfo.mounted().first { $0.path == "/" }
            let diagnoses = samples.count < Self.sampleCount ? nil : Diagnosis.analyze(samples, free: disk?.available ?? 0, total: disk?.total ?? 0)
            await MainActor.run {
                model.startup = startup
                model.crashes = crashes
                model.snapshots = snapshots
                model.diagnoses = diagnoses
                model.phase = .results
                CompletionSound.play(.scan, completed: !Task.isCancelled, requested: playSound)
                if let focus {
                    model.section = focus
                    model.showManager = true
                }
            }
        }
    }

    func stop() { task?.cancel() }

    func restart() {
        showManager = false
        selected = []
        phase = .start
    }

    /// La tâche des instantanés n'apparaît que s'il y en a.
    var tasks: [MaintenanceTask] { MaintenanceTask.allCases.filter { $0 != .deleteSnapshots || snapshots > 0 } }

    func items(_ s: Section) -> [StartupItem] {
        startup.filter { ($0.scope == .user && $0.runsAtLogin) == (s == .login) }
    }

    func runTasks() async {
        var request = AdminRequest()
        request.tasks = tasks.filter(selected.contains)
        guard let response = await admin(request, String(localized: "MacTendly veut exécuter les tâches d'entretien choisies.")) else { return }
        for t in request.tasks { results[t] = !response.failedTasks.contains(t) }
        selected = []
        log(request.tasks.count - response.failedTasks.count)
    }

    func set(_ item: StartupItem, enabled: Bool) async {
        if item.scope == .daemon {
            var request = AdminRequest()
            request.daemons = [item.label: enabled]
            guard let r = await admin(request, String(localized: "MacTendly veut modifier le service \(item.label).")) else { return }
            problem = r.failedDaemons.isEmpty ? nil : String(localized: "macOS a refusé de modifier \(item.label).")
        } else {
            let ok = await Task.detached { StartupItems.set(item, enabled: enabled) }.value
            problem = ok ? nil : String(localized: "macOS a refusé de modifier \(item.label).")
        }
        if problem == nil { log(1) }
        startup = await Task.detached { StartupItems.scan() }.value
    }

    /// Élément dont le programme n'existe plus : son fichier part à la Corbeille.
    func remove(_ item: StartupItem) async {
        guard item.isOrphan, item.scope == .user, let id = try? FileInspector.identity(atPath: item.plist) else { return }
        _ = await Task.detached { StartupItems.set(item, enabled: false) }.value
        let url = URL(fileURLWithPath: item.plist)
        let report = FileSafety().execute([Finding(url: url, ruleID: "startup", identity: id, allocatedBytes: 0, risk: .manual, regenerable: false,
                                                   mode: .trash, preselected: false, allowedRoot: url.deletingLastPathComponent())], policy: .userExplicit)
        problem = report.failures.isEmpty ? nil : String(localized: "macOS a refusé de modifier \(item.label).")
        try? ActivityLog().append(ActivityEntry(module: AppSection.performance.rawValue, report: report))
        startup = await Task.detached { StartupItems.scan() }.value
    }

    private func admin(_ request: AdminRequest, _ prompt: String) async -> AdminResponse? {
        isWorking = true
        defer { isWorking = false }
        do {
            problem = nil
            return try await AdminClient.run(request, prompt: prompt)
        } catch AdminClient.Failure.invalidSignature {
            problem = String(localized: "La signature de MacTendly est invalide : réinstallez l'app.")
        } catch {
            problem = String(localized: "Annulé ou refusé : rien n'a été confirmé.")
        }
        return nil
    }

    private func log(_ count: Int) {
        try? ActivityLog().append(ActivityEntry(module: AppSection.performance.rawValue, report: OperationReport(), tasks: count))
    }

    // MARK: Libellés

    static func text(_ t: MaintenanceTask) -> (title: LocalizedStringKey, detail: LocalizedStringKey, symbol: String) {
        switch t {
        case .flushDNS: ("Vider le cache DNS", "Utile si certains sites ne se chargent plus. Sans risque.", "network")
        case .reindexSpotlight: ("Réindexer Spotlight", "Si la recherche ne trouve plus vos fichiers. Le Mac peut être plus lent pendant quelques heures.", "magnifyingglass")
        case .repairHomePermissions: ("Réparer les permissions du dossier personnel", "Si vos réglages ne s'enregistrent plus ou si des fichiers refusent de s'ouvrir.", "person.badge.key")
        case .purgeMemory: ("Libérer la mémoire", "Effet temporaire, rarement utile : macOS gère déjà la mémoire.", "memorychip")
        case .deleteSnapshots: ("Supprimer les instantanés Time Machine locaux", "Libère de l'espace. Vos sauvegardes externes ne sont pas touchées, mais ces retours en arrière locaux seront perdus.", "clock.arrow.circlepath")
        }
    }

    static func text(_ d: Diagnosis) -> (title: String, detail: LocalizedStringKey, symbol: String) {
        switch d {
        case .busyProcess(let name, let percent):
            (String(localized: "\(name) occupe beaucoup le processeur"), "\(percent) % d'un cœur en moyenne sur 30 secondes. Si vous n'attendez rien de cette app, quittez-la puis rouvrez-la.", "cpu")
        case .memoryPressure(let critical, let swap):
            (critical ? String(localized: "La mémoire est saturée") : String(localized: "La mémoire est sous pression"), "\(Bytes.string(Int64(swap))) déplacés sur le disque. Fermez les apps ou onglets dont vous ne vous servez pas.", "memorychip")
        case .hot: (String(localized: "Le Mac est chaud et se ralentit"), "macOS réduit la vitesse pour refroidir. Dégagez les aérations et fermez les apps exigeantes.", "thermometer.high")
        case .diskBusy(let rate): (String(localized: "Le disque est très sollicité"), "\(Bytes.string(Int64(rate))) par seconde en moyenne. Souvent une copie, une sauvegarde ou une indexation : attendez la fin.", "internaldrive")
        case .diskFull(let free): (String(localized: "Le disque est presque plein"), "Il reste \(Bytes.string(free)). Ici, un nettoyage aidera réellement.", "externaldrive.badge.exclamationmark")
        }
    }
}
