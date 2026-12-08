import AppKit
import MacTendlyKit
import SwiftUI

/// Catégories affichées dans « Mes fichiers ».
enum MyFilesCategory: String, CaseIterable, Identifiable {
    case large, duplicates, similar, downloads
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .large: "Fichiers volumineux et anciens"
        case .duplicates: "Doublons"
        case .similar: "Images similaires"
        case .downloads: "Téléchargements"
        }
    }

    var symbol: String {
        switch self {
        case .large: "doc.badge.ellipsis"
        case .duplicates: "square.on.square"
        case .similar: "photo.on.rectangle"
        case .downloads: "arrow.down.circle"
        }
    }
}

struct MyFilesGroup: Identifiable {
    let id: String
    let title: String
    let items: [FileEntry]
    /// Pour les doublons : espace récupérable en gardant une copie.
    var reclaimable: Int64?
    /// Pour les images similaires : chemin de l'image conseillée (jamais sélectionnée d'office).
    var recommended: String?
    var size: Int64 { items.reduce(0) { $0 + $1.size } }
}

@MainActor
final class MyFilesModel: ObservableObject {
    enum Phase: Equatable { case start, scanning, results, done }

    @Published var phase: Phase = .start
    @Published var folder = FileInspector.realPath(NSHomeDirectory()) ?? NSHomeDirectory()
    @Published var step = ""
    @Published private(set) var groups: [MyFilesCategory: [MyFilesGroup]] = [:]
    @Published var selected: [String: FileEntry] = [:]
    @Published var showManager = false
    @Published var managerCategory: MyFilesCategory = .large
    @Published private(set) var report: OperationReport?
    @Published var fullDiskAccess = PermissionProbe.fullDiskAccess()
    /// Catégories analysées (une seule depuis Mes outils ou l'Analyse intelligente).
    @Published private(set) var scope = MyFilesCategory.allCases
    private(set) var task: Task<Void, Never>?

