import CryptoKit
import Darwin
import Foundation

/// Fichier candidat de « Mes fichiers » (gros/ancien, doublon, téléchargement).
public struct FileEntry: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    public let size: Int64
    public let modified: Date
    /// Dernière ouverture selon Spotlight, si connue (non fiable : indiquée comme approximative).
    public let lastUsed: Date?
    public let identity: FileIdentity

    public var url: URL { URL(fileURLWithPath: path) }
    public var name: String { url.lastPathComponent }

    /// Élément prêt pour `FileSafety` : toujours Corbeille, jamais présélectionné.
    public var finding: Finding {
        Finding(url: url, ruleID: "myFiles", identity: identity, allocatedBytes: size, risk: .manual,
                regenerable: false, mode: .trash, preselected: false, allowedRoot: url.deletingLastPathComponent())
    }
}

/// Groupe de fichiers au contenu identique (vérifié octet par octet).
public struct DuplicateGroup: Identifiable, Hashable, Sendable {
    public var id: String { files.map(\.path).sorted().joined(separator: "|") }
    public let files: [FileEntry]
    /// Espace récupérable en gardant une copie (les clones APFS et liens physiques ne sont pas comptés).
    public let reclaimable: Int64
}

/// Moteurs de « Mes fichiers », en lecture seule.
public struct MyFilesScanner: Sendable {
    public static let largeThreshold: Int64 = 50 * 1_048_576
    public static let duplicateThreshold: Int64 = 100 * 1024

    public init() {}

