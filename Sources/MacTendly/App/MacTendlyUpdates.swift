import AppKit
import MacTendlyKit
import SwiftUI

@MainActor
final class MacTendlyUpdates: ObservableObject {
    enum Result {
        case current
        case available(MacTendlyReleaseChecker.Release)
        case unavailable
    }

    static let shared = MacTendlyUpdates()
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    private static let interval: TimeInterval = 24 * 60 * 60
    private static let lastCheckKey = "mactendlyUpdates.lastSuccessfulCheck"

    @Published private(set) var result: Result?
    @Published private(set) var isChecking = false
    @Published private(set) var isInstalling = false
    @Published private(set) var automaticOffer: MacTendlyReleaseChecker.Release?

    private let defaults = UserDefaults.standard

    func runAutomaticChecks() async {
        guard Self.version != nil else { return }
        while !Task.isCancelled {
            let lastCheck = defaults.object(forKey: Self.lastCheckKey) as? Date
            if let elapsed = lastCheck.map({ Date().timeIntervalSince($0) }),
               (0..<Self.interval).contains(elapsed) {
                try? await Task.sleep(for: .seconds(Self.interval - elapsed))
            } else {
                await check(automatically: true)
                // Réessaie après une heure si GitHub est indisponible.
                try? await Task.sleep(for: .seconds(60 * 60))
            }
        }
    }

    func check(automatically: Bool = false) async {
        guard !isChecking, !isInstalling, let version = Self.version else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            let release = try await MacTendlyReleaseChecker().check(installedVersion: version)
            defaults.set(Date(), forKey: Self.lastCheckKey)
            result = release.map(Result.available) ?? .current
            if automaticOffer != release { automaticOffer = nil }
            if automatically { automaticOffer = release }
        } catch {
            if !automatically { result = .unavailable }
        }
    }

    func dismissAutomaticOffer() { automaticOffer = nil }

    func install(_ release: MacTendlyReleaseChecker.Release) async {
        guard !isInstalling, !isChecking, let version = Self.version else { return }
        guard !appIsBusy else {
            showInstallationProblem(String(localized: "Attendez la fin de l’opération en cours, puis réessayez."))
            return
        }
        isInstalling = true
        automaticOffer = nil
        defer { isInstalling = false }
        do {
            let update = try await MacTendlyUpdateInstaller().prepare(release, replacing: Bundle.main.bundleURL, installedVersion: version)
            guard !appIsBusy else {
                update.discard()
                showInstallationProblem(String(localized: "Attendez la fin de l’opération en cours, puis réessayez."))
                return
            }
            try await update.installAndRelaunch { url in
                try await self.relaunch(url)
            }
            NSApp.terminate(nil)
        } catch MacTendlyUpdateInstaller.Failure.rollbackFailed(let backup) {
            showInstallationProblem(String(localized: "MacTendly n’a pas pu être rouvert. L’ancienne version est conservée ici : \(backup.path)"))
        } catch MacTendlyUpdateInstaller.Failure.relaunchFailed {
            showInstallationProblem(String(localized: "La mise à jour n’a pas pu être ouverte par macOS. Votre version actuelle est conservée."), release: release)
        } catch {
            showInstallationProblem(String(localized: "La mise à jour n’a pas pu être installée. Votre version actuelle est conservée."), release: release)
        }
    }

    private func relaunch(_ url: URL) async throws {
        do {
            try await openInstalledUpdate(url)
        } catch {
            let identity = try FileInspector.identity(atPath: url.path)
            let alert = NSAlert()
            alert.messageText = String(localized: "Mise à jour de MacTendly")
            alert.informativeText = String(localized: "Si macOS vous demande de confirmer l’ouverture de MacTendly, allez dans Réglages Système → Confidentialité et sécurité, puis choisissez « Ouvrir quand même ». Revenez ici et cliquez sur « Relancer maintenant ».")
            alert.addButton(withTitle: String(localized: "Relancer maintenant"))
            alert.addButton(withTitle: String(localized: "Annuler"))
            let response: NSApplication.ModalResponse
            if let window = NSApp.keyWindow ?? NSApp.mainWindow {
                response = await alert.beginSheetModal(for: window)
            } else {
                response = alert.runModal()
            }
            // « Ouvrir quand même » peut déjà avoir lancé la nouvelle copie.
            guard identity.matches(try FileInspector.identity(atPath: url.path)) else { throw error }
            if updateIsRunning(at: url) { return }
            guard response == .alertFirstButtonReturn else { throw error }
            try await openInstalledUpdate(url)
        }
    }

    private func openInstalledUpdate(_ url: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.promptsUserIfNeeded = true
        let running = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        guard running.processIdentifier != ProcessInfo.processInfo.processIdentifier, !running.isTerminated else {
            throw MacTendlyUpdateInstaller.Failure.relaunchFailed
        }
    }

    private func updateIsRunning(at url: URL) -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).contains {
            !$0.isTerminated && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
                && $0.bundleURL?.path == url.path
        }
    }

    private var appIsBusy: Bool {
        let state = AppState.shared
        let modules = state.modules
        return state.smart.phase == .scanning || state.smart.phase == .executing
            || modules.cleanup.phase == .scanning || modules.cleanup.phase == .executing
            || modules.performance.phase == .scanning || modules.performance.isWorking
            || modules.protection.phase == .scanning || modules.protection.isInstalling
            || modules.applications.phase == .scanning || modules.applications.movingExtensions
            || modules.applications.installStates.values.contains(.installing)
            || modules.myFiles.phase == .scanning || modules.storage.phase == .scanning
            || modules.cloud.phase == .scanning
    }

    private func showInstallationProblem(_ message: String, release: MacTendlyReleaseChecker.Release? = nil) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Mise à jour de MacTendly")
        alert.informativeText = message
        alert.addButton(withTitle: String(localized: "OK"))
        if release != nil { alert.addButton(withTitle: String(localized: "Voir la version sur GitHub")) }
        if let window = NSApp.keyWindow {
            alert.beginSheetModal(for: window) { response in
                if response == .alertSecondButtonReturn, let release { NSWorkspace.shared.open(release.page) }
            }
        } else {
            if alert.runModal() == .alertSecondButtonReturn, let release { NSWorkspace.shared.open(release.page) }
        }
    }
}
