import AppKit
import SwiftUI

/// Un modèle par module. Conservés pendant toute la session : changer d'écran ne perd pas une analyse.
@MainActor
final class Modules {
    let cleanup = CleanupModel()
    let protection = ProtectionModel()
    let performance = PerformanceModel()
    let applications = ApplicationsModel()
    let myFiles = MyFilesModel()
    let storage = StorageMapModel()
    let cloud = CloudModel()
}

/// État commun à la fenêtre, au menu de la barre des menus et aux notifications.
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()
    static let isSetupPreview = Bundle.main.object(forInfoDictionaryKey: "MacTendlySetupPreview") as? Bool == true
    @Published var showSetupPreview = AppState.isSetupPreview
    // MT_SECTION=cleanup (etc.) ouvre directement un écran : pratique pour les captures.
    @Published var section: AppSection? = AppSection(rawValue: ProcessInfo.processInfo.environment["MT_SECTION"] ?? "") ?? .smartScan
    /// Barre latérale réduite aux icônes.
    @Published var compact = false
    let modules = Modules()
    let smart = SmartScanModel()
    let exclusions = ExclusionStore()

    /// Montre la fenêtre principale, en la recréant si elle a été fermée.
    func show(_ section: AppSection? = nil) {
        if let section { self.section = section }
        NSApp.setActivationPolicy(.regular)
        if let window = Self.mainWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
        } else {
            // « Rouvrir » l'app : SwiftUI recrée alors la fenêtre.
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    static var mainWindow: NSWindow? { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true && ($0.isVisible || $0.isMiniaturized) } }
}

/// Préférences (UserDefaults). Clés stables. Tout ce qui tourne en arrière-plan est désactivé par défaut.
enum Pref {
    static let onboarded = "onboarded.v1"
    static let menu = "menu.enabled"
    static let favorites = "tools.favorites"
    static let smartExcluded = "smart.excluded"
    static let lastSmartScan = "smart.lastScan"
    static let reminderDays = "alert.reminderDays"
    static let trashLimit = "alert.trashGB"
    static let diskLimit = "alert.diskGB"
    static let realtime = "protection.realtime"
    static let weeklyScan = "protection.weekly"
    static let lastBackgroundScan = "protection.lastBackgroundScan"
    static let completionSounds = "sounds.completion"
    static func alert(_ kind: String) -> String { "alert." + kind }
    static func lastAlert(_ kind: String) -> String { "alert.last." + kind }

    static func register() {
        UserDefaults.standard.register(defaults: [reminderDays: 14, trashLimit: 5, diskLimit: 20])
    }
}