    var folderName: String { FileManager.default.displayName(atPath: folder) }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = String(localized: "Choisir")
        if panel.runModal() == .OK, let url = panel.url, let real = FileInspector.realPath(url.path) { folder = real }
    }

    func startScan(focus: MyFilesCategory? = nil, review: Bool = true, playSound: Bool = true) {
        phase = .scanning
        showManager = false
        scope = focus.map { [$0] } ?? MyFilesCategory.allCases
        let wanted = Set(scope)
        selected = [:]
        report = nil
        step = ""
        fullDiskAccess = PermissionProbe.fullDiskAccess()
        let root = folder
        let model = self
        task = Task.detached(priority: .userInitiated) {
            let scanner = MyFilesScanner()
            var large: [FileEntry] = []
            if wanted.contains(.large) {
                await MainActor.run { model.step = String(localized: "Recherche des fichiers volumineux…") }
                large = scanner.files(in: root, minSize: MyFilesScanner.largeThreshold)
            }
            var dups: [DuplicateGroup] = []
            if wanted.contains(.duplicates) {
                let folderName = URL(fileURLWithPath: root).lastPathComponent
                await MainActor.run { model.step = String(localized: "Dossier : \(folderName)") }
                dups = scanner.duplicates(in: root, comparing: { file in
                    Task { @MainActor in
                        guard model.phase == .scanning else { return }
                        model.step = file
                    }
                })
            }
            var similar: [SimilarGroup] = []
            if wanted.contains(.similar) {
                await MainActor.run { model.step = String(localized: "Comparaison visuelle des images…") }
                similar = SimilarImages().find(in: root)
            }
            var downloads: [(String, [FileEntry])] = []
            if wanted.contains(.downloads) {
                await MainActor.run { model.step = String(localized: "Tri des téléchargements…") }
                downloads = scanner.downloads()
            }
            let snapshot = (large: large, duplicates: dups, similar: similar, downloads: downloads)
            await MainActor.run {
                model.groups = [.large: Self.sizeGroups(snapshot.large),
                                .duplicates: snapshot.duplicates.map { g in
                                    MyFilesGroup(id: g.id, title: "\(g.files[0].name) (\(g.files.count))", items: g.files, reclaimable: g.reclaimable)
                                },
                                .similar: snapshot.similar.map { g in
                                    MyFilesGroup(id: g.id, title: String(localized: "\(g.images.count) images proches"),
                                                 items: g.images, recommended: g.recommended)
                                },
                                .downloads: snapshot.downloads.map { MyFilesGroup(id: $0.0, title: String(localized: String.LocalizationValue($0.0)), items: $0.1) }]
                model.phase = .results
                CompletionSound.play(.scan, completed: !Task.isCancelled, requested: playSound)
                if let focus, review, model.count(focus) > 0 {
                    model.managerCategory = focus
                    model.showManager = true
                }
            }
        }
    }

    func stop() { task?.cancel() }

    func restart() {
        task?.cancel()
        showManager = false
        phase = .start
    }

    /// Regroupement des fichiers par taille.
    nonisolated static func sizeGroups(_ files: [FileEntry]) -> [MyFilesGroup] {
        let gb: Int64 = 1_073_741_824, mb: Int64 = 1_048_576
        let bands: [(String, ClosedRange<Int64>)] = [
            (String(localized: "Plus de 1 Go"), gb...Int64.max),
            (String(localized: "500 Mo à 1 Go"), 500 * mb...(gb - 1)),
            (String(localized: "100 à 500 Mo"), 100 * mb...(500 * mb - 1)),
            (String(localized: "50 à 100 Mo"), 50 * mb...(100 * mb - 1)),
        ]
        return bands.compactMap { title, range in
            let items = files.filter { range.contains($0.size) }.sorted { $0.size > $1.size }
            return items.isEmpty ? nil : MyFilesGroup(id: title, title: title, items: items)
        }
    }

    // MARK: Sélection et Corbeille

    func toggle(_ f: FileEntry) { selected[f.path] = selected[f.path] == nil ? f : nil }

    var selectedBytes: Int64 {
        // Un même fichier peut apparaître dans deux catégories : compté une fois.
        selected.values.reduce(0) { $0 + $1.size }
    }

    func bytes(_ c: MyFilesCategory) -> Int64 {
        c == .duplicates ? (groups[c] ?? []).reduce(0) { $0 + ($1.reclaimable ?? 0) } : (groups[c] ?? []).reduce(0) { $0 + $1.size }
    }

    func count(_ c: MyFilesCategory) -> Int { (groups[c] ?? []).reduce(0) { $0 + $1.items.count } }

    /// Doublons : sélectionne toutes les copies sauf la plus récente de chaque groupe.
    func keepNewest(in groups: [MyFilesGroup]) {
        for g in groups {
            for f in g.items.sorted(by: { $0.modified > $1.modified }).dropFirst() { selected[f.path] = f }
        }
    }

    func moveSelectionToTrash(playSound: Bool = true) {
        let report = FileSafety().execute(selected.values.map(\.finding), policy: .userExplicit)
        try? ActivityLog().append(ActivityEntry(module: AppSection.myFiles.rawValue, report: report))
        let gone = Set(report.trashed.map(\.path))
        for (c, list) in groups {
            groups[c] = list.map { g in
                let left = g.items.filter { !gone.contains($0.path) }
                // Doublons : recalcul après retrait (une copie gardée).
                return MyFilesGroup(id: g.id, title: g.title, items: left,
                                    reclaimable: g.reclaimable == nil ? nil : Int64(max(0, left.count - 1)) * (left.first?.size ?? 0),
                                    recommended: g.recommended)
            }
                .filter { c == .duplicates || c == .similar ? $0.items.count > 1 : !$0.items.isEmpty }
        }
        selected = [:]
        self.report = report
        showManager = false
        phase = .done
        CompletionSound.play(.cleanup, completed: !report.trashed.isEmpty, requested: playSound)
    }
}
