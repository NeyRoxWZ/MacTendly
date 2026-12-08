import Foundation

/// Une opération réellement effectuée, mesurée. Base de « Mon activité ».
public struct ActivityEntry: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID = UUID()
    public let date: Date
    /// Identifiant stable du module (ex. "cleanup").
    public let module: String
    public let freedBytes: Int64
    public let trashedBytes: Int64
    public let deletedCount: Int
    public let trashedCount: Int
    public let failedCount: Int
    public let skippedCount: Int
    /// Tâches de maintenance ou réglages effectués (absent des anciennes entrées).
    public var taskCount: Int?

    public init(date: Date = Date(), module: String, report: OperationReport, skipped: Int = 0, tasks: Int? = nil) {
        taskCount = tasks
        self.date = date
        self.module = module
        freedBytes = report.freedBytes
        trashedBytes = report.trashedBytes
        deletedCount = report.deleted.count
        trashedCount = report.trashed.count
        failedCount = report.failures.count
        skippedCount = skipped
    }
}

/// Journal local en JSON Lines (une ligne par opération). Rien ne quitte le Mac.
public struct ActivityLog: Sendable {
    public let url: URL

    public init(url: URL = ActivityLog.defaultURL) { self.url = url }

    public static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacTendly/activity.jsonl")
    }

    public func append(_ entry: ActivityEntry) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        var line = try enc.encode(entry)
        line.append(0x0A)
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            try h.seekToEnd()
            try h.write(contentsOf: line)
        } else {
            try line.write(to: url, options: .atomic)
        }
    }

    /// Entrées les plus récentes d'abord. Une ligne illisible est ignorée, jamais bloquante.
    public func entries() -> [ActivityEntry] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return data.split(separator: 0x0A).compactMap { try? dec.decode(ActivityEntry.self, from: Data($0)) }.reversed()
    }

    public func clear() throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.truncate(atOffset: 0)
    }
}
