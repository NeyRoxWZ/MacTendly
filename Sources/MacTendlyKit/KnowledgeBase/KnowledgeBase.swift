import Foundation

/// Texte d’origine d’une règle, avec les traductions supplémentaires dans la table Rules.
public struct LocalizedText: Codable, Sendable, Hashable {
    public let fr: String
    public let en: String

    public init(fr: String, en: String) {
        self.fr = fr
        self.en = en
    }

    public var current: String {
        let identifier = Bundle.main.localizations.isEmpty
            ? Locale.current.identifier
            : Bundle.main.preferredLocalizations.first ?? Locale.current.identifier
        if Locale.Language(identifier: identifier).languageCode?.identifier == "fr" { return fr }
        return Self.ruleLocalizations?.localizedString(forKey: en, value: en, table: "Rules") ?? en
    }

    private static let ruleLocalizations: Bundle? = {
        guard let language = Bundle.main.preferredLocalizations.first,
              let path = Bundle.module.path(forResource: language, ofType: "lproj") else { return nil }
        return Bundle(path: path)
    }()
}

/// Catégories de premier niveau du module Nettoyage.
/// (+ outils de développement, propre à MacTendly).
public enum CleanupCategory: String, Codable, Sendable, CaseIterable {
    case systemJunk, aiJunk, devJunk, mailAttachments, trashBins
}

/// Une règle déterministe, versionnée et sourcée : elle dit où chercher, quoi proposer
/// et pourquoi. C'est elle qui alimente le « pourquoi » affiché à l'utilisateur.
public struct Rule: Codable, Sendable, Identifiable, Hashable {
    public let id: String
    public let version: Int
    public let category: CleanupCategory
    /// Groupe d'affichage dans la catégorie (2e colonne du gestionnaire).
    public let group: String
    public let title: LocalizedText
    public let explanation: LocalizedText
    public let consequence: LocalizedText
    public let risk: RiskLevel
    public let regenerable: Bool
    public let mode: RemovalMode
    public let preselect: Bool
    /// Motifs de chemins (`~/` = dossier personnel). `*` et `?` acceptés dans un composant.
    public let paths: [String]
    /// Vide le dossier trouvé sans supprimer le dossier lui-même.
    public let keepContainer: Bool
    /// Motifs (glob) de noms ignorés.
    public let exclude: [String]
    public let source: String
    public let verified: String

    /// Emplacements du système : retirés par le processus administrateur.
    public var requiresAdmin: Bool { paths.allSatisfy { $0.hasPrefix("/") && !$0.hasPrefix("/Volumes/") } }

    /// Problèmes de cohérence ; vide si la règle est saine.
    public func problems() -> [String] {
        var p: [String] = []
        for path in paths where !(path.hasPrefix("~/") || path.hasPrefix("/")) || path.contains("..") || path.hasSuffix("/") {
            p.append("\(id): chemin invalide \(path)")
        }
        if paths.contains(where: { $0.split(separator: "/").first.map { $0.contains("*") } ?? true }) {
            p.append("\(id): motif dès la racine interdit")
        }
        if preselect && !(risk == .safe && regenerable) { p.append("\(id): présélection interdite hors éléments sûrs et régénérables") }
        // Exception unique : vider une corbeille est, par nature, une suppression définitive.
        if mode == .delete && !regenerable && category != .trashBins {
            p.append("\(id): suppression directe réservée aux éléments régénérables")
        }
        if paths.isEmpty { p.append("\(id): aucun chemin") }
        return p
    }
}

public struct KnowledgeBase: Sendable {
    public let rules: [Rule]

    private struct File: Codable {
        let schemaVersion: Int
        let rules: [Rule]
    }

    public static let supportedSchema = 2

    public static func decode(_ data: Data) throws -> [Rule] {
        let file = try JSONDecoder().decode(File.self, from: data)
        guard file.schemaVersion == supportedSchema else {
            throw CocoaError(.coderInvalidValue, userInfo: [NSDebugDescriptionErrorKey: "schéma \(file.schemaVersion) non pris en charge"])
        }
        return file.rules
    }

    public init(rules: [Rule]) { self.rules = rules }

    /// Règles livrées avec l'app : écrites à la main + importées de Mole.
    public static func bundled() throws -> KnowledgeBase {
        var rules: [Rule] = []
        for name in ["rules", "rules-mole"] {
            guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: name])
            }
            rules += try decode(Data(contentsOf: url))
        }
        return KnowledgeBase(rules: rules)
    }

    public func rule(_ id: String) -> Rule? { rules.first { $0.id == id } }
}
