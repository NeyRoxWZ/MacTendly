import Foundation

/// Fichier associé à une app, avec la preuve qui le relie à elle.
public struct AppFile: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    public let kind: Kind
    public let evidence: Evidence
    public let size: Int64
    public let identity: FileIdentity

    public init(path: String, kind: Kind, evidence: Evidence, size: Int64, identity: FileIdentity) {
        self.path = path
        self.kind = kind
        self.evidence = evidence
        self.size = size
        self.identity = identity
    }

    public enum Kind: String, Sendable {
        case applicationSupport, caches, preferences, containers, groupContainers, savedState, logs, webData, launchAgents
    }

    /// Une simple ressemblance de nom ne suffit jamais à présélectionner une suppression.
    public enum Evidence: String, Sendable {
        /// Identifiant d'app exact dans le nom, ou agent qui lance l'exécutable de l'app.
        case bundleID
        /// Nom de l'app seulement : présenté pour examen, jamais présélectionné.
        case nameOnly
    }

    public var finding: Finding {
        Finding(url: URL(fileURLWithPath: path), ruleID: "apps", identity: identity, allocatedBytes: size,
                risk: evidence == .bundleID ? .caution : .manual, regenerable: false, mode: .trash,
                preselected: false, allowedRoot: URL(fileURLWithPath: path).deletingLastPathComponent())
    }
}

/// Recherche des fichiers d'une app (désinstallation) et des restes d'apps supprimées.
public struct AppRemnants: Sendable {
    public let home: String

    public init(home: String = FileInspector.realPath(NSHomeDirectory()) ?? NSHomeDirectory()) { self.home = home }

    private var locations: [(String, AppFile.Kind)] {
        let list: [(String, AppFile.Kind)] = [("/Library/Application Support", .applicationSupport), ("/Library/Caches", .caches),
         ("/Library/Preferences", .preferences), ("/Library/Containers", .containers),
         ("/Library/Group Containers", .groupContainers), ("/Library/Saved Application State", .savedState),
         ("/Library/Logs", .logs), ("/Library/HTTPStorages", .webData), ("/Library/WebKit", .webData),
         ("/Library/LaunchAgents", .launchAgents)]
        return list.map { (home + $0.0, $0.1) }
    }

    /// Fichiers d'une app installée.
    public func files(bundleID: String, name: String, executable: String? = nil) -> [AppFile] {
        var out: [AppFile] = []
        let lowerID = bundleID.lowercased()
        for (dir, kind) in locations {
            for entry in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] {
                let lower = entry.lowercased()
                let path = dir + "/" + entry
                var evidence: AppFile.Evidence?
                if lower == lowerID || lower.hasPrefix(lowerID + ".") || (kind == .groupContainers && lower.hasSuffix("." + lowerID)) {
                    evidence = .bundleID
                } else if kind == .launchAgents, let exe = executable, Self.agent(path, launches: exe) {
                    evidence = .bundleID
                } else if lower == name.lowercased(), [.applicationSupport, .caches, .logs].contains(kind) {
                    evidence = .nameOnly
                }
                if let evidence, let f = file(path, kind, evidence) { out.append(f) }
            }
        }
        return out
    }

    /// Restes : éléments nommés par un identifiant d'app qui n'existe plus sur ce Mac.
    /// Seule preuve retenue : l'identifiant exact (jamais un nom approximatif).
    /// Composants partagés ou outils (pas des apps) : jamais des restes.
    static let sharedPrefixes = ["org.sparkle-project.", "org.swift.", "com.google.keystone", "com.google.googleupdater",
                                 "com.microsoft.autoupdate", "com.adobe.acc", "com.adobe.dunamis", "com.adobe.ngl",
                                 "com.github.", "org.python.", "org.nodejs.", "com.docker.", "io.sentry.", "com.crashlytics."]

    /// Éditeur d'un identifiant (« com.adobe » pour « com.adobe.Photoshop »).
    public static func vendor(_ bundleID: String) -> String {
        bundleID.lowercased().split(separator: ".").prefix(2).joined(separator: ".")
    }

    /// `installedVendors` : éditeurs ayant encore une app installée. Leurs fichiers peuvent être
    /// partagés entre apps : ils ne sont jamais présentés comme restes.
    public func leftovers(isInstalled: (String) -> Bool, installedVendors: Set<String> = []) -> [AppFile] {
        var out: [AppFile] = []
        for (dir, kind) in locations where kind != .launchAgents {
            for entry in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] {
                var id = entry
                for ext in [".plist", ".savedState", ".binarycookies"] where id.hasSuffix(ext) { id = String(id.dropLast(ext.count)) }
                if kind == .groupContainers { continue } // partagés entre apps d'un éditeur : jamais traités comme restes
                let lower = id.lowercased()
                guard Self.looksLikeBundleID(id), !lower.hasPrefix("com.apple."), !isInstalled(id),
                      !installedVendors.contains(Self.vendor(id)),
                      !Self.sharedPrefixes.contains(where: { lower.hasPrefix($0) }) else { continue }
                if let f = file(dir + "/" + entry, kind, .bundleID) { out.append(f) }
            }
        }
        return out.sorted { $0.size > $1.size }
    }

    static func looksLikeBundleID(_ s: String) -> Bool {
        let parts = s.split(separator: ".")
        guard parts.count >= 3, parts.allSatisfy({ !$0.isEmpty }) else { return false }
        return ["com", "org", "net", "io", "app", "dev", "co", "de", "fr", "us", "ru", "jp", "uk", "me", "ch"].contains(String(parts[0]).lowercased())
    }

    static func agent(_ plist: String, launches exe: String) -> Bool {
        guard let d = NSDictionary(contentsOfFile: plist) else { return false }
        let args = (d["ProgramArguments"] as? [String] ?? []) + [d["Program"] as? String].compactMap { $0 }
        let appRoot = exe.components(separatedBy: ".app/").first.map { $0 + ".app/" } ?? exe
        return args.contains { $0.hasPrefix(appRoot) }
    }

    private func file(_ path: String, _ kind: AppFile.Kind, _ evidence: AppFile.Evidence) -> AppFile? {
        guard let id = try? FileInspector.identity(atPath: path) else { return nil }
        return AppFile(path: path, kind: kind, evidence: evidence, size: FileInspector.allocatedSize(atPath: path).bytes, identity: id)
    }
}
