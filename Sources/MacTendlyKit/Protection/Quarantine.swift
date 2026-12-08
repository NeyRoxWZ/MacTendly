import Foundation

/// Élément isolé : illisible et non exécutable tant qu'il est en quarantaine.
public struct QuarantinedItem: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let originalPath: String
    public let threat: String
    public let date: Date
    let permissions: Int
}

public struct Quarantine: Sendable {
    public let root: URL

    public init(root: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacTendly/Quarantine")) {
        self.root = root
    }

    private func file(_ item: QuarantinedItem) -> URL { root.appendingPathComponent(item.id.uuidString) }
    private func manifest(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString + ".json") }

    public func items() -> [QuarantinedItem] {
        ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(QuarantinedItem.self, from: Data(contentsOf: $0)) }.sorted { $0.date > $1.date }
    }

    /// Passe par FileSafety (revérification, liste de refus) ; la « corbeille » est ici la quarantaine.
    public func isolate(_ threats: [Threat]) -> OperationReport {
        let names = Dictionary(threats.map { ($0.target, $0.name) }, uniquingKeysWith: { a, _ in a })
        let findings = names.keys.compactMap { path -> Finding? in
            guard let id = try? FileInspector.identity(atPath: path) else { return nil }
            return finding(path, id, mode: .trash)
        }
        return FileSafety(trasher: { try isolate($0, threat: names[$0.path] ?? "?") }).execute(findings, policy: .userExplicit)
    }

    private func isolate(_ url: URL, threat: String) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let mode = try fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int ?? 0o644
        let item = QuarantinedItem(id: UUID(), originalPath: url.path, threat: threat, date: Date(), permissions: mode)
        // Manifeste d'abord : un élément isolé est toujours restaurable.
        try JSONEncoder().encode(item).write(to: manifest(item.id), options: .atomic)
        do { try fm.moveItem(at: url, to: file(item)) } catch { try? fm.removeItem(at: manifest(item.id)); throw error }
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: file(item).path)
    }

    /// Remet l'élément à sa place. Refuse d'écraser un fichier apparu entre-temps.
    public func restore(_ item: QuarantinedItem) throws {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: item.originalPath) else { throw CocoaError(.fileWriteFileExists) }
        try fm.setAttributes([.posixPermissions: item.permissions], ofItemAtPath: file(item).path)
        do { try fm.moveItem(at: file(item), to: URL(fileURLWithPath: item.originalPath)) } catch {
            try? fm.setAttributes([.posixPermissions: 0], ofItemAtPath: file(item).path)
            throw error
        }
        try? fm.removeItem(at: manifest(item.id))
    }

    /// Suppression définitive.
    public func delete(_ item: QuarantinedItem) -> Bool {
        let path = file(item).path
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
        guard let canonical = FileInspector.canonicalPath(path), let id = try? FileInspector.identity(atPath: canonical) else { return false }
        guard FileSafety().execute([finding(canonical, id, mode: .delete)], policy: .userExplicit).failures.isEmpty else { return false }
        try? FileManager.default.removeItem(at: manifest(item.id))
        return true
    }

    private func finding(_ path: String, _ id: FileIdentity, mode: RemovalMode) -> Finding {
        let url = URL(fileURLWithPath: path)
        return Finding(url: url, ruleID: "quarantine", identity: id, allocatedBytes: FileInspector.allocatedSize(atPath: path).bytes, risk: .manual,
                       regenerable: false, mode: mode, preselected: false, allowedRoot: url.deletingLastPathComponent())
    }
}
