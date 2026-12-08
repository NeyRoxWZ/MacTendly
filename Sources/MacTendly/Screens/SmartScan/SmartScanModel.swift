import Combine
import MacTendlyKit
import SwiftUI

/// Analyse intelligente : enchaîne les modules, sur ses propres modèles pour ne pas mélanger
/// ses résultats (parfois partiels) avec ceux des écrans dédiés.
@MainActor
final class SmartScanModel: ObservableObject {
    enum Phase { case start, scanning, results, executing, done }
    struct Outcome: Identifiable {
        let id = UUID()
        let section: AppSection
        let text: String
        var ok = true
    }

    /// Ordre d’affichage des catégories de résultats.
    static let sections: [AppSection] = [.cleanup, .protection, .performance, .applications, .myFiles]
    /// Part de chaque module dans la progression, d'après les durées mesurées.
    private static let weights: [AppSection: Double] = [.cleanup: 0.03, .performance: 0.27, .applications: 0.05, .protection: 0.55, .myFiles: 0.1]

    @Published private(set) var phase: Phase = .start
    @Published private(set) var sections = SmartScanModel.sections
    @Published private(set) var running: Set<AppSection> = []
    @Published private(set) var finished: Set<AppSection> = []
    @Published private(set) var stopped = false
    @Published private(set) var outcomes: [Outcome] = []
    @Published private(set) var freed: Int64 = 0
    @Published private(set) var trashed: Int64 = 0
    /// Module ouvert par « Examiner ».
    @Published private var reviewed: AppSection?
    /// Mises à jour à installer : jamais cochées d'office, car elles ferment les apps.
    @Published var updates: Set<String> = []
    let modules = Modules()
    private var links: Set<AnyCancellable> = []
    private var task: Task<Void, Never>?

    init() {
        for changes in [modules.cleanup.objectWillChange, modules.protection.objectWillChange, modules.performance.objectWillChange,
                        modules.applications.objectWillChange, modules.myFiles.objectWillChange] {
            changes.sink { [weak self] in self?.objectWillChange.send() }.store(in: &links)
        }
    }

    static var lastScan: Date? { UserDefaults.standard.object(forKey: Pref.lastSmartScan) as? Date }

    // MARK: Analyse

    func startScan(exclusions: [String]) {
        let excluded = Set((UserDefaults.standard.string(forKey: Pref.smartExcluded) ?? "").split(separator: ",").map(String.init))
        sections = Self.sections.filter { !excluded.contains($0.rawValue) }
        phase = .scanning
        running = []
        finished = []
        stopped = false
        outcomes = []
        updates = []
        reviewed = nil
        task = Task {
            // D'abord les analyses légères : l'antivirus et les doublons fausseraient la mesure des performances.
            for batch: [AppSection] in [[.cleanup, .performance, .applications], [.protection, .myFiles]] {
                await withTaskGroup(of: Void.self) { group in
                    for s in batch where sections.contains(s) && !Task.isCancelled { group.addTask { await self.scan(s, exclusions) } }
                }
            }
            if !stopped { UserDefaults.standard.set(Date(), forKey: Pref.lastSmartScan) }
            phase = .results
            CompletionSound.play(.scan, completed: !stopped && !Task.isCancelled)
        }
    }

    private func scan(_ s: AppSection, _ exclusions: [String]) async {
        running.insert(s)
        let m = modules
        switch s {
        case .cleanup: m.cleanup.startScan(exclusions: exclusions, playSound: false); await m.cleanup.task?.value
        case .protection: m.protection.startScan(exclusions: exclusions, playSound: false); await m.protection.task?.value
        case .performance: m.performance.startScan(playSound: false); await m.performance.task?.value
        case .applications: m.applications.startScan(playSound: false); await m.applications.task?.value
        case .myFiles:
            // Sans accès complet au disque, lire Téléchargements ouvrirait une fenêtre d'autorisation.
            if PermissionProbe.fullDiskAccess() == .granted {
                m.myFiles.folder = (FileInspector.realPath(NSHomeDirectory()) ?? NSHomeDirectory()) + "/Downloads"
                m.myFiles.startScan(focus: .duplicates, review: false, playSound: false)
                await m.myFiles.task?.value
            }
        default: break
        }
        running.remove(s)
        if !stopped { finished.insert(s) }
    }

    func stop() {
        stopped = true
        task?.cancel()
        modules.cleanup.stop()
        modules.protection.stop()
        modules.performance.stop()
        modules.applications.stop()
        modules.myFiles.stop()
    }

    func restart() {
        reviewed = nil
        phase = .start
    }

    var progress: Double {
        let total = sections.reduce(0) { $0 + Self.weights[$1, default: 0] }
        guard total > 0 else { return 0 }
        return sections.reduce(0) { sum, s in
            let part: Double = finished.contains(s) ? 1 : !running.contains(s) ? 0 : s == .cleanup ? modules.cleanup.progress
                : s == .performance ? modules.performance.progress : s == .protection ? modules.protection.progress ?? 0 : 0
            return sum + part * Self.weights[s, default: 0]
        } / total
    }

