import SwiftUI

/// Modules dans leur ordre d’affichage dans la barre latérale.
/// Les identifiants (`rawValue`) sont stables : préférences et favoris en dépendent.
enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case smartScan, cleanup, protection, performance, applications,
         myFiles, storageMap, cloud, tools, activity

    var id: String { rawValue }

    var title: LocalizedStringKey { "\(name)" }

    var name: String {
        switch self {
        case .smartScan: String(localized: "Analyse intelligente")
        case .cleanup: String(localized: "Nettoyage")
        case .protection: String(localized: "Protection")
        case .performance: String(localized: "Performances")
        case .applications: String(localized: "Applications")
        case .myFiles: String(localized: "Mes fichiers")
        case .storageMap: String(localized: "Carte du stockage")
        case .cloud: String(localized: "Nettoyage cloud")
        case .tools: String(localized: "Mes outils")
        case .activity: String(localized: "Mon activité")
        }
    }

    var symbol: String {
        switch self {
        case .smartScan: "sparkle"
        case .cleanup: "bubbles.and.sparkles"
        case .protection: "checkmark.shield"
        case .performance: "gauge.with.dots.needle.33percent"
        case .applications: "square.grid.2x2"
        case .myFiles: "doc.on.doc"
        case .storageMap: "circle.circle"
        case .cloud: "icloud"
        case .tools: "wrench.and.screwdriver"
        case .activity: "clock"
        }
    }

}
