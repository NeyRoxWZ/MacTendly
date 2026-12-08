import AppKit
import MacTendlyKit
import SwiftUI

/// Module Applications : désinstallateur, mises à jour, résidus et extensions.
@MainActor
final class ApplicationsModel: ObservableObject {
    enum Phase: Equatable { case start, scanning, results }
    enum Section: String, CaseIterable, Identifiable {
        case uninstaller, updates, leftovers, extensions
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .uninstaller: "Désinstallateur"
            case .updates: "Mises à jour"
            case .leftovers: "Résidus d'applications"
            case .extensions: "Extensions et modules"
            }
        }
    }
    enum Filter: String, CaseIterable, Identifiable {
        case all, unused, appStore, other, appleSilicon, intel, universal
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .all: "Toutes les applications"
            case .unused: "Inutilisées (6 mois)"
            case .appStore: "App Store"
            case .other: "Autres sources"
            case .appleSilicon: "Apple Silicon"
            case .intel: "Intel"
            case .universal: "Universelles"
            }
        }
    }

    @Published var phase: Phase = .start
    @Published private(set) var apps: [InstalledApp] = []
    @Published private(set) var updates: [AppUpdate] = []
    @Published private(set) var leftovers: [AppFile] = []
    @Published private(set) var extensions: [InstalledExtension] = []
    @Published var selectedExtensions: Set<String> = []
    @Published private(set) var movingExtensions = false
    @Published private(set) var extensionReport: OperationReport?
    @Published var showManager = false
    @Published var section: Section = .uninstaller
    @Published var filter: Filter = .all
    @Published var selectedApps: Set<String> = []
    /// Fichiers cochés pour la désinstallation, par chemin.
    @Published var selectedFiles: Set<String> = []
    /// Simple cache, non publié : il est rempli pendant l'affichage.
    private var appFiles: [String: [AppFile]] = [:]
    @Published var focusedApp: String?
    @Published var lastReport: OperationReport?
    /// Ce qui n'a pas pu être fait, affiché dans le gestionnaire.
    @Published var problem: String?
    @Published var updatesChecked = false
    @Published private(set) var scanStep = ""
    private(set) var task: Task<Void, Never>?

    // MARK: Analyse

    func startScan(focus: Section? = nil, playSound: Bool = true) {
        guard !movingExtensions else { return }
        phase = .scanning
        showManager = false
        updatesChecked = false
        updates = []
        selectedExtensions = []
        extensionReport = nil
        scanStep = String(localized: "Inventaire des applications installées")
        let model = self
        task = Task.detached(priority: .userInitiated) {
            let apps = AppInventory().scan()
            // Inventaire incomplet : ne rien conclure, une app installée passerait pour un résidu.
            if Task.isCancelled { return await MainActor.run { model.phase = .start } }
            await MainActor.run { model.scanStep = String(localized: "Recherche des résidus d’applications") }
            let ids = Set(apps.map(\.bundleID))
            let vendors = Set(apps.map { AppRemnants.vendor($0.bundleID) })
            let left = AppRemnants().leftovers(
                isInstalled: { ids.contains($0) || NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil },
                installedVendors: vendors)
            await MainActor.run { model.scanStep = String(localized: "Inventaire des extensions et modules") }
            let extensions = ExtensionInventory().scan(applications: apps)
            if Task.isCancelled { return await MainActor.run { model.phase = .start } }
            await MainActor.run {
                model.apps = apps
                model.leftovers = left
                model.extensions = extensions
                model.scanStep = String(localized: "Vérification des mises à jour disponibles")
                model.phase = .results
                if let focus {
                    model.section = focus
                    model.showManager = true
                }
            }
            let updates = await UpdateChecker().check(apps)
            await MainActor.run {
                model.updates = updates
                model.updatesChecked = true
                CompletionSound.play(.scan, completed: !Task.isCancelled, requested: playSound)
            }
        }
    }

    func stop() { task?.cancel() }

    func restart() {
        task?.cancel()
        showManager = false
        selectedApps = []
        selectedFiles = []
        selectedExtensions = []
        phase = .start
    }

    func trashExtensions(exclusions: [String]) async {
        guard !movingExtensions else { return }
        let selection = extensions.filter { $0.canTrash && selectedExtensions.contains($0.id) }
        guard !selection.isEmpty else { return }
        movingExtensions = true
        defer { movingExtensions = false }
        let report = await Task.detached(priority: .userInitiated) {
            ExtensionInventory().trash(selection, safety: FileSafety(exclusions: exclusions))
        }.value
        let trashed = Set(report.trashed.map(\.path))
        extensions.removeAll { trashed.contains($0.id) }
        selectedExtensions.removeAll()
        extensionReport = report
        if !trashed.isEmpty {
            try? ActivityLog().append(ActivityEntry(module: AppSection.applications.rawValue, report: report))
            CompletionSound.play(.cleanup)
        }
    }

    var filteredApps: [InstalledApp] {
        apps.filter { a in
            switch filter {
            case .all: true
            case .unused: a.isUnused
            case .appStore: a.source == .appStore
            case .other: a.source != .appStore
            case .appleSilicon: a.archLabel == "Apple Silicon"
            case .intel: a.archLabel == "Intel"
            case .universal: a.archLabel == "Universelle"
            }
        }
    }

    // MARK: Désinstallation

    /// Fichiers d'une app : le paquet .app + ses fichiers associés. Preuve forte cochée, nom seul décoché.
    func files(for app: InstalledApp) -> [AppFile] {
        if let cached = appFiles[app.path] { return cached }
        var list: [AppFile] = []
        if let id = try? FileInspector.identity(atPath: app.path) {
            list.append(AppFile(path: app.path, kind: .applicationSupport, evidence: .bundleID, size: app.size, identity: id))
        }
        let exe = Bundle(path: app.path)?.executablePath
        list += AppRemnants().files(bundleID: app.bundleID, name: app.name, executable: exe)
        appFiles[app.path] = list
        return list
    }

    func toggleApp(_ app: InstalledApp) {
        let files = files(for: app)
        if selectedApps.contains(app.path) {
            selectedApps.remove(app.path)
            selectedFiles.subtract(files.map(\.path))
        } else {
            selectedApps.insert(app.path)
            selectedFiles.formUnion(files.filter { $0.evidence == .bundleID }.map(\.path))
        }
    }

    var uninstallBytes: Int64 {
        selectedApps.compactMap { appFiles[$0] }.joined().filter { selectedFiles.contains($0.path) }.reduce(0) { $0 + $1.size }
    }

    /// Apps sélectionnées actuellement ouvertes : à quitter avant de désinstaller.
    var runningSelected: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { r in
            guard let url = r.bundleURL else { return false }
            return selectedApps.contains(url.path)
        }
    }

    /// Demande à ces apps de se fermer, sans forcer. Faux si l'une reste ouverte (document non enregistré…).
    private func quit(_ paths: Set<String>) async -> Bool {
        func open() -> [NSRunningApplication] {
            NSWorkspace.shared.runningApplications.filter { $0.bundleURL.map { paths.contains($0.path) } ?? false }
        }
        open().forEach { $0.terminate() }
        for _ in 0..<20 where !open().isEmpty { try? await Task.sleep(for: .milliseconds(500)) }
        let names = open().compactMap(\.localizedName).joined(separator: ", ")
        problem = names.isEmpty ? nil : String(localized: "Toujours ouvert : \(names). Rien n'a été modifié ; fermez l'app puis réessayez.")
        return names.isEmpty
    }

    private func finish(_ report: OperationReport) {
        try? ActivityLog().append(ActivityEntry(module: AppSection.applications.rawValue, report: report))
        CompletionSound.play(.cleanup, completed: !report.trashed.isEmpty || !report.deleted.isEmpty)
        lastReport = report
        if !report.failures.isEmpty {
            problem = String(localized: "\(report.failures.count) éléments n'ont pas pu être retirés (protégés ou appartenant à l'administrateur).")
        }
    }

    func uninstall() async {
        let chosen = apps.filter { selectedApps.contains($0.path) }
        guard await quit(selectedApps) else { return }
        let rootOwned = chosen.map(\.path).filter {
            selectedFiles.contains($0) && (try? FileManager.default.attributesOfItem(atPath: $0)[.ownerAccountID] as? Int) == 0
        }
        if !rootOwned.isEmpty {
            var request = AdminRequest()
            request.releaseApps = rootOwned
            guard (try? await AdminClient.run(request, prompt: String(localized: "MacTendly veut désinstaller une app qui appartient à l'administrateur."))) != nil else {
                problem = String(localized: "Mot de passe administrateur non donné : rien n'a été désinstallé.")
                return
            }
        }
        // Relus après fermeture : en quittant, une app réécrit ses préférences.
        chosen.forEach { appFiles[$0.path] = nil }
        let files = chosen.flatMap { self.files(for: $0) }.filter { selectedFiles.contains($0.path) }
        let report = FileSafety().execute(files.map(\.finding), policy: .userExplicit)
        let gone = Set(report.trashed.map(\.path))
        apps.removeAll { gone.contains($0.path) }
        chosen.forEach { appFiles[$0.path] = nil }
        selectedApps = []
        selectedFiles = []
        finish(report)
    }

    // MARK: Réinitialisation (garder l'app, retirer ses données)

    /// Données reliées par identifiant exact, sans le paquet .app ni les correspondances de nom.
    func resetFiles(for app: InstalledApp) -> [AppFile] {
        files(for: app).filter { !$0.path.hasSuffix(".app") && $0.evidence == .bundleID }
    }

    func reset(_ app: InstalledApp) async {
        guard await quit([app.path]) else { return }
        appFiles[app.path] = nil
        let report = FileSafety().execute(resetFiles(for: app).map(\.finding), policy: .userExplicit)
        appFiles[app.path] = nil
        finish(report)
    }

    // MARK: Installation des mises à jour

    enum InstallState: Equatable { case installing, done, failed(String) }
    @Published var installStates: [String: InstallState] = [:]

    func install(_ update: AppUpdate) async {
        installStates[update.id] = .installing
        guard await quit([update.app.path]) else {
            installStates[update.id] = nil
            return
        }
        do {
            try await UpdateInstaller().install(update)
            installStates[update.id] = .done
            if let fresh = AppInventory.read(update.app.path), let i = apps.firstIndex(where: { $0.path == fresh.path }) { apps[i] = fresh }
        } catch let f as UpdateInstaller.Failure {
            installStates[update.id] = .failed(Self.describe(f))
        } catch {
            installStates[update.id] = .failed(error.localizedDescription)
        }
    }

    static func describe(_ f: UpdateInstaller.Failure) -> String {
        switch f {
        case .notInstallable: String(localized: "Cette app se met à jour par l'App Store ou par elle-même.")
        case .download(let e): String(localized: "Téléchargement impossible : \(e)")
        case .badSignature: String(localized: "Signature de l'éditeur invalide : installation refusée.")
        case .checksumMismatch: String(localized: "L’archive ne correspond pas à l’empreinte Homebrew.")
        case .unsupportedArchive, .noAppInArchive: String(localized: "Format de mise à jour non pris en charge.")
        case .codeSignatureInvalid: String(localized: "Signature de code invalide : installation refusée.")
        case .teamMismatch: String(localized: "La nouvelle version ne vient pas du même éditeur : installation refusée.")
        case .bundleIDMismatch: String(localized: "Ce n'est pas la même app : installation refusée.")
        case .versionNotNewer: String(localized: "La version téléchargée n'est pas plus récente.")
        case .incompatibleArchitecture: String(localized: "La version téléchargée n’est pas compatible avec le processeur de ce Mac.")
        case .gatekeeperRejected: String(localized: "Refusée par Gatekeeper (non notarisée).")
        case .replaceFailed(let e): String(localized: "Remplacement impossible (\(e)) ; l'ancienne version est conservée.")
        }
    }

    // MARK: Restes

    @Published var selectedLeftovers: Set<String> = []

    func removeLeftovers() {
        let files = leftovers.filter { selectedLeftovers.contains($0.path) }
        let report = FileSafety().execute(files.map(\.finding), policy: .userExplicit)
        let gone = Set(report.trashed.map(\.path))
        leftovers.removeAll { gone.contains($0.path) }
        selectedLeftovers = []
        finish(report)
    }

    static func kindTitle(_ k: AppFile.Kind) -> LocalizedStringKey {
        switch k {
        case .applicationSupport: "Données de l'app"
        case .caches: "Caches"
        case .preferences: "Préférences"
        case .containers: "Conteneur"
        case .groupContainers: "Conteneur partagé"
        case .savedState: "État enregistré"
        case .logs: "Journaux"
        case .webData: "Données web"
        case .launchAgents: "Agent de démarrage"
        }
    }
}
