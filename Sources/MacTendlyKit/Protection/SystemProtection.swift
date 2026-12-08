import Foundation

/// Protections intégrées à macOS : lues, jamais modifiées.
public enum SystemProtection: String, CaseIterable, Identifiable, Sendable {
    case gatekeeper, sip, fileVault, firewall, securityUpdates
    public var id: String { rawValue }

    /// nil : état non vérifiable.
    public func isOn() -> Bool? {
        func check(_ tool: String, _ args: [String], on: String, off: String) -> Bool? {
            let out = Tool.run(tool, args).output.lowercased()
            return out.contains(off) ? false : out.contains(on) ? true : nil
        }
        return switch self {
        case .gatekeeper: check("/usr/sbin/spctl", ["--status"], on: "assessments enabled", off: "assessments disabled")
        case .sip: check("/usr/bin/csrutil", ["status"], on: "status: enabled", off: "status: disabled")
        case .fileVault: check("/usr/bin/fdesetup", ["status"], on: "filevault is on", off: "filevault is off")
        case .firewall: check("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getglobalstate"], on: "enabled", off: "disabled")
        case .securityUpdates: (NSDictionary(contentsOfFile: "/Library/Preferences/com.apple.SoftwareUpdate.plist")?["CriticalUpdateInstall"] as? NSNumber)?.boolValue
        }
    }
}

/// Qui a signé un programme lancé au démarrage. Non signé ne veut pas dire malveillant.
public enum ProgramSignature: Hashable, Sendable {
    case signed(team: String), unidentified, missing

    public static func of(_ program: String) -> ProgramSignature {
        guard FileManager.default.fileExists(atPath: program) else { return .missing }
        guard let team = UpdateInstaller.signingInfo(URL(fileURLWithPath: program))?.team else { return .unidentified }
        return .signed(team: team)
    }
}

/// Générateur local. Le générateur aléatoire du système est cryptographique et `randomElement` est sans biais.
public enum PasswordGenerator {
    static let words: [String] = Bundle.module.url(forResource: "eff_words", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.split(separator: "\n").map(String.init) ?? []

    public static func alphabet(digits: Bool, symbols: Bool, avoidAmbiguous: Bool) -> [Character] {
        groups(digits, symbols, avoidAmbiguous).flatMap { $0 }
    }

    private static func groups(_ digits: Bool, _ symbols: Bool, _ avoidAmbiguous: Bool) -> [[Character]] {
        ["abcdefghijklmnopqrstuvwxyz", "ABCDEFGHIJKLMNOPQRSTUVWXYZ", digits ? "0123456789" : "", symbols ? "!@#$%&*()-_=+[]{}:;,.?" : ""]
            .map { $0.filter { !avoidAmbiguous || !"l1IO0o".contains($0) } }.filter { !$0.isEmpty }.map(Array.init)
    }

    public static func password(length: Int, digits: Bool, symbols: Bool, avoidAmbiguous: Bool) -> String {
        let groups = groups(digits, symbols, avoidAmbiguous), all = groups.flatMap { $0 }
        let length = max(length, 8)
        while true { // tirage refait tant qu'un type demandé manque : pas de caractère placé d'office
            let p = (0..<length).map { _ in all.randomElement()! }
            if groups.allSatisfy({ g in p.contains(where: g.contains) }) { return String(p) }
        }
    }

    public static func passphrase(words count: Int) -> String {
        (0..<max(count, 4)).map { _ in words.randomElement() ?? "" }.joined(separator: "-")
    }

    public static func entropy(length: Int, choices: Int) -> Int { Int(Double(length) * log2(Double(max(choices, 1)))) }
    public static var wordCount: Int { words.count }
}
