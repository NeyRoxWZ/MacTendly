import Foundation

/// Lecture locale du catalogue public. Aucune instruction de cask n'est exécutée.
struct HomebrewCatalog: Sendable {
    struct Platform: Sendable {
        enum Architecture: String, Sendable { case arm, intel }

        let architecture: Architecture
        let majorVersion: Int

        static var current: Self {
            var arm: Int32 = 0
            var length = MemoryLayout.size(ofValue: arm)
            sysctlbyname("hw.optional.arm64", &arm, &length, nil, 0)
            return Self(architecture: arm == 1 ? .arm : .intel,
                        majorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
        }

        // L'API définit une variation par couple architecture/version de macOS.
        // La fiche de base est la variante par défaut publiée par Homebrew.
        var tag: String? {
            let names = [14: "sonoma", 15: "sequoia", 26: "tahoe", 27: "golden_gate"]
            return names[majorVersion].map { architecture == .arm ? "arm64_" + $0 : $0 }
        }
    }

    private struct Offer: Sendable {
        let names: Set<String>
        let bundleIDs: Set<String>
        let version: String?
        let homepage: URL?
        let download: URL?
        let digest: String?
    }

    private let byName: [String: [Offer]]

    init(data: Data, platform: Platform) throws {
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]], !rows.isEmpty else {
            throw URLError(.cannotParseResponse)
        }
        var index: [String: [Offer]] = [:]
        for base in rows {
            let variations = base["variations"] as? [String: [String: Any]] ?? [:]
            let row = base.merging(platform.tag.flatMap { variations[$0] } ?? [:]) { _, override in override }
            let artifacts = row["artifacts"] as? [[String: Any]] ?? []
            let names = Set(artifacts.compactMap(Self.appName))
            guard !names.isEmpty else { continue }
            let bundleIDs = Set(artifacts.flatMap(Self.bundleIDs))
            let homepage = UpdateTransport.httpsURL(row["homepage"] as? String)
            let version = (row["version"] as? String)?.split(separator: ",", maxSplits: 1).first
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            let depends = row["depends_on"] as? [String: Any] ?? [:]
            let supported = Self.supports(platform, depends: depends)
            let unknownVariation = platform.tag == nil && variations.keys.contains { !$0.hasSuffix("_linux") }
            let available = supported && !unknownVariation && (row["disabled"] as? Bool != true)

            // Seuls les casks qui livrent une app directement sont installables. Les paquets,
            // scripts, dépendances et autres opérations sont laissés à l'éditeur.
            let simpleArtifacts = artifacts.allSatisfy {
                Set($0.keys).isSubset(of: ["app", "target", "uninstall", "zap"])
            }
            let simpleDependencies = depends.keys.allSatisfy { ["arch", "macos", "maximum_macos"].contains($0) }
            let plainDownload = available && simpleArtifacts && simpleDependencies && names.count == 1
            let download = plainDownload ? UpdateTransport.httpsURL(row["url"] as? String) : nil
            let digest = plainDownload ? Self.digest(row["sha256"] as? String) : nil
            let offer = Offer(names: names, bundleIDs: bundleIDs, version: available ? version : nil,
                              homepage: homepage, download: download, digest: digest)
            for name in offer.names { index[name, default: []].append(offer) }
        }
        guard !index.isEmpty else { throw URLError(.cannotParseResponse) }
        byName = index
    }

    func update(for app: InstalledApp) -> AppUpdate? {
        guard app.source != .appStore,
              let matches = byName[Self.normalized(URL(fileURLWithPath: app.path).lastPathComponent)] else { return nil }

        let exact = matches.filter { $0.bundleIDs.contains(app.bundleID.lowercased()) }
        let eligible = exact.isEmpty ? matches.filter { $0.bundleIDs.isEmpty } : exact
        guard eligible.count == 1, let offer = eligible.first, let version = offer.version,
              version.lowercased() != "latest", UpdateChecker.isNewer(version, than: app.version) else { return nil }

        let signedFeedKey = Bundle(path: app.path)?.object(forInfoDictionaryKey: "SUPublicEDKey") as? String
        let installable = signedFeedKey == nil && offer.digest != nil
            && offer.download.map(UpdateTransport.acceptsArchive) == true
        guard installable || offer.homepage != nil else { return nil }
        return AppUpdate(app: app, latest: version, source: .homebrew, link: offer.homepage,
                         download: installable ? offer.download : nil, sha256: installable ? offer.digest : nil)
    }

    static func digest(_ value: String?) -> String? {
        guard let value, value.utf8.count == 64,
              value.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) })
        else { return nil }
        return value.lowercased()
    }

    private static func normalized(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }

    private static func appName(_ artifact: [String: Any]) -> String? {
        guard let values = artifact["app"] as? [Any], let source = values.first as? String else { return nil }
        let options = values.dropFirst().first as? [String: Any]
        let path = (artifact["target"] as? String) ?? (options?["target"] as? String) ?? source
        let name = (path as NSString).lastPathComponent
        return name.lowercased().hasSuffix(".app") ? normalized(name) : nil
    }

    private static func bundleIDs(_ artifact: [String: Any]) -> [String] {
        let actions = artifact["uninstall"] as? [[String: Any]] ?? []
        return actions.flatMap { action in
            if let value = action["quit"] as? String { return [value.lowercased()] }
            return (action["quit"] as? [String] ?? []).map { $0.lowercased() }
        }
    }

    private static func supports(_ platform: Platform, depends: [String: Any]) -> Bool {
        if let architectures = depends["arch"] as? [[String: Any]], !architectures.isEmpty,
           !architectures.contains(where: {
               ($0["type"] as? String) == platform.architecture.rawValue && ($0["bits"] as? Int) == 64
           }) { return false }

        for key in ["macos", "maximum_macos"] {
            guard let conditions = depends[key] as? [String: [String]] else { continue }
            for (comparison, versions) in conditions {
                let majors = versions.compactMap { Int($0.split(separator: ".").first ?? "") }
                guard majors.count == versions.count else { return false }
                let compatible = switch comparison {
                case ">=": majors.contains { platform.majorVersion >= $0 }
                case "<=": majors.contains { platform.majorVersion <= $0 }
                case "==": majors.contains(platform.majorVersion)
                default: false
                }
                if !compatible { return false }
            }
        }
        return true
    }
}

