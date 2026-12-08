import Foundation

/// Contexte d'une suppression.
public enum RemovalPolicy: Sendable {
    /// Proposée par une règle (nettoyage, analyse intelligente).
    case automatic
    /// Choisie par l'utilisateur sur un fichier précis (gros fichiers, carte du stockage).
    /// Lève la protection des dossiers personnels, jamais celle du système.
    case userExplicit
}

/// Chemins jamais supprimés, quelle que soit la règle. Filet de sécurité indépendant
/// des moteurs : une règle erronée ne peut pas le franchir.
/// Ne jamais assouplir sans décision écrite.
public struct DenyList: Sendable {
    public let home: String

    public init(home: String = FileInspector.realPath(NSHomeDirectory()) ?? NSHomeDirectory()) {
        self.home = home
    }

    /// Arborescences entièrement protégées, toujours.
    var systemSubtrees: [String] {
        ["/System", "/usr", "/bin", "/sbin", "/private/etc", "/private/var/db", "/private/var/vm",
         "/Library/Apple", "/Library/Keychains", "/Library/Security",
         home + "/.ssh", home + "/.gnupg", home + "/Library/Keychains",
         home + "/Library/Mobile Documents", // iCloud Drive : passe par le module cloud
         home + "/Library/Group Containers/group.com.apple.notes"]
    }

    /// Données personnelles : protégées pour les suppressions automatiques.
    var personalSubtrees: [String] {
        ["/Documents", "/Desktop", "/Pictures", "/Movies", "/Music",
         "/Library/Mail", "/Library/Messages", "/Library/Photos", "/Library/Mobile Documents"].map { home + $0 }
    }

    /// Dossiers qu'on ne supprime jamais eux-mêmes (leur contenu peut l'être).
    var neverRemoveItself: Set<String> {
        ["/", "/Users", "/Applications", "/Library", "/System", "/Volumes", "/private", "/private/var",
         "/private/tmp", "/private/var/folders", "/opt", "/opt/homebrew",
         home, home + "/Library", home + "/Library/Caches", home + "/Library/Logs",
         home + "/Library/Application Support", home + "/Library/Containers", home + "/Library/Preferences",
         home + "/Downloads", home + "/Applications", home + "/.Trash"]
    }

    /// Composants de chemin protégés en suppression automatique, où qu'ils soient.
    let protectedComponents: Set<String> = [".git", ".svn", ".hg", "Backups.backupdb"]
    let protectedSuffixes = [".photoslibrary", ".musiclibrary", ".tvlibrary", ".keychain", ".keychain-db"]

    /// Raison du refus, ou `nil` si le chemin canonique peut être retiré.
    public func refusal(forCanonicalPath path: String, policy: RemovalPolicy) -> String? {
        if neverRemoveItself.contains(path) { return "dossier racine protégé : \(path)" }
        if let p = systemSubtrees.first(where: { path == $0 || path.hasPrefix($0 + "/") }) {
            return "zone système protégée : \(p)"
        }
        if path.hasPrefix("/Volumes/"), path.split(separator: "/").count <= 2 { return "racine de volume" }
        guard policy == .automatic else { return nil }
        if let p = personalSubtrees.first(where: { path == $0 || path.hasPrefix($0 + "/") }) {
            return "données personnelles : \(p)"
        }
        let parts = path.split(separator: "/").map(String.init)
        if let c = parts.first(where: { protectedComponents.contains($0) }) { return "élément protégé : \(c)" }
        if let s = protectedSuffixes.first(where: { suffix in parts.contains { $0.hasSuffix(suffix) } }) {
            return "bibliothèque protégée : \(s)"
        }
        return nil
    }
}
