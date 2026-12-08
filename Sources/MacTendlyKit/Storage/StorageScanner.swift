import Darwin
import Foundation

/// Nœud de l'arbre de stockage. Seuls les dossiers et les fichiers d'au moins
/// `StorageScanner.fileThreshold` sont gardés ; le reste est agrégé dans « Autres éléments »
/// pour que la mémoire reste bornée même avec des millions de fichiers.
public final class StorageNode: Identifiable, @unchecked Sendable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let isDirectory: Bool
    /// Espace physique (liens physiques comptés une fois).
    public internal(set) var size: Int64 = 0
    public internal(set) var itemCount = 0
    public internal(set) var children: [StorageNode] = []
    /// Petits fichiers agrégés.
    public internal(set) var otherSize: Int64 = 0
    public internal(set) var otherCount = 0
    public internal(set) weak var parent: StorageNode?

    /// Retire ce nœud de l'arbre après sa mise à la Corbeille et met à jour les tailles des parents.
    public func detach() {
        guard let parent else { return }
        parent.children.removeAll { $0 === self }
        var p: StorageNode? = parent
        while let node = p {
            node.size -= size
            node.itemCount -= itemCount + 1
            p = node.parent
        }
        self.parent = nil
    }

    init(name: String, path: String, isDirectory: Bool, parent: StorageNode?) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.parent = parent
    }
}

public struct StorageScan: Sendable {
    public let root: StorageNode
    public let unreadable: Int
    /// Fichiers iCloud non téléchargés : comptés pour 0 octet, jamais téléchargés.
    public let cloudPlaceholders: Int
    public let cancelled: Bool
}

/// Parcours d'un volume ou d'un dossier, en lecture seule, sans suivre les liens symboliques.
public struct StorageScanner: Sendable {
    public static let fileThreshold: Int64 = 1_048_576
    /// Points de montage à ne jamais traverser depuis la racine « / ».
    static let skippedFromRoot: Set<String> = ["/Volumes", "/System/Volumes", "/dev", "/net", "/home", "/cores", "/private/var/vm",
                                               "/.resolve", "/.vol", "/.nofollow"] // alias du système de fichiers

    /// Dossiers à ne pas traverser (ex. emplacements protégés sans accès complet au disque).
    public let skipped: Set<String>

    public init(skipped: Set<String> = []) { self.skipped = skipped }