    // MARK: Tuiles

    func scanStep(_ section: AppSection) -> String {
        switch section {
        case .cleanup: modules.cleanup.currentStep
        case .protection:
            modules.protection.step.hasPrefix("/")
                ? URL(fileURLWithPath: modules.protection.step).lastPathComponent
                : modules.protection.step
        case .performance: modules.performance.measurementStep
        case .applications: modules.applications.scanStep
        case .myFiles: modules.myFiles.step
        default: ""
        }
    }

    private var duplicates: [MyFilesGroup] { modules.myFiles.groups[.duplicates] ?? [] }
    var installable: [AppUpdate] { modules.applications.updates.filter(\.isInstallable) }

    /// Résultat exploitable : analyse terminée, et pas encore traitée depuis « Examiner ».
    func isReady(_ s: AppSection) -> Bool {
        guard finished.contains(s) else { return false }
        return switch s {
        case .cleanup: modules.cleanup.phase == .results
        case .protection: modules.protection.phase == .results
        case .performance: modules.performance.phase == .results
        case .applications: modules.applications.phase == .results
        case .myFiles: modules.myFiles.phase == .results
        default: false
        }
    }

    func value(_ s: AppSection) -> String {
        if running.contains(s) { return String(localized: "Recherche…") }
        guard finished.contains(s) else { return phase == .scanning && !stopped ? String(localized: "En attente") : String(localized: "Interrompu") }
        if s == .myFiles && modules.myFiles.phase == .start && PermissionProbe.fullDiskAccess() != .granted { return String(localized: "Accès requis") }
        guard isReady(s) else { return String(localized: "Déjà traité") }
        switch s {
        case .cleanup: return modules.cleanup.scan.items.isEmpty ? String(localized: "Rien à nettoyer") : Bytes.string(modules.cleanup.selectedBytes(modules.cleanup.scan.items))
        case .protection:
            guard let scan = modules.protection.scan else { return String(localized: "Non analysé") }
            return !scan.threats.isEmpty ? String(localized: "\(scan.threats.count) menaces") : scan.failed ? String(localized: "Échec") : String(localized: "Rien trouvé")
        case .performance:
            let n = modules.performance.diagnoses?.count ?? 0
            return n == 0 ? String(localized: "Rien à signaler") : String(localized: "\(n) à examiner")
        case .applications: return modules.applications.updates.isEmpty ? String(localized: "À jour") : "\(modules.applications.updates.count)"
        case .myFiles: return duplicates.isEmpty ? String(localized: "Aucun doublon") : Bytes.string(modules.myFiles.bytes(.duplicates))
        default: return ""
        }
    }

    func caption(_ s: AppSection) -> LocalizedStringKey {
        guard isReady(s) else { return "" }
        switch s {
        case .cleanup: return modules.cleanup.scan.items.isEmpty ? "" : "à nettoyer, sans risque"
        case .protection: return modules.protection.scan.map { "\($0.scanned) fichiers analysés" } ?? "antivirus non activé"
        case .performance: return modules.performance.selected.isEmpty ? "sur 30 secondes de mesures" : "\(modules.performance.selected.count) tâches à exécuter"
        case .applications: return modules.applications.updates.isEmpty ? "" : "mises à jour disponibles"
        case .myFiles: return duplicates.isEmpty ? "" : "de doublons dans Téléchargements"
        default: return ""
        }
    }

    /// Il y a quelque chose à exécuter pour ce module.
    func hasWork(_ s: AppSection) -> Bool {
        guard isReady(s) else { return false }
        return switch s {
        case .cleanup: !modules.cleanup.scan.items.isEmpty
        case .protection: modules.protection.scan?.threats.isEmpty == false
        case .performance: !modules.performance.selected.isEmpty
        case .applications: !installable.isEmpty
        case .myFiles: !duplicates.isEmpty
        default: false
        }
    }

    func binding(_ s: AppSection) -> Binding<Bool> {
        Binding(get: { self.isOn(s) }, set: { self.set(s, $0) })
    }

    func isOn(_ s: AppSection) -> Bool {
        guard isReady(s) else { return false }
        return switch s {
        case .cleanup: !modules.cleanup.selected.isEmpty
        case .protection: !modules.protection.selectedThreats.isEmpty
        case .performance: !modules.performance.selected.isEmpty
        case .applications: !updates.isEmpty
        case .myFiles: !modules.myFiles.selected.isEmpty
        default: false
        }
    }

    private func set(_ s: AppSection, _ on: Bool) {
        switch s {
        case .cleanup: modules.cleanup.selected = on ? Set(modules.cleanup.scan.items.filter(\.finding.preselected).map(\.id)) : []
        case .protection: modules.protection.selectedThreats = on ? (modules.protection.scan?.defaultSelectedThreatIDs ?? []) : []
        case .performance: if !on { modules.performance.selected = [] }
        case .applications: updates = on ? Set(installable.map(\.id)) : []
        case .myFiles:
            modules.myFiles.selected = [:]
            if on { modules.myFiles.keepNewest(in: duplicates) }
        default: break
        }
    }

