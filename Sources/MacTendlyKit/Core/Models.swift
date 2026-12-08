import Foundation

/// Niveau de risque d'un élément proposé. Seul `.safe` peut être présélectionné.
public enum RiskLevel: String, Codable, Sendable, CaseIterable {
    /// Régénérable, sans perte de données.
    case safe
    /// Sans danger pour le système, mais l'utilisateur peut y tenir.
    case caution
    /// À examiner : jamais présélectionné.
    case manual
}

/// Manière de retirer un élément.
public enum RemovalMode: String, Codable, Sendable {
    /// Suppression directe : réservée aux éléments régénérables (caches, journaux).
    case delete
    /// Corbeille macOS : restaurable jusqu'au vidage.
    case trash
}

/// Identité physique d'un fichier au moment de l'analyse. Sert à refuser une
/// suppression si le fichier a été remplacé entre l'analyse et l'exécution.
public struct FileIdentity: Hashable, Codable, Sendable {
    public let device: Int32
    public let inode: UInt64
    public let kind: Kind
    /// Date de modification exacte (s + ns). Vérifiée pour les fichiers seulement :
    /// celle d'un dossier change dès qu'un fichier y est ajouté (caches actifs).
    public let modifiedSeconds: Int64
    public let modifiedNanoseconds: Int64
    public let linkCount: UInt16

    public enum Kind: String, Codable, Sendable { case file, directory, symlink, other }

    public init(device: Int32, inode: UInt64, kind: Kind, modifiedSeconds: Int64, modifiedNanoseconds: Int64, linkCount: UInt16) {
        self.device = device
        self.inode = inode
        self.kind = kind
        self.modifiedSeconds = modifiedSeconds
        self.modifiedNanoseconds = modifiedNanoseconds
        self.linkCount = linkCount
    }

    /// Même objet sur le disque que `other` (règle de revérification avant suppression).
    public func matches(_ other: FileIdentity) -> Bool {
        guard device == other.device, inode == other.inode, kind == other.kind else { return false }
        if kind == .directory { return true }
        return modifiedSeconds == other.modifiedSeconds && modifiedNanoseconds == other.modifiedNanoseconds
    }
}

/// Un élément détecté par un moteur. Les moteurs ne suppriment rien : ils produisent
/// des `Finding`, que seul `FileSafety` peut exécuter.
public struct Finding: Identifiable, Hashable, Sendable {
    public var id: String { url.path }
    /// Chemin canonique (sans lien symbolique dans les dossiers parents).
    public let url: URL
    public let ruleID: String
    public let identity: FileIdentity
    /// Espace physique occupé (liens physiques comptés une fois).
    public let allocatedBytes: Int64
    public let risk: RiskLevel
    public let regenerable: Bool
    public let mode: RemovalMode
    public let preselected: Bool
    /// Racine canonique sous laquelle l'élément doit se trouver au moment de l'exécution.
    public let allowedRoot: URL
    /// Pour un dossier : supprimer son contenu mais garder le dossier (les apps l'attendent).
    public let keepContainer: Bool

    public init(url: URL, ruleID: String, identity: FileIdentity, allocatedBytes: Int64, risk: RiskLevel,
                regenerable: Bool, mode: RemovalMode, preselected: Bool, allowedRoot: URL, keepContainer: Bool = false) {
        self.url = url
        self.ruleID = ruleID
        self.identity = identity
        self.allocatedBytes = allocatedBytes
        self.risk = risk
        self.regenerable = regenerable
        self.mode = mode
        // Garde-fou : seul un élément sûr et régénérable peut être présélectionné.
        self.preselected = preselected && risk == .safe && regenerable
        self.allowedRoot = allowedRoot
        self.keepContainer = keepContainer && identity.kind == .directory
    }
}

/// Résultat vérifiable d'une exécution.
public struct OperationReport: Codable, Sendable {
    public struct Failure: Codable, Sendable {
        public let url: URL
        public let reason: FileSafetyError
    }

    public internal(set) var deleted: [URL] = []
    public internal(set) var trashed: [URL] = []
    public internal(set) var failures: [Failure] = []
    /// Espace réellement libéré par les suppressions directes.
    public internal(set) var freedBytes: Int64 = 0
    /// Espace déplacé dans la Corbeille : libéré seulement quand elle est vidée.
    public internal(set) var trashedBytes: Int64 = 0

    public init() {}

    /// Ajoute le résultat de la partie exécutée en administrateur.
    public mutating func merge(_ other: OperationReport) {
        deleted += other.deleted
        trashed += other.trashed
        failures += other.failures
        freedBytes += other.freedBytes
        trashedBytes += other.trashedBytes
    }
}

/// Raisons de refus ou d'échec, toutes explicites.
public enum FileSafetyError: Error, Equatable, Codable, Sendable {
    case notCanonical
    case protectedPath(String)
    case excludedByUser
    case outsideAllowedRoot
    case parentIsSymlink
    case changedSinceScan
    case crossesVolume
    case notFound
    case system(operation: String, errno: Int32)
    case trashFailed(String)
}

extension Array where Element == Finding {
    /// Retire les doublons physiques (même device + inode) et les éléments contenus
    /// dans un autre élément de la liste, pour ne jamais compter deux fois le même espace.
    public func normalized() -> [Finding] {
        var seen = Set<[UInt64]>()
        var kept: [Finding] = []
        for f in sorted(by: { $0.url.path < $1.url.path }) {
            let key = [UInt64(bitPattern: Int64(f.identity.device)), f.identity.inode]
            guard seen.insert(key).inserted else { continue }
            if let last = kept.last, f.url.path.hasPrefix(last.url.path + "/") { continue }
            kept.append(f)
        }
        return kept
    }
}