    /// `progress` reçoit le nombre d'éléments parcourus et le chemin courant (environ toutes les 2 000 entrées).
    public func scan(_ rootPath: String, progress: @Sendable (Int, String) -> Void = { _, _ in }) -> StorageScan {
        var st = stat()
        let root = StorageNode(name: rootPath == "/" ? "/" : (rootPath as NSString).lastPathComponent,
                               path: rootPath, isDirectory: true, parent: nil)
        guard lstat(rootPath, &st) == 0 else { return StorageScan(root: root, unreadable: 1, cloudPlaceholders: 0, cancelled: false) }

        // Depuis « / », le contenu utilisateur est sur le volume Données (liens fermes) : on accepte les deux volumes.
        var devices: Set<Int32> = [st.st_dev]
        if rootPath == "/" {
            var data = stat()
            if lstat("/System/Volumes/Data", &data) == 0 { devices.insert(data.st_dev) }
        }

        var unreadable = 0, cloud = 0, count = 0
        var seenLinks = Set<UInt64>()
        var stack: [StorageNode] = []
        var cancelled = false

        let paths: [UnsafeMutablePointer<CChar>?] = [strdup(rootPath), nil]
        defer { paths.forEach { free($0) } }
        guard let fts = paths.withUnsafeBufferPointer({ fts_open($0.baseAddress, FTS_PHYSICAL | FTS_NOCHDIR, nil) }) else {
            return StorageScan(root: root, unreadable: 1, cloudPlaceholders: 0, cancelled: false)
        }
        defer { fts_close(fts) }

        while let ent = fts_read(fts) {
            count += 1
            if count % 2000 == 0 {
                if Task.isCancelled { cancelled = true; break }
                progress(count, String(cString: ent.pointee.fts_path))
            }
            let path = String(cString: ent.pointee.fts_path)
            let info = Int32(ent.pointee.fts_info)
            switch info {
            case FTS_D:
                guard let sp = ent.pointee.fts_statp, devices.contains(sp.pointee.st_dev),
                      !(rootPath == "/" && Self.skippedFromRoot.contains(path)),
                      !skipped.contains(path) else {
                    fts_set(fts, ent, FTS_SKIP)
                    continue
                }
                if ent.pointee.fts_level == 0 {
                    stack.append(root)
                } else {
                    let node = StorageNode(name: name(ent), path: path, isDirectory: true, parent: stack.last)
                    stack.last?.children.append(node)
                    stack.append(node)
                }
                stack.last?.size += Int64(sp.pointee.st_blocks) * 512
            case FTS_DP:
                // fts signale aussi la fin des dossiers sautés : on ne referme que le dossier ouvert.
                guard stack.last?.path == path, let node = stack.popLast() else { continue }
                if let parent = stack.last {
                    parent.size += node.size
                    parent.itemCount += node.itemCount + 1
                }
            case FTS_F, FTS_SL, FTS_DEFAULT:
                guard let sp = ent.pointee.fts_statp, let dir = stack.last else { continue }
                var bytes = Int64(sp.pointee.st_blocks) * 512
                if sp.pointee.st_flags & UInt32(SF_DATALESS) != 0 { cloud += 1; bytes = 0 }
                if sp.pointee.st_nlink > 1, !seenLinks.insert(sp.pointee.st_ino).inserted { bytes = 0 }
                dir.size += bytes
                dir.itemCount += 1
                if bytes >= Self.fileThreshold {
                    dir.children.append(StorageNode(name: name(ent), path: path, isDirectory: false, parent: dir))
                    dir.children[dir.children.count - 1].size = bytes
                } else {
                    dir.otherSize += bytes
                    dir.otherCount += 1
                }
            case FTS_DNR, FTS_ERR, FTS_NS:
                unreadable += 1
                // Un dossier illisible a été ouvert (FTS_D) mais se referme par une erreur, pas par FTS_DP.
                if stack.count > 1, stack.last?.path == path, let node = stack.popLast(), let parent = stack.last {
                    parent.size += node.size
                    parent.itemCount += node.itemCount + 1
                }
            default:
                break
            }
        }
        // Racine non refermée (annulation) : on remonte les tailles partielles.
        while let node = stack.popLast(), let parent = stack.last {
            parent.size += node.size
            parent.itemCount += node.itemCount + 1
        }
        sortTree(root)
        return StorageScan(root: root, unreadable: unreadable, cloudPlaceholders: cloud, cancelled: cancelled)
    }

    private func name(_ ent: UnsafeMutablePointer<FTSENT>) -> String {
        withUnsafePointer(to: &ent.pointee.fts_name) {
            String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self))
        }
    }

    /// Itératif : un disque réel peut être très profond (la récursion dépasserait la pile).
    private func sortTree(_ root: StorageNode) {
        var todo = [root]
        while let node = todo.popLast() {
            node.children.sort { $0.size > $1.size }
            todo += node.children.filter(\.isDirectory)
        }
    }
}

/// Volumes montés, pour le sélecteur de disque.
public struct VolumeInfo: Identifiable, Sendable, Hashable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let total: Int64
    public let available: Int64
    public internal(set) var capacity: VolumeCapacity?

    public static func mounted() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                      .volumeIsBrowsableKey, .volumeIsLocalKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.volumeIsBrowsable == true else { return nil }
            let total = Int64(v.volumeTotalCapacity ?? 0)
            let capacity = VolumeCapacity(total: total, free: v.volumeIsLocal == true ? VolumeCapacity.freeSpace(at: url.path) : nil,
                                          availableForImportantUsage: v.volumeAvailableCapacityForImportantUsage)
            return VolumeInfo(name: v.volumeName ?? url.lastPathComponent, path: url.path, total: total,
                              // Hors APFS, macOS annonce 0 pour les données importantes : l'espace libre fait alors foi.
                              available: max(capacity.availableForImportantUsage ?? 0, capacity.free ?? 0), capacity: capacity)
        }
    }
}