/// Une seule requête sans nom d'application. L'index et le fichier de cache expirent après 24 h.
actor HomebrewCatalogCache {
    static let endpoint = URL(string: "https://formulae.brew.sh/api/cask.json")!
    static let maxAge: TimeInterval = 24 * 60 * 60
    private static let maxBytes = 32 * 1_048_576
    static let shared = HomebrewCatalogCache(url: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("MacTendly/Homebrew/cask.json"))

    private let url: URL?
    private let platform: HomebrewCatalog.Platform
    private let now: @Sendable () -> Date
    private let fetch: @Sendable () async throws -> Data
    private var cached: (catalog: HomebrewCatalog, date: Date)?
    private var pending: Task<HomebrewCatalog?, Never>?

    init(url: URL? = nil, platform: HomebrewCatalog.Platform = .current,
         now: @escaping @Sendable () -> Date = { .now },
         fetch: @escaping @Sendable () async throws -> Data = { try await HomebrewCatalogCache.download() }) {
        self.url = url
        self.platform = platform
        self.now = now
        self.fetch = fetch
    }

    func catalog() async -> HomebrewCatalog? {
        let date = now()
        if let cached, Self.isFresh(cached.date, at: date) { return cached.catalog }
        if let pending { return await pending.value }
        if let url, let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
           Self.isFresh(modified, at: date),
           let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count <= Self.maxBytes,
           let catalog = try? HomebrewCatalog(data: data, platform: platform) {
            cached = (catalog, modified)
            return catalog
        }

        let query = Task { [fetch, platform, url, now] () -> HomebrewCatalog? in
            guard let data = try? await fetch(), data.count <= Self.maxBytes,
                  let catalog = try? HomebrewCatalog(data: data, platform: platform) else { return nil }
            if let url { try? Self.store(data, at: url, date: now()) }
            return catalog
        }
        pending = query
        let result = await query.value
        if let result { cached = (result, now()) }
        pending = nil
        return result
    }

    private static func isFresh(_ stored: Date, at now: Date) -> Bool {
        let age = now.timeIntervalSince(stored)
        return age >= 0 && age < maxAge
    }

    /// Écrit et renomme sur le même volume pour éviter un cache partiel visible entre processus.
    private static func store(_ data: Data, at url: URL, date: Date) throws {
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let temp = parent.appendingPathComponent(".cask-" + UUID().uuidString)
        try data.write(to: temp, options: .withoutOverwriting)
        let identity = try FileInspector.identity(atPath: temp.path)
        defer {
            let tempFile = Finding(url: temp, ruleID: "homebrew-cache", identity: identity, allocatedBytes: 0,
                                   risk: .safe, regenerable: true, mode: .delete, preselected: false, allowedRoot: parent)
            if FileManager.default.fileExists(atPath: temp.path) {
                _ = FileSafety().execute([tempFile], policy: .userExplicit)
            }
        }
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: temp.path)
        let destination = parent.appendingPathComponent(url.lastPathComponent)
        guard rename(temp.path, destination.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private static func download() async throws -> Data {
        let session = UpdateTransport.session(host: endpoint.host)
        defer { session.finishTasksAndInvalidate() }
        let request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        let (bytes, response) = try await session.bytes(for: request)
        guard UpdateTransport.accepts(response, host: endpoint.host) else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maxBytes else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }
}
