import Foundation

/// Emplacements protégés par macOS (TCC). Les lire sans l'accès complet au disque déclenche
/// une fenêtre d'autorisation par dossier, voire par app : on les évite tant que l'accès manque.
public enum ProtectedLocations {
    public static func paths(home: String = FileInspector.realPath(NSHomeDirectory()) ?? NSHomeDirectory()) -> Set<String> {
        Set(["/Desktop", "/Documents", "/Downloads", "/Pictures", "/Movies", "/Music", "/Public",
             "/Library/Containers", "/Library/Group Containers", "/Library/Mail", "/Library/Messages",
             "/Library/Safari", "/Library/Cookies", "/Library/Mobile Documents", "/Library/CloudStorage",
             "/Library/Application Support/AddressBook", "/Library/Application Support/CallHistoryDB",
             "/Library/Application Support/com.apple.TCC", "/Library/Calendars", "/Library/Reminders",
             "/Library/Suggestions", "/Library/Metadata/CoreSpotlight", "/Library/HomeKit", "/Library/IdentityServices",
             "/Library/Biome", "/Library/DuetExpertCenter", "/Library/Accounts", "/Library/Sharing", "/Library/Daemon Containers"]
            .map { home + $0 })
            .union(["/Library/Application Support/com.apple.TCC", "/private/var/db", "/Volumes"])
    }

    /// Vrai si le chemin est dans (ou est) un emplacement protégé.
    public static func contains(_ path: String, in protected: Set<String>) -> Bool {
        protected.contains { path == $0 || path.hasPrefix($0 + "/") }
    }
}
