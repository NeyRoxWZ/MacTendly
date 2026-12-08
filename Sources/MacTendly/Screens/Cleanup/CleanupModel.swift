import AppKit
import MacTendlyKit
import SwiftUI

/// État du module Nettoyage : accueil → analyse → résultats → (gestionnaire) → exécution → fin.
@MainActor
final class CleanupModel: ObservableObject {
    enum Phase: Equatable { case start, scanning, results, executing, done, failed(String) }

    @Published var phase: Phase = .start
    @Published var progress = 0.0
    @Published var currentStep = ""
    @Published private(set) var scan = CleanupScan()
    @Published var selected: Set<String> = []
    @Published var showManager = false
    @Published var managerCategory: CleanupCategory = .systemJunk
    @Published private(set) var report: OperationReport?
    @Published private(set) var skippedInUse: [CleanupItem] = []
    /// Éléments système laissés en place faute de mot de passe administrateur.
    @Published private(set) var skippedAdmin = 0
    @Published var lastScanDate: Date?
    @Published var fullDiskAccess = PermissionProbe.fullDiskAccess()

    /// Catégories analysées (une seule depuis Mes outils).
    @Published private(set) var scope = CleanupModel.categories
    private(set) var task: Task<Void, Never>?
    private let kb: KnowledgeBase?

    /// Les outils de développement apparaissent après les autres catégories.
    static let categories: [CleanupCategory] = [.systemJunk, .aiJunk, .mailAttachments, .trashBins, .devJunk]

    init() {
        kb = try? KnowledgeBase.bundled()
        if kb == nil { phase = .failed(String(localized: "La base de règles n'a pas pu être chargée.")) }
    }

    // MARK: Analyse

    func startScan(exclusions: [String], focus: CleanupCategory? = nil, externalTrashOn volume: URL? = nil, playSound: Bool = true) {
        guard let kb else { return }
        scope = focus.map { [$0] } ?? Self.categories
        let wanted = Set(scope)
        showManager = false
        phase = .scanning
        progress = 0
        currentStep = String(localized: "Préparation de l'analyse…")
        selected = []
        report = nil
        fullDiskAccess = PermissionProbe.fullDiskAccess()
        let skipped: Set<String> = fullDiskAccess == .granted ? [] : ProtectedLocations.paths()
        let engine = CleanupEngine(knowledgeBase: kb, scanner: RuleScanner(skipped: skipped))
        let model = self // classe isolée au MainActor : sûre à partager
        task = Task.detached(priority: .userInitiated) {
            var result = engine.scan(categories: wanted, externalTrashOn: volume) { p, rule in
                let step = rule.title.current
                Task { @MainActor in
                    model.progress = p
                    model.currentStep = step
                }
            }
            // Les exclusions de l'utilisateur ne sont même pas affichées.
            result.items.removeAll { item in exclusions.contains { item.id == $0 || item.id.hasPrefix($0 + "/") } }
            let final = result
            await model.finishScan(final)
            let completed = !final.cancelled && !Task.isCancelled
            await CompletionSound.play(.scan, completed: completed, requested: playSound)
        }
    }

    func stop() { task?.cancel() }

    private func finishScan(_ result: CleanupScan) {
        scan = result
        selected = Set(result.items.filter(\.finding.preselected).map(\.id))
        lastScanDate = Date()
        if scope.count == 1, !result.items.isEmpty {
            managerCategory = scope[0]
            showManager = true
        }
        phase = .results
    }

    func restart() {
        task?.cancel()
        phase = .start
        showManager = false
    }

    // MARK: Sélection

    func items(_ category: CleanupCategory) -> [CleanupItem] { scan.items(in: category) }

