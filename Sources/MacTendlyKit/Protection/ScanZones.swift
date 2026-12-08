import Darwin
import Foundation

/// Dossier ou fichier à contrôler, et ce qu'on y regarde.
public struct ScanZone: Sendable, Hashable {
    public enum Depth: Int, Sendable {
        /// Ce qui peut se lancer, reconnu à son contenu même sous un faux nom, et les documents à risque hors des apps.
        case launchable
        /// En plus, dans les apps : pages, scripts et réglages.
        case risky
        case everything
    }
    public let path: String
    public let depth: Depth
    public init(_ path: String, _ depth: Depth = .everything) { self.path = path; self.depth = depth }
}

/// Fichier retenu, avec de quoi savoir s'il a changé depuis sa dernière vérification.
struct ScanCandidate: Sendable {
    let path: String
    let size: Int64
    /// Volume, inode, taille, dates de contenu et d'état. La date d'état ne peut pas être remise en arrière par un programme ordinaire.
    let stamp: String
}

extension Antivirus {
    /// Zones de l’analyse rapide : emplacements courants d’arrivée et d’installation des logiciels malveillants.
    /// intermédiaire, davantage d'endroits et de types de fichiers ; complète, tout.
    public static func zones(_ mode: Mode, home: String = NSHomeDirectory()) -> [ScanZone] {
        switch mode {
        case .quick: quickZones(home: home) + startupPrograms
        case .intermediate: intermediateZones(home: home) + startupPrograms
        case .full: [home, "/Applications", "/Library", "/Users/Shared", "/opt/homebrew", "/usr/local"].map { ScanZone($0) }
        }
    }

    private static var startupPrograms: [ScanZone] {
        StartupItems.scan().map(\.program).filter { p in
            p.hasPrefix("/") && FileInspector.realPath(p).flatMap { try? FileInspector.identity(atPath: $0) }?.kind == .file
        }.map { ScanZone($0) }
    }

    static func quickZones(home: String, system: String = "") -> [ScanZone] {
        // Arrivée, lancement automatique et modules chargés par macOS ou les navigateurs : tout est lu.
        let modules = ["LaunchAgents", "Services", "Input Methods", "Internet Plug-Ins", "PreferencePanes", "QuickLook", "Screen Savers", "ScriptingAdditions", "Spotlight"]
        let shell = [".zshrc", ".zshenv", ".zprofile", ".zlogin", ".bashrc", ".bash_profile", ".profile"]
        let full = [home + "/Downloads", system + "/Users/Shared", system + "/Library/LaunchDaemons", system + "/Library/StartupItems", system + "/Library/PrivilegedHelperTools"]
            + modules.flatMap { [home + "/Library/" + $0, system + "/Library/" + $0] } + shell.map { home + "/" + $0 } + browserExtensions(home: home)
        let launchable = [home + "/Desktop", home + "/Documents", home + "/Applications", system + "/Applications", home + "/Library/Application Support",
                          system + "/Library/Application Support", system + "/private/tmp", system + "/private/var/tmp"]
        return full.map { ScanZone($0) } + launchable.map { ScanZone($0, .launchable) }
    }

    static func intermediateZones(home: String, system: String = "") -> [ScanZone] {
        quickZones(home: home, system: system).filter { $0.depth == .everything }
            + [home + "/Desktop", home + "/Documents"].map { ScanZone($0) }
            + [home, system + "/Applications", system + "/Library", system + "/opt/homebrew", system + "/usr/local", system + "/private/tmp", system + "/private/var/tmp"].map { ScanZone($0, .risky) }
    }

    /// Extensions des navigateurs de la famille Chromium, profil par profil.
    private static func browserExtensions(home: String) -> [String] {
        let base = home + "/Library/Application Support/"
        return ["Google/Chrome", "BraveSoftware/Brave-Browser", "Microsoft Edge", "Vivaldi", "Arc/User Data", "Chromium", "com.operasoftware.Opera"].flatMap { browser in
            ((try? FileManager.default.contentsOfDirectory(atPath: base + browser)) ?? []).map { base + browser + "/" + $0 + "/Extensions" }
        }.filter { FileManager.default.fileExists(atPath: $0) }
    }

