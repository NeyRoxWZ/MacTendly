import Darwin
import Foundation

/// Applique une règle en lecture seule et produit des `Finding`. Ne modifie jamais rien.
public struct RuleScanner: Sendable {
    public let home: String

    /// Emplacements à ne jamais lire (protégés sans accès complet au disque).
    public let skipped: Set<String>

    public init(home: String = FileInspector.realPath(NSHomeDirectory()) ?? NSHomeDirectory(), skipped: Set<String> = []) {
        self.home = home
        self.skipped = skipped
    }

    public struct Result: Sendable {
        public var findings: [Finding] = []
        /// Éléments ignorés faute d'accès (à afficher, jamais masquer).
        public var inaccessible: [String] = []
    }

    public func scan(_ rule: Rule) -> Result {
        var result = Result()
        for pattern in rule.paths {
            let expanded = (pattern.hasPrefix("~/") ? home + pattern.dropFirst(1) : pattern)
                .replacingOccurrences(of: "{uid}", with: String(getuid()))
            let parts = expanded.split(separator: "/").map(String.init)
            // Racine autorisée : le plus long préfixe sans joker, résolu.
            let fixed = parts.prefix { !isPattern($0) }
            let literal = "/" + fixed.joined(separator: "/")
            if ProtectedLocations.contains(literal, in: skipped) { result.inaccessible.append(literal); continue }
            // Un chemin de règle qui traverse un lien symbolique est ignoré : on ne suit jamais un lien
            // vers un autre endroit du disque (ex. ~/Library/Logs remplacé par un lien).
            guard !fixed.isEmpty, let root = FileInspector.realPath(literal), root == literal else { continue }
            let rest = Array(parts.dropFirst(fixed.count))
            let allowedRoot = rest.isEmpty ? URL(fileURLWithPath: root).deletingLastPathComponent() : URL(fileURLWithPath: root)
            for path in expand(root, rest, rule.exclude, &result.inaccessible) {
                if let f = finding(path: path, rule: rule, allowedRoot: allowedRoot) { result.findings.append(f) }
            }
        }
        result.findings = result.findings.normalized()
        return result
    }

    func scanExternalTrash(_ rule: Rule, volume: URL) -> Result {
        var result = Result()
        let root = volume.appendingPathComponent(".Trashes/\(getuid())", isDirectory: true)
        guard !ProtectedLocations.contains(root.path, in: skipped),
              FileInspector.realPath(root.path) == root.path,
              let device = (try? FileInspector.identity(atPath: volume.path))?.device,
              (try? FileInspector.identity(atPath: root.path))?.device == device else { return result }
        result.findings = expand(root.path, ["*"], rule.exclude, &result.inaccessible).compactMap {
            guard (try? FileInspector.identity(atPath: $0))?.device == device else { return nil }
            return finding(path: $0, rule: rule, allowedRoot: root)
        }.normalized()
        return result
    }

    private func isPattern(_ s: String) -> Bool { s.contains("*") || s.contains("?") || s.contains("[") }

    /// Développe les composants restants sans jamais traverser de lien symbolique.
    private func expand(_ base: String, _ rest: [String], _ exclude: [String], _ inaccessible: inout [String]) -> [String] {
        guard let head = rest.first else { return [base] }
        let tail = Array(rest.dropFirst())
        var names: [String]
        if isPattern(head) {
            do { names = try FileManager.default.contentsOfDirectory(atPath: base) } catch {
                if (try? FileInspector.identity(atPath: base)) != nil { inaccessible.append(base) }
                return []
            }
            names = names.filter { fnmatch(head, $0, FNM_PERIOD) == 0 }
        } else {
            names = [head]
        }
        var out: [String] = []
        for name in names.sorted() where !exclude.contains(where: { fnmatch($0, name, 0) == 0 }) {
            let path = base + "/" + name
            guard let id = try? FileInspector.identity(atPath: path) else { continue }
            if tail.isEmpty {
                out.append(path)
            } else if id.kind == .directory {
                out += expand(path, tail, exclude, &inaccessible)
            }
        }
        return out
    }

    private func finding(path: String, rule: Rule, allowedRoot: URL) -> Finding? {
        guard let identity = try? FileInspector.identity(atPath: path) else { return nil }
        let keep = rule.keepContainer && identity.kind == .directory
        let size = FileInspector.allocatedSize(atPath: path).bytes
        // Un dossier conservé vide ne libère que son contenu.
        let bytes = keep ? max(0, size - FileInspector.allocatedSize(ofSingle: path)) : size
        guard bytes > 0 || !keep else { return nil }
        return Finding(url: URL(fileURLWithPath: path), ruleID: rule.id, identity: identity,
                       allocatedBytes: bytes, risk: rule.risk, regenerable: rule.regenerable,
                       mode: rule.mode, preselected: rule.preselect, allowedRoot: allowedRoot,
                       keepContainer: keep)
    }
}