    func selectedBytes(_ items: [CleanupItem]) -> Int64 {
        items.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.finding.allocatedBytes }
    }

    var selectedItems: [CleanupItem] { scan.items.filter { selected.contains($0.id) } }

    /// Case d'une tuile : cochée si au moins un élément de la catégorie l'est.
    func categoryBinding(_ c: CleanupCategory) -> Binding<Bool> {
        Binding(get: { self.items(c).contains { self.selected.contains($0.id) } },
                set: { on in
                    let ids = self.items(c).filter { on ? $0.finding.preselected : true }.map(\.id)
                    if on { self.selected.formUnion(ids) } else { self.selected.subtract(ids) }
                })
    }

    func toggle(_ item: CleanupItem) {
        if selected.contains(item.id) { selected.remove(item.id) } else { selected.insert(item.id) }
    }

    // MARK: Exécution

    func execute(exclusions: [String], playSound: Bool = true) {
        guard let kb else { return }
        let items = selectedItems
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let engine = CleanupEngine(knowledgeBase: kb, safety: FileSafety(exclusions: exclusions))
        phase = .executing
        showManager = false
        let model = self
        let module = AppSection.cleanup.rawValue
        task = Task.detached(priority: .userInitiated) {
            var (report, skipped) = engine.execute(items, runningBundleIDs: running)
            let system = items.filter(\.rule.requiresAdmin)
            var refused = 0
            if !system.isEmpty {
                var request = AdminRequest()
                request.remove = system.map(\.id)
                request.exclusions = exclusions
                do {
                    report.merge(try await AdminClient.run(request, prompt: String(localized: "MacTendly veut retirer des caches et journaux système.")).report)
                } catch { refused = system.count }
            }
            let (final, inUse, withoutAdmin) = (report, skipped, refused)
            try? ActivityLog().append(ActivityEntry(module: module, report: final, skipped: inUse.count + withoutAdmin))
            await MainActor.run {
                model.report = final
                model.skippedInUse = inUse
                model.skippedAdmin = withoutAdmin
                model.phase = .done
                CompletionSound.play(.cleanup, completed: !final.deleted.isEmpty || !final.trashed.isEmpty, requested: playSound)
            }
        }
    }

    // MARK: Libellés

    static func title(_ c: CleanupCategory) -> LocalizedStringKey {
        switch c {
        case .systemJunk: "Fichiers système inutiles"
        case .aiJunk: "Fichiers IA inutiles"
        case .devJunk: "Outils de développement"
        case .mailAttachments: "Pièces jointes Mail"
        case .trashBins: "Corbeilles"
        }
    }

    static func symbol(_ c: CleanupCategory) -> String {
        switch c {
        case .systemJunk: "internaldrive"
        case .aiJunk: "cpu"
        case .devJunk: "hammer"
        case .mailAttachments: "paperclip"
        case .trashBins: "trash"
        }
    }

    static func groupSymbol(_ g: String) -> String {
        switch g {
        case "userCaches": "clock.fill"
        case "userLogs", "systemLogs": "doc.text.fill"
        case "appCaches": "square.stack.3d.up.fill"
        case "browserCaches": "globe"
        case "systemCaches": "gearshape.fill"
        case "xcode", "packageManagers": "hammer.fill"
        case "iosBackups": "iphone"
        case "aiCaches", "aiModels": "cpu.fill"
        case "mailDownloads": "paperclip"
        case "trash": "trash.fill"
        default: "folder.fill"
        }
    }

    static func groupTitle(_ g: String) -> LocalizedStringKey {
        switch g {
        case "userCaches": "Fichiers cache utilisateur"
        case "userLogs": "Journaux utilisateur"
        case "appCaches": "Caches d'applications"
        case "browserCaches": "Caches des navigateurs"
        case "systemCaches": "Caches de macOS"
        case "systemLogs": "Journaux système"
        case "xcode": "Fichiers Xcode inutiles"
        case "iosBackups": "Sauvegardes iOS"
        case "aiCaches": "Caches des outils d'IA"
        case "aiModels": "Modèles d'IA locaux"
        case "packageManagers": "Gestionnaires de paquets"
        case "mailDownloads": "Pièces jointes ouvertes"
        case "trash": "Corbeilles"
        default: LocalizedStringKey(g)
        }
    }

    /// Nom lisible d'un élément : nom de l'app si le chemin en contient l'identifiant.
    static func displayName(_ item: CleanupItem) -> String {
        if let id = item.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return FileManager.default.displayName(atPath: url.path)
        }
        let name = item.finding.url.lastPathComponent
        return name.hasPrefix(".") || name.contains("cache") || name == "Cache" || name == "models"
            ? item.rule.title.current : name
    }
}
