import Foundation

/// Traces d'un navigateur, par profil. Uniquement des fichiers entiers : aucune écriture dans les
/// bases privées. Mots de passe, favoris et clés d'accès ne sont jamais visés.
public struct BrowserTrace: Identifiable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case history, downloads, cookies, siteData, cache, session, recentItems }
    public var id: String { [browser, profile, kind.rawValue].joined(separator: "|") }
    public let browser: String
    /// App à fermer avant d'agir ; vide pour les éléments récents de macOS.
    public let bundleID: String
    public let profile: String
    public let kind: Kind
    public let paths: [String]
    public let size: Int64
}

public struct BrowserPrivacy: Sendable {
    public let home: String

    public init(home: String = FileInspector.realPath(NSHomeDirectory()) ?? NSHomeDirectory()) { self.home = home }

    // Nom, identifiant, dossier des données et dossier du cache (sous ~/Library).
    private static let chromium: [(String, String, String, String)] = [
        ("Google Chrome", "com.google.Chrome", "Application Support/Google/Chrome", "Caches/Google/Chrome"),
        ("Brave", "com.brave.Browser", "Application Support/BraveSoftware/Brave-Browser", "Caches/BraveSoftware/Brave-Browser"),
        ("Microsoft Edge", "com.microsoft.edgemac", "Application Support/Microsoft Edge", "Caches/Microsoft Edge"),
        ("Arc", "company.thebrowser.Browser", "Application Support/Arc/User Data", "Caches/Arc/User Data"),
        ("Vivaldi", "com.vivaldi.Vivaldi", "Application Support/Vivaldi", "Caches/Vivaldi"),
    ]

    public func scan() -> [BrowserTrace] { safari() + Self.chromium.flatMap(chromiumTraces) + firefox() + recentItems() }

    private func safari() -> [BrowserTrace] {
        let s = home + "/Library/Safari/", c = home + "/Library/Containers/com.apple.Safari/Data/Library/"
        return traces("Safari", "com.apple.Safari", "", [
            (.history, db(s + "History.db")),
            (.downloads, [s + "Downloads.plist"]),
            (.cookies, [c + "Cookies/Cookies.binarycookies"]),
            (.siteData, [c + "WebKit/WebsiteData"]),
            (.cache, [c + "Caches/com.apple.Safari"]),
            (.session, [s + "LastSession.plist"]),
        ])
    }

    private func chromiumTraces(_ b: (String, String, String, String)) -> [BrowserTrace] {
        let data = home + "/Library/" + b.2, cache = home + "/Library/" + b.3
        return list(data).filter { $0 == "Default" || $0.hasPrefix("Profile ") }.sorted().flatMap { name -> [BrowserTrace] in
            let p = data + "/" + name + "/"
            return traces(b.0, b.1, profileName(p) ?? name, [
                // Chrome garde l'historique et la liste des téléchargements dans la même base.
                (.history, ["History", "History-journal", "Visited Links", "Top Sites", "Top Sites-journal"].map { p + $0 }),
                (.cookies, ["Network/Cookies", "Network/Cookies-journal", "Cookies", "Cookies-journal"].map { p + $0 }),
                (.siteData, ["Local Storage", "IndexedDB", "Service Worker"].map { p + $0 }),
                (.cache, ["Cache", "Code Cache"].map { cache + "/" + name + "/" + $0 } + [p + "GPUCache"]),
                (.session, [p + "Sessions"]),
            ])
        }
    }

    /// L'historique de Firefox partage son fichier avec les favoris : il n'est donc pas proposé.
    private func firefox() -> [BrowserTrace] {
        let data = home + "/Library/Application Support/Firefox/Profiles", cache = home + "/Library/Caches/Firefox/Profiles/"
        return list(data).sorted().flatMap { name -> [BrowserTrace] in
            let p = data + "/" + name + "/"
            return traces("Firefox", "org.mozilla.firefox", name.split(separator: ".").last.map(String.init) ?? name, [
                (.cookies, db(p + "cookies.sqlite")),
                (.siteData, [p + "storage/default"]),
                (.cache, [cache + name + "/cache2"]),
                (.session, [p + "sessionstore.jsonlz4", p + "sessionstore-backups"]),
            ])
        }
    }

    /// Listes d'apps, documents et serveurs récents (jamais les favoris du Finder, dans le même dossier).
    private func recentItems() -> [BrowserTrace] {
        let dir = home + "/Library/Application Support/com.apple.sharedfilelist"
        let files = list(dir).filter { n in ["RecentApplications", "RecentDocuments", "RecentServers", "RecentHosts"].contains { n.hasPrefix("com.apple.LSSharedFileList." + $0 + ".") } }
        return traces("macOS", "", "", [(.recentItems, files.map { dir + "/" + $0 } + [dir + "/com.apple.LSSharedFileList.ApplicationRecentDocuments"])])
    }

    private func db(_ path: String) -> [String] { [path, path + "-wal", path + "-shm"] }
    private func list(_ dir: String) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] }

    private func profileName(_ dir: String) -> String? {
        guard let d = FileManager.default.contents(atPath: dir + "Preferences"), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return (j["profile"] as? [String: Any])?["name"] as? String
    }

    private func traces(_ browser: String, _ id: String, _ profile: String, _ list: [(BrowserTrace.Kind, [String])]) -> [BrowserTrace] {
        list.compactMap { kind, paths in
            let existing = paths.filter { FileManager.default.fileExists(atPath: $0) }
            guard !existing.isEmpty else { return nil }
            return BrowserTrace(browser: browser, bundleID: id, profile: profile, kind: kind, paths: existing,
                                size: existing.reduce(0) { $0 + FileInspector.allocatedSize(atPath: $1).bytes })
        }
    }

    /// Suppression directe : mettre un historique à la Corbeille ne le ferait pas disparaître.
    public func remove(_ traces: [BrowserTrace], runningBundleIDs: Set<String>) -> (report: OperationReport, stillOpen: Set<String>) {
        let open = traces.filter { runningBundleIDs.contains($0.bundleID) }
        let findings = traces.filter { !open.contains($0) }.flatMap(\.paths).compactMap { path -> Finding? in
            guard let id = try? FileInspector.identity(atPath: path) else { return nil }
            let url = URL(fileURLWithPath: path)
            return Finding(url: url, ruleID: "privacy", identity: id, allocatedBytes: 0, risk: .manual, regenerable: false, mode: .delete,
                           preselected: false, allowedRoot: url.deletingLastPathComponent())
        }
        return (FileSafety(denyList: DenyList(home: home)).execute(findings, policy: .userExplicit), Set(open.map(\.browser)))
    }
}