    // MARK: Examen

    func review(_ s: AppSection) {
        reviewed = s
        switch s {
        case .cleanup: modules.cleanup.showManager = true
        case .protection: modules.protection.section = .threats; modules.protection.showManager = true
        case .performance: modules.performance.section = .diagnosis; modules.performance.showManager = true
        case .applications: modules.applications.section = .updates; modules.applications.showManager = true
        case .myFiles: modules.myFiles.managerCategory = .duplicates; modules.myFiles.showManager = true
        default: break
        }
    }

    /// Module affiché par-dessus les tuiles : son gestionnaire, ou la suite s'il y a été exécuté.
    var reviewing: AppSection? {
        guard phase == .results, let s = reviewed else { return nil }
        let open = switch s {
        case .cleanup: modules.cleanup.showManager || [.executing, .done].contains(modules.cleanup.phase)
        case .protection: modules.protection.showManager
        case .performance: modules.performance.showManager || modules.performance.phase == .scanning
        case .applications: modules.applications.showManager
        case .myFiles: modules.myFiles.showManager || modules.myFiles.phase == .done
        default: false
        }
        return open ? s : nil
    }

    // MARK: Exécution

    var canRun: Bool { sections.contains(where: isOn) }

    /// Récapitulatif exact de ce qui va être fait.
    var summary: String {
        let m = modules
        var lines: [String] = []
        if isOn(.cleanup) { lines.append(String(localized: "Nettoyage : \(Bytes.string(m.cleanup.selectedBytes(m.cleanup.scan.items))), y compris des suppressions définitives de fichiers recréés par les apps.")) }
        if isOn(.protection) { lines.append(String(localized: "Protection : \(m.protection.selectedThreats.count) menaces mises en quarantaine.")) }
        if isOn(.performance) { lines.append(String(localized: "Performances : \(m.performance.selected.count) tâches d'entretien, avec votre mot de passe.")) }
        if isOn(.applications) { lines.append(String(localized: "Applications : \(updates.count) mises à jour ; ces apps seront quittées.")) }
        if isOn(.myFiles) { lines.append(String(localized: "Mes fichiers : \(m.myFiles.selected.count) doublons (\(Bytes.string(m.myFiles.selectedBytes))) mis à la Corbeille.")) }
        return lines.joined(separator: "\n")
    }

    func run(exclusions: [String]) {
        phase = .executing
        outcomes = []
        freed = 0
        trashed = 0
        let todo = Set(sections.filter(isOn)), m = modules
        Task {
            if todo.contains(.protection) {
                let before = m.protection.scan?.threats.count ?? 0
                m.protection.isolateSelection(playSound: false)
                outcomes.append(Outcome(section: .protection, text: m.protection.message ?? String(localized: "\(before - (m.protection.scan?.threats.count ?? 0)) menaces en quarantaine"), ok: m.protection.message == nil))
            }
            if todo.contains(.cleanup) {
                m.cleanup.execute(exclusions: exclusions, playSound: false)
                await m.cleanup.task?.value
                add(.cleanup, m.cleanup.report, skipped: m.cleanup.skippedInUse.count + m.cleanup.skippedAdmin)
            }
            if todo.contains(.myFiles) {
                m.myFiles.moveSelectionToTrash(playSound: false)
                add(.myFiles, m.myFiles.report, skipped: 0)
            }
            if todo.contains(.applications) {
                for u in installable where updates.contains(u.id) {
                    await m.applications.install(u)
                    if m.applications.installStates[u.id] == .done { outcomes.append(Outcome(section: .applications, text: String(localized: "\(u.app.name) mis à jour"))) }
                    else if case .failed(let why) = m.applications.installStates[u.id] { outcomes.append(Outcome(section: .applications, text: u.app.name + " — " + why, ok: false)) }
                    else { outcomes.append(Outcome(section: .applications, text: m.applications.problem ?? u.app.name, ok: false)) }
                }
            }
            if todo.contains(.performance) {
                await m.performance.runTasks()
                let done = m.performance.results.values.filter { $0 }.count
                outcomes.append(Outcome(section: .performance, text: m.performance.problem ?? String(localized: "\(done) tâches effectuées"), ok: m.performance.problem == nil && !m.performance.results.values.contains(false)))
            }
            phase = .done
            CompletionSound.play(.cleanup, completed: outcomes.contains(where: \.ok))
        }
    }

    private func add(_ s: AppSection, _ report: OperationReport?, skipped: Int) {
        let r = report ?? OperationReport()
        freed += r.freedBytes
        trashed += r.trashedBytes
        var parts = [String(localized: "\(r.deleted.count + r.trashed.count) éléments retirés")]
        if skipped > 0 { parts.append(String(localized: "\(skipped) éléments ignorés")) }
        if !r.failures.isEmpty { parts.append(String(localized: "\(r.failures.count) éléments non retirés")) }
        outcomes.append(Outcome(section: s, text: parts.joined(separator: " · "), ok: r.failures.isEmpty))
    }
}
