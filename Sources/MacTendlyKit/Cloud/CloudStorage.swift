import Darwin
import Foundation

/// Dossiers cloud synchronisés sur ce Mac. Seules les métadonnées sont lues : rien n'est jamais téléchargé.
public struct CloudAccount: Identifiable, Hashable, Sendable {
    public enum Provider: String, CaseIterable, Sendable {
        case iCloud, googleDrive, oneDrive, dropbox
        public var name: String {
            switch self {
            case .iCloud: "iCloud Drive"
            case .googleDrive: "Google Drive"
            case .oneDrive: "OneDrive"
            case .dropbox: "Dropbox"
            }
        }
    }

    public var id: String { path }
    public let provider: Provider
    public let path: String

    public static func detect(home: String = FileInspector.realPath(NSHomeDirectory()) ?? NSHomeDirectory()) -> [CloudAccount] {
        var out: [CloudAccount] = []
        let drive = home + "/Library/Mobile Documents"
        if FileManager.default.fileExists(atPath: drive + "/com~apple~CloudDocs") { out.append(CloudAccount(provider: .iCloud, path: drive)) }
        let root = home + "/Library/CloudStorage"
        for name in ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []).sorted() {
            let provider: Provider? = name.hasPrefix("GoogleDrive") ? .googleDrive : name.hasPrefix("OneDrive") ? .oneDrive : name.hasPrefix("Dropbox") ? .dropbox : nil
            if let provider { out.append(CloudAccount(provider: provider, path: root + "/" + name)) }
        }
        return out
    }
}

public struct CloudScan: Sendable {
    /// Fichiers qui occupent de la place sur ce Mac, du plus gros au plus petit.
    public var local: [FileEntry] = []
    public var onlineOnly = 0
    /// Dossiers jamais ouverts sur ce Mac ou illisibles : leur contenu n'occupe pas de place ici.
    public var notListed = 0
    public var cancelled = false
    public var localBytes: Int64 { local.reduce(0) { $0 + $1.size } }
    public init() {}
}

public enum CloudStorage {
    static let dataless: UInt32 = 0x4000_0000 // SF_DATALESS : contenu resté en ligne

    /// Parcourt un dossier cloud sans jamais provoquer de téléchargement.
    public static func scan(_ root: String) -> CloudScan {
        var out = CloudScan()
        // Interdit au noyau de matérialiser un fichier ou dossier en ligne pour ce fil d'exécution.
        let old = getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD)
        guard setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF) == 0 else { return out }
        defer { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, old) }
        var argv: [UnsafeMutablePointer<CChar>?] = [strdup(root), nil]
        defer { free(argv[0]) }
        guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else { return out }
        defer { fts_close(fts) }
        while let e = fts_read(fts) {
            if Task.isCancelled { out.cancelled = true; break }
            switch Int32(e.pointee.fts_info) {
            case FTS_D where e.pointee.fts_statp.pointee.st_flags & dataless != 0:
                out.notListed += 1
                fts_set(fts, e, FTS_SKIP)
            case FTS_DNR, FTS_ERR, FTS_NS: out.notListed += 1
            case FTS_F:
                let st = e.pointee.fts_statp.pointee
                if st.st_flags & dataless != 0 { out.onlineOnly += 1; continue }
                let size = Int64(st.st_blocks) * 512
                let path = String(cString: e.pointee.fts_path)
                guard size > 0, !(path as NSString).lastPathComponent.hasPrefix(".") else { continue }
                out.local.append(FileEntry(path: path, size: size, modified: Date(timeIntervalSince1970: Double(st.st_mtimespec.tv_sec)), lastUsed: nil,
                                           identity: FileInspector.identity(of: st)))
            default: break
            }
        }
        out.local.sort { $0.size > $1.size }
        return out
    }

    /// Retire la copie locale d'un fichier iCloud ; il reste en ligne. Refusé si son envoi n'est pas confirmé.
    public static func evict(_ file: FileEntry) -> Bool {
        guard let id = try? FileInspector.identity(atPath: file.path), id.matches(file.identity),
              let v = try? file.url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey, .ubiquitousItemHasUnresolvedConflictsKey]),
              v.isUbiquitousItem == true, v.ubiquitousItemIsUploaded == true, v.ubiquitousItemIsUploading != true, v.ubiquitousItemHasUnresolvedConflicts != true else { return false }
        return (try? FileManager.default.evictUbiquitousItem(at: file.url)) != nil
    }
}
