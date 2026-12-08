import Foundation

/// Archives disque créées par macOS lors du retrait d'un compte utilisateur.
public struct DeletedUserArchives: Sendable {
    public struct Archive: Identifiable, Sendable {
        public var id: String { url.path }
        public let url: URL
        public let allocatedBytes: Int64
    }

    private let directory: URL
    public init() { directory = URL(fileURLWithPath: "/Users/Deleted Users", isDirectory: true) }
    init(directory: URL) { self.directory = directory }

    public func scan() throws -> [Archive] {
        let root: FileIdentity
        do { root = try FileInspector.identity(atPath: directory.path) }
        catch FileSafetyError.notFound { return [] }
        guard root.kind == .directory, FileInspector.realPath(directory.path) == directory.path else {
            throw FileSafetyError.notCanonical
        }
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                           options: [.skipsHiddenFiles]).compactMap { url -> Archive? in
            guard url.pathExtension.lowercased() == "dmg",
                  let identity = try? FileInspector.identity(atPath: url.path),
                  identity.kind == .file, identity.device == root.device else { return nil }
            return Archive(url: url, allocatedBytes: FileInspector.allocatedSize(ofSingle: url.path))
        }.sorted { $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending }
    }
}