    /// Parcourt un dossier : fichiers ordinaires seulement, sans liens symboliques, sans changer de volume,
    /// sans entrer dans les paquets (.app, .photoslibrary…) ni les dossiers cachés.
    public func files(in root: String, minSize: Int64, isCancelled: @Sendable () -> Bool = { Task.isCancelled }) -> [FileEntry] {
        var out: [FileEntry] = []
        let url = URL(fileURLWithPath: root)
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey,
                                      .contentModificationDateKey, .volumeIdentifierKey, .isPackageKey]
        guard let rootVolume = try? url.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject,
              let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys,
                                                     options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var count = 0
        // autoreleasepool : sur un fil d'arrière-plan, sans lui les objets temporaires s'accumulent (≈ 1 Go mesuré).
        while let next = autoreleasepool(invoking: { e.nextObject() as? URL }) {
            count += 1
            if count % 500 == 0 && isCancelled() { break }
            autoreleasepool {
                guard let v = try? next.resourceValues(forKeys: Set(keys)) else { return }
                if (v.volumeIdentifier as? NSObject) != rootVolume { e.skipDescendants(); return }
                guard v.isRegularFile == true, v.isSymbolicLink != true else { return }
                let size = Int64(v.totalFileAllocatedSize ?? 0)
                guard size >= minSize, let id = try? FileInspector.identity(atPath: next.path) else { return }
                out.append(FileEntry(path: next.path, size: size, modified: v.contentModificationDate ?? .distantPast,
                                     lastUsed: Self.lastUsed(next), identity: id))
            }
        }
        return out
    }

    static func lastUsed(_ url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }

    /// Doublons exacts : regroupement par taille, puis empreinte partielle, puis empreinte complète,
    /// puis comparaison octet par octet. Les liens physiques et les clones APFS ne sont pas
    /// présentés comme de l'espace récupérable.
    public func duplicates(in root: String, isCancelled: @Sendable () -> Bool = { Task.isCancelled },
                           comparing: @Sendable (String) -> Void = { _ in }) -> [DuplicateGroup] {
        let candidates = files(in: root, minSize: Self.duplicateThreshold, isCancelled: isCancelled)
        let clock = ContinuousClock()
        var nextUpdate = clock.now
        func hash(_ entry: FileEntry, limit: Int?) -> String {
            let now = clock.now
            if now >= nextUpdate {
                comparing(entry.name)
                nextUpdate = now + .milliseconds(160)
            }
            return Self.hash(entry.path, limit: limit)
        }
        var groups: [DuplicateGroup] = []
        for sameSize in Dictionary(grouping: candidates, by: \.size).values where sameSize.count > 1 {
            if isCancelled() { break }
            // Un même inode (lien physique) n'est gardé qu'une fois.
            var byInode: [String: FileEntry] = [:]
            for f in sameSize { byInode["\(f.identity.device):\(f.identity.inode)"] = byInode["\(f.identity.device):\(f.identity.inode)"] ?? f }
            let unique = Array(byInode.values)
            guard unique.count > 1 else { continue }
            for partial in Dictionary(grouping: unique, by: { hash($0, limit: 65_536) }).values where partial.count > 1 {
                for full in Dictionary(grouping: partial, by: { hash($0, limit: nil) }).values where full.count > 1 {
                    let verified = Self.verifiedIdentical(full)
                    guard verified.count > 1 else { continue }
                    let clones = Self.cloneShares(verified)
                    let reclaimable = Int64(verified.count - 1 - clones) * verified[0].size
                    groups.append(DuplicateGroup(files: verified.sorted { $0.modified < $1.modified },
                                                 reclaimable: max(0, reclaimable)))
                }
            }
        }
        return groups.sorted { $0.reclaimable > $1.reclaimable }
    }

    static func hash(_ path: String, limit: Int?) -> String {
        guard let h = FileHandle(forReadingAtPath: path) else { return "illisible:" + path }
        defer { try? h.close() }
        var sha = SHA256()
        var read = 0
        while true {
            let more: Bool = autoreleasepool {
                guard let chunk = try? h.read(upToCount: 1_048_576), !chunk.isEmpty else { return false }
                sha.update(data: chunk)
                read += chunk.count
                return limit.map { read < $0 } ?? true
            }
            if !more { break }
        }
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Garde les fichiers identiques au premier, octet par octet (jamais d'affirmation sur une simple empreinte).
    static func verifiedIdentical(_ files: [FileEntry]) -> [FileEntry] {
        guard let first = files.first else { return [] }
        return [first] + files.dropFirst().filter { sameBytes(first.path, $0.path) }
    }

    static func sameBytes(_ a: String, _ b: String) -> Bool {
        guard let ha = FileHandle(forReadingAtPath: a), let hb = FileHandle(forReadingAtPath: b) else { return false }
        defer { try? ha.close(); try? hb.close() }
        while true {
            let step: Bool? = autoreleasepool {
                let da = (try? ha.read(upToCount: 1_048_576)) ?? Data()
                let db = (try? hb.read(upToCount: 1_048_576)) ?? Data()
                if da != db { return false }
                return da.isEmpty ? true : nil
            }
            if let step { return step }
        }
    }

    /// Nombre de fichiers du groupe qui partagent leurs blocs avec un autre (clones APFS) :
    /// les supprimer ne libère presque rien.
    static func cloneShares(_ files: [FileEntry]) -> Int {
        var ids = Set<UInt64>()
        var shared = 0
        for f in files {
            var attrs = attrlist()
            attrs.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
            attrs.forkattr = attrgroup_t(ATTR_CMNEXT_CLONEID)
            attrs.commonattr = 0
            var buf = [UInt8](repeating: 0, count: 64)
            let r = getattrlist(f.path, &attrs, &buf, buf.count, UInt32(FSOPT_ATTR_CMN_EXTENDED))
            guard r == 0 else { continue }
            let cloneID = buf.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt64.self) }
            if cloneID != 0 && !ids.insert(cloneID).inserted { shared += 1 }
        }
        return shared
    }

    /// Téléchargements, regroupés par app d'origine (attribut de quarantaine) ou par type.
    public func downloads(in root: String = NSHomeDirectory() + "/Downloads") -> [(String, [FileEntry])] {
        let items = files(in: root, minSize: 0)
        return Dictionary(grouping: items) { Self.origin($0.path) ?? Self.kind($0.path) }
            .map { ($0.key, $0.value.sorted { $0.size > $1.size }) }
            .sorted { a, b in a.1.reduce(0) { $0 + $1.size } > b.1.reduce(0) { $0 + $1.size } }
    }

    /// Nom de l'app qui a téléchargé le fichier, d'après l'attribut com.apple.quarantine.
    static func origin(_ path: String) -> String? {
        var buf = [CChar](repeating: 0, count: 512)
        let n = getxattr(path, "com.apple.quarantine", &buf, buf.count - 1, 0, XATTR_NOFOLLOW)
        guard n > 0 else { return nil }
        let parts = String(cString: buf).split(separator: ";", omittingEmptySubsequences: false)
        return parts.count > 2 && !parts[2].isEmpty ? String(parts[2]) : nil
    }

    static func kind(_ path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "dmg", "pkg", "mpkg", "iso": return "Installateurs"
        case "zip", "rar", "7z", "tar", "gz", "xz", "tgz": return "Archives"
        case "crdownload", "download", "part": return "Téléchargements incomplets"
        default: return "Autres"
        }
    }
}