    /// Fichiers à contrôler : jamais un lien symbolique, jamais un fichier iCloud non téléchargé.
    func files(in zones: [ScanZone], mode: Mode, exclusions: [String]) -> (list: [ScanCandidate], skipped: Int) {
        let excluded = Set((exclusions + [root.path, Quarantine().root.path]).map { FileInspector.realPath($0) ?? $0 })
        let limit = Self.maxFileSize(mode)
        var seen = Set<String>(), list: [ScanCandidate] = [], uncertain: [(ScanCandidate, executable: Bool)] = [], skipped = 0
        func isExcluded(_ path: String) -> Bool { excluded.contains { path == $0 || path.hasPrefix($0 + "/") } }
        // Le plus complet d'abord : un fichier vu deux fois garde le contrôle le plus large.
        for zone in zones.sorted(by: { $0.depth.rawValue > $1.depth.rawValue }) {
            // Un programme lancé au démarrage ou un dossier choisi peut passer par un lien (Homebrew, /tmp) : on analyse sa vraie cible.
            guard let target = FileInspector.realPath(zone.path), !isExcluded(target), let start = strdup(target) else { continue }
            defer { free(start) }
            var paths: [UnsafeMutablePointer<CChar>?] = [start, nil]
            guard let walk = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { skipped += 1; continue }
            defer { fts_close(walk) }
            while let entry = fts_read(walk) {
                if Task.isCancelled { return (list, skipped) }
                switch Int32(entry.pointee.fts_info) {
                case FTS_D:
                    if excluded.contains(String(cString: entry.pointee.fts_path)) { fts_set(walk, entry, FTS_SKIP) }
                case FTS_DNR, FTS_ERR, FTS_NS: skipped += 1
                case FTS_F:
                    let path = String(cString: entry.pointee.fts_path), s = entry.pointee.fts_statp.pointee
                    if s.st_flags & CloudStorage.dataless != 0 || s.st_size == 0 || seen.contains(path) || excluded.contains(path) { continue }
                    let file = ScanCandidate(path: path, size: s.st_size, stamp: "\(s.st_dev):\(s.st_ino):\(s.st_size):\(s.st_mtimespec.tv_sec).\(s.st_mtimespec.tv_nsec):\(s.st_ctimespec.tv_sec).\(s.st_ctimespec.tv_nsec)")
                    if zone.depth != .everything, !Self.hasRiskyName(path, zone.depth) {
                        uncertain.append((file, s.st_mode & 0o111 != 0))
                        continue
                    }
                    seen.insert(path)
                    if file.size > limit { skipped += 1 } else { list.append(file) }
                default: break
                }
            }
        }
        // Lire le début de centaines de milliers de fichiers : réparti sur tous les cœurs.
        let pending = uncertain.filter { seen.insert($0.0.path).inserted }
        let verdicts = ParallelFlags(pending.count)
        let chunk = 512
        DispatchQueue.concurrentPerform(iterations: (pending.count + chunk - 1) / chunk) { c in
            for i in c * chunk..<min(pending.count, (c + 1) * chunk) where !Task.isCancelled {
                let (file, executable) = pending[i]
                if Self.isProgram(file.path, isExecutable: executable && !file.path.contains(".app/")) { verdicts.set(i) }
            }
        }
        for (i, file) in pending.enumerated() where verdicts[i] {
            if file.0.size > limit { skipped += 1 } else { list.append(file.0) }
        }
        return (list, skipped)
    }

    private static func hasRiskyName(_ path: String, _ depth: ScanZone.Depth) -> Bool {
        let ext = (path as NSString).pathExtension.lowercased()
        return riskyExtensions.contains(ext) && !(depth == .launchable && path.contains(".app/") && appContent.contains(ext))
    }
}

/// Un octet par élément, écrit par un seul fil chacun.
private final class ParallelFlags: @unchecked Sendable {
    private let storage: UnsafeMutableBufferPointer<UInt8>
    init(_ count: Int) { storage = .allocate(capacity: count); storage.initialize(repeating: 0) }
    deinit { storage.deallocate() }
    func set(_ i: Int) { storage[i] = 1 }
    subscript(_ i: Int) -> Bool { storage[i] != 0 }
}
