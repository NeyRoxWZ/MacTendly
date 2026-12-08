import Darwin
import Foundation

/// Agent ou service tiers lancé par macOS (fichier .plist). Les éléments modernes
/// (Réglages > Ouverture) ne peuvent être coupés que par l'utilisateur dans les Réglages.
public struct StartupItem: Identifiable, Hashable, Sendable {
    public enum Scope: String, Sendable { case user, allUsers, daemon }
    public var id: String { plist }
    public let label: String
    public let plist: String
    public let program: String
    public let scope: Scope
    public let runsAtLogin: Bool
    public internal(set) var isEnabled = true

    /// Le programme à lancer n'existe plus : élément résiduel.
    public var isOrphan: Bool { program.hasPrefix("/") && !FileManager.default.fileExists(atPath: program) }

    /// App d'origine, si le programme est dans une app.
    public var appPath: String? { program.range(of: ".app/").map { String(program[..<$0.lowerBound]) + ".app" } }
}

public enum StartupItems {
    public static func scan() -> [StartupItem] {
        let gui = disabled(Tool.run("/bin/launchctl", ["print-disabled", "gui/\(getuid())"]).output)
        let system = disabled(Tool.run("/bin/launchctl", ["print-disabled", "system"]).output)
        var items = read(dir: NSHomeDirectory() + "/Library/LaunchAgents", scope: .user)
            + read(dir: "/Library/LaunchAgents", scope: .allUsers) + read(dir: "/Library/LaunchDaemons", scope: .daemon)
        for i in items.indices where (items[i].scope == .daemon ? system : gui).contains(items[i].label) { items[i].isEnabled = false }
        return items.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    /// Les services d'Apple ne sont jamais listés, donc jamais désactivables.
    static func read(dir: String, scope: StartupItem.Scope) -> [StartupItem] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".plist") }.compactMap { name in
            guard let d = NSDictionary(contentsOfFile: dir + "/" + name), let label = d["Label"] as? String,
                  !label.lowercased().hasPrefix("com.apple."),
                  let program = d["Program"] as? String ?? (d["ProgramArguments"] as? [String])?.first else { return nil }
            return StartupItem(label: label, plist: dir + "/" + name, program: program, scope: scope,
                               runsAtLogin: d["RunAtLoad"] as? Bool ?? false)
        }
    }

    /// Identifiants désactivés d'après `launchctl print-disabled`.
    static func disabled(_ output: String) -> Set<String> {
        Set(output.split(separator: "\n").filter { $0.hasSuffix("=> disabled") || $0.hasSuffix("=> true") }
            .compactMap { $0.split(separator: "\"").dropFirst().first.map(String.init) })
    }

    /// Réversible : on change l'état dans launchd, le fichier reste en place.
    static func set(_ item: StartupItem, enabled: Bool, domain: String, run: (String, [String]) -> Int32) -> Bool {
        guard run("/bin/launchctl", [enabled ? "enable" : "disable", domain + "/" + item.label]) == 0 else { return false }
        // Effet immédiat ; un échec ici (déjà chargé ou déjà arrêté) n'empêche pas l'état d'être gardé.
        _ = enabled ? run("/bin/launchctl", ["bootstrap", domain, item.plist]) : run("/bin/launchctl", ["bootout", domain + "/" + item.label])
        return true
    }

    /// Agents de la session (sans mot de passe). Les services système passent par `AdminRequest.daemons`.
    public static func set(_ item: StartupItem, enabled: Bool) -> Bool {
        item.scope != .daemon && set(item, enabled: enabled, domain: "gui/\(getuid())") { Tool.run($0, $1).status }
    }
}
