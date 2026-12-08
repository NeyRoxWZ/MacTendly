import Foundation

/// Mise à jour disponible pour une app, avec sa source.
public struct AppUpdate: Identifiable, Hashable, Sendable {
    public var id: String { app.path }
    public let app: InstalledApp
    public let latest: String
    public let source: Source
    /// Page à ouvrir (App Store, notes de version).
    public let link: URL?
    /// Sparkle : archive de la nouvelle version et sa signature EdDSA (base64), si publiées.
    public var download: URL? = nil
    public var edSignature: String? = nil
    public var minimumSystemVersion: String? = nil
    /// Homebrew : empreinte de l'archive publiée dans le catalogue.
    public var sha256: String? = nil

    public enum Source: String, Sendable { case appStore, sparkle, homebrew }

    public var isInstallable: Bool {
        guard let download, UpdateTransport.accepts(download) else { return false }
        switch source {
        case .appStore: return false
        case .sparkle: return true
        case .homebrew: return UpdateTransport.acceptsArchive(download) && HomebrewCatalog.digest(sha256) != nil
        }
    }
}

/// Les flux de l'App Store et de Sparkle restent prioritaires. Le catalogue Homebrew est global,
/// et la comparaison avec l'inventaire des apps reste locale.
public struct UpdateChecker: Sendable {
    private let homebrew: HomebrewCatalogCache
    private let fetchPrimary: @Sendable (URL) async throws -> Data

    public init() { self.init(homebrew: .shared) }

    init(homebrew: HomebrewCatalogCache, fetchPrimary: @escaping @Sendable (URL) async throws -> Data = { try await Self.fetch($0) }) {
        self.homebrew = homebrew
        self.fetchPrimary = fetchPrimary
    }

    public func check(_ apps: [InstalledApp]) async -> [AppUpdate] {
        var updates = await withTaskGroup(of: AppUpdate?.self) { group in
            var results: [AppUpdate] = []
            var running = 0
            for app in apps where app.source == .appStore || app.sparkleFeed != nil {
                if running >= 8, let r = await group.next() { running -= 1; if let r { results.append(r) } }
                group.addTask { await self.check(app) }
                running += 1
            }
            for await r in group { if let r { results.append(r) } }
            return results
        }
        let matched = Set(updates.map(\.id))
        let remaining = apps.filter { $0.source != .appStore && !matched.contains($0.id) }
        if !Task.isCancelled, !remaining.isEmpty, let catalog = await homebrew.catalog() {
            updates.append(contentsOf: remaining.compactMap(catalog.update(for:)))
        }
        return updates.sorted { $0.app.name.localizedStandardCompare($1.app.name) == .orderedAscending }
    }

    func check(_ app: InstalledApp) async -> AppUpdate? {
        if app.source == .appStore {
            guard let url = URL(string: "https://itunes.apple.com/lookup?bundleId=\(app.bundleID)&entity=macSoftware"),
                  let data = try? await fetchPrimary(url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let first = (json["results"] as? [[String: Any]])?.first,
                  let latest = first["version"] as? String,
                  Self.isNewer(latest, than: app.version) else { return nil }
            return AppUpdate(app: app, latest: latest, source: .appStore,
                             link: (first["trackViewUrl"] as? String).flatMap(URL.init(string:)))
        }
        guard let feed = app.sparkleFeed, feed.scheme == "https", let data = try? await fetchPrimary(feed),
              let latest = Self.latestSparkleVersion(data, installedBuild: app.build),
              Self.isNewer(latest.build, than: app.build) else { return nil }
        return AppUpdate(app: app, latest: latest.version, source: .sparkle, link: latest.notes,
                         download: latest.url, edSignature: latest.signature, minimumSystemVersion: latest.minOS)
    }

    static func fetch(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("MacTendly", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 5_000_000 else { throw URLError(.badServerResponse) }
        return data
    }

    /// Version la plus récente d'un flux Sparkle (appcast), dans le canal stable ou celui de la version installée.
    static func latestSparkleVersion(_ data: Data, installedBuild: String) -> AppcastItem? {
        let parser = AppcastParser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.shouldResolveExternalEntities = false
        guard xml.parse() || !parser.items.isEmpty else { return nil }
        // Seules les versions compatibles avec ce macOS sont retenues.
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let current = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        let channel = parser.items.first { $0.build == installedBuild }?.channel
        return parser.items.filter { ($0.channel == nil || $0.channel == channel) && ($0.minOS.map { !isNewer($0, than: current) } ?? true) }
            .max { isNewer($1.build, than: $0.build) }
    }

    /// Comparaison de versions numériques (« 1.10 » > « 1.9 »).
    public static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        let pb = b.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard !pa.isEmpty, !pb.isEmpty else { return false }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

struct AppcastItem { var version = "", build = ""; var channel: String?, notes: URL?, url: URL?, signature: String?, minOS: String? }

private final class AppcastParser: NSObject, XMLParserDelegate {
    var items: [AppcastItem] = []
    private var current: AppcastItem?
    private var text = ""

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        text = ""
        if name == "item" { current = AppcastItem() }
        // Les .delta ne sont que des correctifs partiels : seule l'archive complète compte.
        if name == "enclosure", current != nil, attributes["sparkle:deltaFrom"] == nil {
            if let v = attributes["sparkle:shortVersionString"] { current?.version = v }
            if let b = attributes["sparkle:version"] { current?.build = b }
            current?.url = attributes["url"].flatMap(URL.init(string:))
            current?.signature = attributes["sparkle:edSignature"]
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "sparkle:shortVersionString": if !t.isEmpty { current?.version = t }
        case "sparkle:version": if !t.isEmpty { current?.build = t }
        case "sparkle:channel": if !t.isEmpty { current?.channel = t }
        case "sparkle:releaseNotesLink": current?.notes = URL(string: t)
        case "sparkle:minimumSystemVersion": current?.minOS = t
        case "item":
            if var c = current, !c.build.isEmpty {
                if c.version.isEmpty { c.version = c.build }
                items.append(c)
            }
            current = nil
        default: break
        }
    }
}
