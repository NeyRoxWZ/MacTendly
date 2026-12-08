import Foundation

/// Une action du Finder doit porter sur un dossier local explicite. L'analyse ne fait que lire :
/// la liste de refus concerne les suppressions et écarterait Téléchargements ou Applications.
public enum FinderScanTarget {
    public static func folder(from selection: [URL], exclusions: [String]) -> String? {
        guard selection.count == 1, let url = selection.first, url.isFileURL,
              url.host == nil || url.host == "" || url.host == "localhost",
              let path = FileInspector.realPath(url.path), path == url.path, path != "/",
              (try? FileInspector.identity(atPath: path))?.kind == .directory,
              let info = try? url.resourceValues(forKeys: [.volumeIsLocalKey, .isPackageKey]),
              info.volumeIsLocal == true, info.isPackage != true,
              !ProtectedLocations.contains(path, in: Set(exclusions)) else { return nil }
        return path
    }
}
