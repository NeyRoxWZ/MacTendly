import Darwin
import Foundation

/// Une application installée, avec ce qu'on sait d'elle (et rien d'inventé).
public struct InstalledApp: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let bundleID: String
    public let version: String
    /// Numéro de build (CFBundleVersion) : c'est lui que Sparkle compare, pas la version affichée.
    public let build: String
    public let size: Int64
    /// Dernière ouverture selon Spotlight (approximative, parfois inconnue).
    public let lastUsed: Date?
    public let architectures: Set<String>
    public let source: Source
    public let sparkleFeed: URL?

    public enum Source: String, Sendable { case appStore, homebrew, other }

    public var archLabel: String {
        switch (architectures.contains("arm64"), architectures.contains("x86_64")) {
        case (true, true): "Universelle"
        case (true, false): "Apple Silicon"
        case (false, true): "Intel"
        default: "Inconnue"
        }
    }

    /// Non ouverte depuis six mois. Une date inconnue ne suffit pas à classer l’app comme inutilisée.
    public var isUnused: Bool {
        guard let lastUsed else { return false }
        return lastUsed < Date().addingTimeInterval(-182 * 86_400)
    }
}

public struct AppInventory: Sendable {
    public let roots: [String]

    public init(roots: [String] = ["/Applications", NSHomeDirectory() + "/Applications"]) { self.roots = roots }

    /// Apps tierces (les apps Apple, protégées par le système, sont exclues).
    public func scan() -> [InstalledApp] {
        var out: [InstalledApp] = []
        for root in roots {
            for path in Self.bundles(in: root, depth: 2) {
                if Task.isCancelled { return [] }
                autoreleasepool {
                    if let app = Self.read(path), !app.bundleID.hasPrefix("com.apple.") { out.append(app) }
                }
            }
        }
        return out.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func bundles(in dir: String, depth: Int) -> [String] {
        guard depth > 0, let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return [] }
        return names.flatMap { name -> [String] in
            let p = dir + "/" + name
            guard let id = try? FileInspector.identity(atPath: p), id.kind == .directory else { return [] }
            return name.hasSuffix(".app") ? [p] : bundles(in: p, depth: depth - 1)
        }
    }

    public static func read(_ path: String) -> InstalledApp? {
        guard let bundle = Bundle(path: path), let info = bundle.infoDictionary,
              let bid = info["CFBundleIdentifier"] as? String else { return nil }
        let name = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String)
            ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let source: InstalledApp.Source = FileManager.default.fileExists(atPath: path + "/Contents/_MASReceipt/receipt") ? .appStore
            : (homebrewCaskApps.contains((path as NSString).lastPathComponent) ? .homebrew : .other)
        return InstalledApp(path: path, name: name, bundleID: bid,
                            version: (info["CFBundleShortVersionString"] as? String) ?? (info["CFBundleVersion"] as? String) ?? "?",
                            build: (info["CFBundleVersion"] as? String) ?? "",
                            size: FileInspector.allocatedSize(atPath: path).bytes,
                            lastUsed: MyFilesScanner.lastUsed(URL(fileURLWithPath: path)),
                            architectures: bundle.executablePath.map(architectures) ?? [],
                            source: source,
                            sparkleFeed: (info["SUFeedURL"] as? String).flatMap(URL.init(string:)))
    }

    /// Noms des .app installés par Homebrew (Caskroom).
    static let homebrewCaskApps: Set<String> = {
        var names = Set<String>()
        for room in ["/opt/homebrew/Caskroom", "/usr/local/Caskroom"] {
            for cask in (try? FileManager.default.contentsOfDirectory(atPath: room)) ?? [] {
                for version in (try? FileManager.default.contentsOfDirectory(atPath: room + "/" + cask)) ?? [] {
                    for f in (try? FileManager.default.contentsOfDirectory(atPath: room + "/" + cask + "/" + version)) ?? []
                    where f.hasSuffix(".app") { names.insert(f) }
                }
            }
        }
        return names
    }()

    /// Architectures d'un exécutable Mach-O (lecture de l'en-tête, sans l'exécuter).
    static func architectures(_ path: String) -> Set<String> {
        guard let h = FileHandle(forReadingAtPath: path), let head = try? h.read(upToCount: 4096) else { return [] }
        try? h.close()
        guard head.count >= 8 else { return [] }
        func u32(_ o: Int, big: Bool) -> UInt32 {
            let v = head.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) }
            return big ? UInt32(bigEndian: v) : v
        }
        func name(_ cpu: UInt32) -> String? {
            switch cpu { case 0x0100_000C: "arm64"; case 0x0100_0007: "x86_64"; default: nil }
        }
        let magic = u32(0, big: true)
        if magic == 0xCAFE_BABE || magic == 0xCAFE_BABF { // binaire universel
            let n = Int(u32(4, big: true)), step = magic == 0xCAFE_BABE ? 20 : 32
            return Set((0..<min(n, 8)).compactMap { i in 8 + i * step + 4 <= head.count ? name(u32(8 + i * step, big: true)) : nil })
        }
        if u32(0, big: false) == 0xFEED_FACF { return Set([name(u32(4, big: false))].compactMap { $0 }) }
        return []
    }
}
