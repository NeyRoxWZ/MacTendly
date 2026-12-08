import AppKit
import MacTendlyKit
import SwiftUI

/// État de la Carte du stockage : accueil → analyse → carte (navigation, sélection) → Corbeille.
@MainActor
final class StorageMapModel: ObservableObject {
    enum Phase: Equatable { case start, scanning, results }

    @Published var phase: Phase = .start
    @Published var volumes = VolumeInfo.mounted()
    @Published var target: String = "/"
    @Published var scannedCount = 0
    @Published var currentPath = ""
    @Published private(set) var scan: StorageScan?
    @Published private(set) var current: StorageNode?
    @Published var selected: [String: StorageNode] = [:]
    @Published var hovered: String?
    @Published var lastReport: OperationReport?
    @Published var fullDiskAccess = PermissionProbe.fullDiskAccess()
    @Published private(set) var version = 0 // force le rafraîchissement après une suppression
    private var back: [StorageNode] = []
    private var forward: [StorageNode] = []
    private var task: Task<Void, Never>?
    private let deny = DenyList()

    var targetName: String {
        volumes.first { $0.path == target }?.name ?? (target as NSString).lastPathComponent
    }

    var targetVolume: VolumeInfo? {
        volumes.filter { target == $0.path || $0.path == "/" || target.hasPrefix($0.path + "/") }
            .max { $0.path.count < $1.path.count }
    }

    // MARK: Analyse

    func startScan(exclusions: Set<String> = []) {
        phase = .scanning
        scannedCount = 0
        selected = [:]
        let path = target
        let model = self
        fullDiskAccess = PermissionProbe.fullDiskAccess()
        let skipped = exclusions.union(fullDiskAccess == .granted ? [] : ProtectedLocations.paths())
        task = Task.detached(priority: .userInitiated) {
            let result = StorageScanner(skipped: skipped).scan(path) { n, p in
                Task { @MainActor in
                    model.scannedCount = n
                    model.currentPath = p
                }
            }
            let volumes = VolumeInfo.mounted()
            await MainActor.run {
                model.scan = result
                model.current = result.root
                model.back = []
                model.forward = []
                model.volumes = volumes
                model.phase = .results
                CompletionSound.play(.scan, completed: !Task.isCancelled && !result.cancelled)
            }
        }
    }

    func stop() { task?.cancel() }

    func restart() {
        task?.cancel()
        scan = nil
        current = nil
        selected = [:]
        volumes = VolumeInfo.mounted()
        phase = .start
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = String(localized: "Choisir")
        guard panel.runModal() == .OK, let url = panel.url, let real = FileInspector.realPath(url.path) else { return }
        target = real
    }

    // MARK: Navigation

    func open(_ node: StorageNode) {
        guard node.isDirectory, let current else { return }
        back.append(current)
        forward = []
        self.current = node
    }

    var canGoBack: Bool { !back.isEmpty }
    var canGoForward: Bool { !forward.isEmpty }

    func goBack() {
        guard let prev = back.popLast(), let current else { return }
        forward.append(current)
        self.current = prev
    }

    func goForward() {
        guard let next = forward.popLast(), let current else { return }
        back.append(current)
        self.current = next
    }

    var breadcrumb: [StorageNode] {
        var chain: [StorageNode] = []
        var n = current
        while let node = n { chain.insert(node, at: 0); n = node.parent }
        return chain
    }

    func jump(to node: StorageNode) {
        guard let current, node !== current else { return }
        back.append(current)
        forward = []
        self.current = node
    }

    // MARK: Sélection et Corbeille

    /// Les éléments système ne sont pas sélectionnables.
    func isSelectable(_ node: StorageNode) -> Bool {
        deny.refusal(forCanonicalPath: node.path, policy: .userExplicit) == nil
    }

    func toggle(_ node: StorageNode) {
        if selected[node.path] != nil { selected[node.path] = nil } else if isSelectable(node) { selected[node.path] = node }
    }

    var selectedBytes: Int64 {
        // Un élément contenu dans un autre élément sélectionné n'est pas compté deux fois.
        let paths = selected.keys.sorted()
        return paths.filter { p in !paths.contains { p != $0 && p.hasPrefix($0 + "/") } }
            .reduce(0) { $0 + (selected[$1]?.size ?? 0) }
    }

    func moveSelectionToTrash() {
        let nodes = Array(selected.values)
        var findings: [Finding] = []
        for node in nodes {
            guard let id = try? FileInspector.identity(atPath: node.path) else { continue }
            findings.append(Finding(url: URL(fileURLWithPath: node.path), ruleID: "storageMap", identity: id,
                                    allocatedBytes: node.size, risk: .manual, regenerable: false, mode: .trash,
                                    preselected: false, allowedRoot: URL(fileURLWithPath: node.path).deletingLastPathComponent()))
        }
        let report = FileSafety().execute(findings, policy: .userExplicit)
        let trashed = Set(report.trashed.map(\.path))
        for node in nodes where trashed.contains(node.path) { node.detach() }
        try? ActivityLog().append(ActivityEntry(module: AppSection.storageMap.rawValue, report: report))
        lastReport = report
        selected = [:]
        version += 1
        CompletionSound.play(.cleanup, completed: !report.trashed.isEmpty)
    }
}
