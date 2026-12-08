import Darwin
import Foundation

/// Valide la disponibilité locale d'un fichier avant de passer son URL à Coup d'œil.
public enum FilePreview {
    public static func localURL(_ url: URL) -> URL? {
        guard url.isFileURL, FileInspector.realPath(url.path) == url.path else { return nil }
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0, metadata.st_flags & CloudStorage.dataless == 0 else { return nil }
        let kind = FileInspector.kind(of: metadata)
        guard kind == .file || kind == .directory else { return nil }
        return url
    }
}
