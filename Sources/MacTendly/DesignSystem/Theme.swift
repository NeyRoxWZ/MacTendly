import SwiftUI

/// Tokens du design system. Toute valeur graphique de l'app vient d'ici :
/// changer la direction artistique = modifier ce fichier.
/// Principe : chaque module a sa couleur profonde et son objet de verre ; tout le reste est blanc translucide.
enum Theme {
    /// Couleur de MacTendly, hors de la fenêtre principale (menu, Réglages).
    static let brand = Color(hex: 0x2BCB97)
    /// Accent du module affiché (actions, donnée clé, sélection).
    /// Même couleur, assez foncée pour un texte blanc ou un fond blanc (gestionnaires, boutons).
    @MainActor static var action: Color { (AppState.shared.section ?? .smartScan).palette.top }
    /// Lien : accent clair sur la couleur du module, foncé sur un panneau clair.
    static var link: some ShapeStyle { AdaptiveLink() }
    @MainActor static var accent: Color { (AppState.shared.section ?? .smartScan).palette.accent }

    /// Couleurs sémantiques (état uniquement, jamais décoratives).
    static var ok: Color { .green }
    static var caution: Color { .orange }
    static var danger: Color { .red }

    /// Surfaces translucides posées sur la couleur du module.
    static var cardFill: Color { Color.primary.opacity(0.08) }
    static var cardHover: Color { Color.primary.opacity(0.13) }
    static var hairline: Color { Color.primary.opacity(0.13) }

    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 20
        static let xl: CGFloat = 28
    }

    enum Radius {
        static let row: CGFloat = 8
        static let card: CGFloat = 16
    }

    enum Layout {
        /// Largeur maximale du contenu : une ligne se lit sans balayer tout l'écran.
        static let contentWidth: CGFloat = 900
        /// Place laissée sous le contenu pour la barre d'action flottante.
        static let bottomInset: CGFloat = 100
        static let minWindow = CGSize(width: 940, height: 640)
        static let sidebar: CGFloat = 212
        static let compactSidebar: CGFloat = 64
        static let sidebarTitlebarClearance: CGFloat = 32
        static let defaultWindow = CGSize(width: 1120, height: 740)
        static let smartTileEmblem: CGFloat = 190
        static let activeScanEmblem: CGFloat = 245
    }

    /// Quatre niveaux seulement.
    enum Typo {
        static var title: Font { .system(size: 26, weight: .semibold) }
        static var section: Font { .system(size: 15, weight: .semibold) }
        static var body: Font { .system(size: 13) }
        static var caption: Font { .system(size: 11) }
        /// Chiffre clé unique d'un écran.
        static var figure: Font { .system(size: 40, weight: .semibold).monospacedDigit() }
    }
}

private struct AdaptiveLink: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        let dark = environment.colorScheme == .dark
        return MainActor.assumeIsolated { dark ? Theme.accent : Theme.action }
    }
}
