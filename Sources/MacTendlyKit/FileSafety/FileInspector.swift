import Darwin
import Foundation

/// Lecture de bas niveau, sans jamais suivre de lien symbolique.
public enum FileInspector {
    public static func identity(atPath path: String) throws -> FileIdentity {
        var st = stat()
        guard lstat(path, &st) == 0 else {
            throw errno == ENOENT ? FileSafetyError.notFound : FileSafetyError.system(operation: "lstat", errno: errno)
        }
        return identity(of: st)
    }

    static func identity(of st: stat) -> FileIdentity {
        FileIdentity(device: st.st_dev, inode: st.st_ino, kind: kind(of: st),
                     modifiedSeconds: Int64(st.st_mtimespec.tv_sec), modifiedNanoseconds: Int64(st.st_mtimespec.tv_nsec),
                     linkCount: st.st_nlink)
    }

    static func kind(of st: stat) -> FileIdentity.Kind {
        switch st.st_mode & S_IFMT {
        case S_IFDIR: .directory
        case S_IFREG: .file
        case S_IFLNK: .symlink
        default: .other
        }
    }

    /// Chemin canonique d'un parent existant (résout les liens symboliques).
    public static func realPath(_ path: String) -> String? {
        guard let p = realpath(path, nil) else { return nil }
        defer { free(p) }
        return String(cString: p)
    }

    /// Chemin canonique d'un élément : parent résolu + dernier composant tel quel
    /// (le dernier composant n'est jamais suivi, même si c'est un lien).
    public static func canonicalPath(_ path: String) -> String? {
        let url = URL(fileURLWithPath: path)
        guard let parent = realPath(url.deletingLastPathComponent().path) else { return nil }
        return parent == "/" ? "/" + url.lastPathComponent : parent + "/" + url.lastPathComponent
    }

    /// Espace physique d'une arborescence : sans suivre les liens, sans changer de volume,
    /// liens physiques comptés une fois. Les éléments illisibles sont ignorés (comptés dans `unreadable`).
    public static func allocatedSize(atPath path: String) -> (bytes: Int64, unreadable: Int) {
        var st = stat()
        guard lstat(path, &st) == 0 else { return (0, 1) }
        var seen = Set<UInt64>()
        var unreadable = 0
        let bytes = measure(path: path, st: st, device: st.st_dev, seen: &seen, unreadable: &unreadable)
        return (bytes, unreadable)
    }

    /// Espace occupé par l'entrée elle-même (sans son contenu).
    public static func allocatedSize(ofSingle path: String) -> Int64 {
        var st = stat()
        return lstat(path, &st) == 0 ? Int64(st.st_blocks) * 512 : 0
    }

    private static func measure(path: String, st: stat, device: Int32, seen: inout Set<UInt64>, unreadable: inout Int) -> Int64 {
        var total: Int64 = 0
        if st.st_nlink > 1 && (st.st_mode & S_IFMT) != S_IFDIR {
            guard seen.insert(st.st_ino).inserted else { return 0 }
        }
        total += Int64(st.st_blocks) * 512
        guard (st.st_mode & S_IFMT) == S_IFDIR else { return total }
        guard let dir = opendir(path) else { unreadable += 1; return total }
        defer { closedir(dir) }
        while let entry = readdir(dir) {
            let name = entryName(entry)
            if name == "." || name == ".." { continue }
            let child = path + "/" + name
            var cst = stat()
            guard lstat(child, &cst) == 0 else { unreadable += 1; continue }
            guard cst.st_dev == device else { continue } // ne traverse pas les volumes montés
            total += measure(path: child, st: cst, device: device, seen: &seen, unreadable: &unreadable)
        }
        return total
    }

    static func entryName(_ entry: UnsafeMutablePointer<dirent>) -> String {
        withUnsafePointer(to: &entry.pointee.d_name) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(cString: $0) }
        }
    }
}
