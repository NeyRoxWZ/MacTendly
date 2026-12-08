import Foundation

/// Un élément proposé au nettoyage, avec la règle qui l'explique.
public struct CleanupItem: Identifiable, Hashable, Sendable {
    public var id: String { finding.id }
    public let finding: Finding
    public let rule: Rule
    /// Identifiant d'app (bundle ID) repéré dans le chemin, s'il y en a un.
    public let bundleID: String?
}

/// Résultat d'une analyse de nettoyage.
public struct CleanupScan: Sendable {
    public var items: [CleanupItem] = []
    public var inaccessible: [String] = []
    public var cancelled = false

    public init() {}

    public var totalBytes: Int64 { items.reduce(0) { $0 + $1.finding.allocatedBytes } }

    public func items(in category: CleanupCategory) -> [CleanupItem] { items.filter { $0.rule.category == category } }
    public func bytes(in category: CleanupCategory) -> Int64 { items(in: category).reduce(0) { $0 + $1.finding.allocatedBytes } }
}

/// Orchestration du nettoyage : analyse en lecture seule, puis exécution par `FileSafety`.
public struct CleanupEngine: Sendable {
    public let knowledgeBase: KnowledgeBase
    public let scanner: RuleScanner
    public let safety: FileSafety

    public init(knowledgeBase: KnowledgeBase, scanner: RuleScanner = RuleScanner(), safety: FileSafety = FileSafety()) {
        self.knowledgeBase = knowledgeBase
        self.scanner = scanner
        self.safety = safety
    }

    /// Analyse les catégories demandées. `progress` reçoit la fraction (0…1) et la règle en cours.
    /// S'arrête proprement si la tâche est annulée (résultat partiel marqué `cancelled`).
    public func scan(categories: Set<CleanupCategory> = Set(CleanupCategory.allCases),
                     externalTrashOn volume: URL? = nil,
                     progress: @Sendable (Double, Rule) -> Void = { _, _ in }) -> CleanupScan {
        let rules = knowledgeBase.rules.filter { categories.contains($0.category) && (volume == nil || $0.id == "trash.volumes") }
        var out = CleanupScan()
        var all: [(Finding, Rule)] = []
        for (i, rule) in rules.enumerated() {
            if Task.isCancelled { out.cancelled = true; break }
            progress(Double(i) / Double(max(rules.count, 1)), rule)
            let r = volume.map { scanner.scanExternalTrash(rule, volume: $0) } ?? scanner.scan(rule)
            all += r.findings.map { ($0, rule) }
            out.inaccessible += r.inaccessible
        }
        // Normalisation globale : un même espace n'est jamais compté deux fois entre règles.
        let kept = Set(all.map(\.0).normalized().map(\.id))
        var seen = Set<String>()
        out.items = all.compactMap { f, rule in
            guard kept.contains(f.id), seen.insert(f.id).inserted else { return nil }
            return CleanupItem(finding: f, rule: rule, bundleID: Self.bundleID(in: f.url.path))
        }
        if let last = rules.last { progress(1, last) }
        return out
    }

    /// Exécute les éléments choisis. Ceux d'une app ouverte sont ignorés (jamais supprimés
    /// pendant que l'app s'en sert) et apparaissent dans le rapport. Les éléments système ne sont
    /// jamais exécutés ici : ils passent par `AdminClient`.
    public func execute(_ items: [CleanupItem], runningBundleIDs: Set<String>) -> (report: OperationReport, skippedInUse: [CleanupItem]) {
        let inUse = items.filter { $0.bundleID.map(runningBundleIDs.contains) ?? false }
        let ids = Set(inUse.map(\.id))
        let report = safety.execute(items.filter { !ids.contains($0.id) && !$0.rule.requiresAdmin }.map(\.finding), policy: .automatic)
        return (report, inUse)
    }

    /// Premier composant du chemin qui ressemble à un identifiant d'app (ex. com.spotify.client).
    static func bundleID(in path: String) -> String? {
        path.split(separator: "/").lazy.map(String.init).first { comp in
            let parts = comp.split(separator: ".")
            return parts.count >= 3 && ["com", "org", "net", "io", "app", "us", "ru", "de", "fr", "co", "dev", "company"]
                .contains(String(parts[0]))
        }
    }
}
