import AppKit
import MacTendlyKit
import SwiftUI
import UserNotifications

/// Surveillance facultative, seulement tant que le menu est activé. Une vérification légère toutes les
/// 5 minutes ; les dossiers sont suivis par évènements, sans parcours répété.
@MainActor
final class BackgroundMonitor: ObservableObject {
    static let shared = BackgroundMonitor()
    @Published private(set) var threat: String?
    @Published private(set) var isRealtime = false
    @Published private(set) var lastScan = UserDefaults.standard.object(forKey: Pref.lastBackgroundScan) as? Date
    private var found: AntivirusScan?
    private var loop: Task<Void, Never>?
    private var downloads: FolderWatcher?
    private var trash: FolderWatcher?
    private var volumeObserver: NSObjectProtocol?
    private var trashedApps: Set<String> = []
    private var pending: Set<String> = []
    private var settle: Task<Void, Never>?
    private var isScanning = false
    /// Après un échec, nouvel essai le lendemain et non toutes les 5 minutes.
    private var lastAttempt = Date.distantPast
    private var memoryStrikes = 0
    private let defaults = UserDefaults.standard
    private let home = FileInspector.realPath(NSHomeDirectory()) ?? NSHomeDirectory()

    /// Applique les réglages actuels. À rappeler après chaque changement.
    func refresh() {
        let active = defaults.bool(forKey: Pref.menu), allowed = active && PermissionProbe.fullDiskAccess() == .granted
        if active, loop == nil {
            loop = Task {
                while !Task.isCancelled {
                    await check()
                    try? await Task.sleep(for: .seconds(300), tolerance: .seconds(60))
                }
            }
        } else if !active {
            loop?.cancel()
            loop = nil
        }
        isRealtime = allowed && defaults.bool(forKey: Pref.realtime) && Antivirus().isInstalled
        if isRealtime {
            if downloads == nil {
                downloads = FolderWatcher([home + "/Downloads", home + "/Library/LaunchAgents"]) { paths in Task { @MainActor in BackgroundMonitor.shared.changed(paths) } }
            }
        } else { downloads = nil }
        if allowed && isOn(.appTrashed) {
            if trash == nil {
                trashedApps = Set(appsInTrash())
                trash = FolderWatcher([home + "/.Trash"]) { _ in Task { @MainActor in BackgroundMonitor.shared.trashChanged() } }
            }
        } else { trash = nil }
        watchExternalVolumes(active && isOn(.externalDrive))
    }

    private static let volumeCategory = "externalDrive"
    private static let volumeScan = "externalDrive.scan"
    private static let volumeCleanup = "externalDrive.cleanup"

    static func registerVolumeActions() {
        let cleanup = UNNotificationAction(identifier: volumeCleanup, title: String(localized: "Examiner la Corbeille du disque"), options: [.foreground])
        let scan = UNNotificationAction(identifier: volumeScan, title: String(localized: "Analyser ce disque"), options: [.foreground])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: volumeCategory, actions: [scan, cleanup], intentIdentifiers: []),
            UNNotificationCategory(identifier: volumeCategory + ".cleanup", actions: [cleanup], intentIdentifiers: [])
        ])
    }

    private func watchExternalVolumes(_ enabled: Bool) {
        let center = NSWorkspace.shared.notificationCenter
        if enabled, volumeObserver == nil {
            volumeObserver = center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { notification in
                guard let url = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
                Task { @MainActor in BackgroundMonitor.shared.volumeMounted(url) }
            }
        } else if !enabled, let volumeObserver {
            center.removeObserver(volumeObserver)
            self.volumeObserver = nil
        }
    }

    private func volumeMounted(_ url: URL) {
        guard volumeObserver != nil, let volume = ExternalVolume.connected(at: url) else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Disque connecté : \(volume.name)")
        content.body = String(localized: "Choisissez une action pour ce disque.")
        content.categoryIdentifier = Self.volumeCategory + (Antivirus().isInstalled ? "" : ".cleanup")
        content.userInfo = ["kind": AlertKind.externalDrive.rawValue, "volumePath": volume.url.path, "volumeID": volume.identifier]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "mount-" + volume.identifier, content: content, trigger: nil))
    }

    func openedVolume(path: String?, identifier: String?, action: String) {
        guard let path, let volume = ExternalVolume.connected(at: URL(fileURLWithPath: path, isDirectory: true)),
              volume.identifier == identifier else { return }
        let app = AppState.shared
        switch action {
        case Self.volumeScan:
            let model = app.modules.protection
            app.show(.protection)
            if model.phase != .scanning, Antivirus().isInstalled {
                model.target = .folder(path)
                model.startScan(exclusions: app.exclusions.paths, focus: .threats)
            }
        case Self.volumeCleanup:
            let model = app.modules.cleanup
            app.show(.cleanup)
            if ![.scanning, .executing].contains(model.phase) {
                model.startScan(exclusions: app.exclusions.paths, focus: .trashBins, externalTrashOn: volume.url)
            }
        case UNNotificationDefaultActionIdentifier:
            NSWorkspace.shared.activateFileViewerSelecting([volume.url])
        default: break
        }
    }

    private func isOn(_ k: AlertKind) -> Bool { defaults.bool(forKey: Pref.alert(k.rawValue)) }

    // MARK: Vérifications périodiques

    private func check() async {
        if isOn(.memory) {
            // Deux relevés critiques de suite : un pic ne suffit pas.
            memoryStrikes = MemoryUsage.now().pressure >= 4 ? memoryStrikes + 1 : 0
            if memoryStrikes >= 2 { send(.memory, String(localized: "La mémoire est saturée"), String(localized: "Fermez les apps ou onglets dont vous ne vous servez pas."), .performance) }
        }
        if isOn(.diskSpace), let v = VolumeInfo.mounted().first(where: { $0.path == "/" }), v.total > 0, v.available < gigabytes(Pref.diskLimit) {
            send(.diskSpace, String(localized: "Le disque est presque plein"), String(localized: "Il reste \(Bytes.string(v.available))."), .cleanup)
        }
        if isOn(.trash), canSend(.trash), PermissionProbe.fullDiskAccess() == .granted {
            let path = home + "/.Trash"
            let size = await Task.detached(priority: .background) { FileInspector.allocatedSize(atPath: path).bytes }.value
            if size > gigabytes(Pref.trashLimit) { send(.trash, String(localized: "La Corbeille occupe \(Bytes.string(size))"), String(localized: "Videz-la pour récupérer cet espace."), .cleanup) }
        }
        if isOn(.deviceBattery), canSend(.deviceBattery) {
            let low = await Task.detached(priority: .background) { ConnectedDevice.bluetooth().filter { ($0.battery ?? 100) <= 15 } }.value
            if let d = low.first { send(.deviceBattery, String(localized: "Batterie faible : \(d.name)"), "\(d.battery ?? 0) %", nil) }
        }
        if isOn(.scanReminder) {
            let days = Double(defaults.integer(forKey: Pref.reminderDays)), last = SmartScanModel.lastScan
            if let last, Date().timeIntervalSince(last) > days * 86_400 {
                send(.scanReminder, String(localized: "Un point sur votre Mac ?"), String(localized: "Dernière analyse : \(last.formatted(date: .abbreviated, time: .omitted))"), .smartScan)
            }
        }
        if defaults.bool(forKey: Pref.weeklyScan), Antivirus().isInstalled, PermissionProbe.fullDiskAccess() == .granted,
           Date().timeIntervalSince(lastScan ?? .distantPast) > 7 * 86_400, Date().timeIntervalSince(lastAttempt) > 86_400, !ProcessInfo.processInfo.isLowPowerModeEnabled, BatteryInfo.now().map({ $0.isPluggedIn }) ?? true {
            lastAttempt = Date()
            await scan(Antivirus.zones(.quick), isWeekly: true)
        }
    }

    private func gigabytes(_ key: String) -> Int64 { Int64(defaults.integer(forKey: key)) * 1_000_000_000 }

    // MARK: Antivirus

    private func changed(_ paths: [String]) {
        pending.formUnion(paths)
        settle?.cancel()
        // Attend 15 secondes de calme : un seul chargement du moteur pour un lot de fichiers.
        settle = Task {
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled, isRealtime, !isScanning else { return }
            let batch = Antivirus.worthScanning(Array(pending))
            pending = []
            if !batch.isEmpty { await scan(batch.map { ScanZone($0) }, isWeekly: false) }
        }
    }

    private func scan(_ targets: [ScanZone], isWeekly: Bool) async {
        guard !isScanning else { return }
        isScanning = true
        if (Antivirus().signaturesDate ?? .distantPast) < Date().addingTimeInterval(-86_400) { try? await Antivirus().updateSignatures() }
        let excluded = AppState.shared.exclusions.paths
        let targets = targets.filter { t in !excluded.contains { t.path == $0 || t.path.hasPrefix($0 + "/") } }
        let result = await Task.detached(priority: .utility) { await Antivirus().scan(targets, mode: .quick, exclusions: excluded, background: true) }.value
        isScanning = false
        if isWeekly && !result.failed {
            lastScan = Date()
            defaults.set(lastScan, forKey: Pref.lastBackgroundScan)
        }
        if let t = result.threats.first {
            threat = t.name
            found = result
            // Une menace est signalée même si les autres alertes sont coupées.
            send(.threat, String(localized: "Menace trouvée : \(t.name)"), (t.path as NSString).lastPathComponent, .protection)
        }
        // Fichiers arrivés pendant l'analyse.
        if !pending.isEmpty { changed([]) }
    }

    // MARK: App jetée à la Corbeille

    private func appsInTrash() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: home + "/.Trash")) ?? []).filter { $0.hasSuffix(".app") }.map { home + "/.Trash/" + $0 }
    }

    private func trashChanged() {
        let now = Set(appsInTrash()), new = now.subtracting(trashedApps)
        trashedApps = now
        for path in new {
            guard let id = Bundle(path: path)?.bundleIdentifier, !id.hasPrefix("com.apple."),
                  // Ancienne version remplacée par une mise à jour : l'app est toujours là.
                  !NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id).contains(where: { !$0.path.contains("/.Trash/") }) else { continue }
            let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            Task {
                let files = await Task.detached(priority: .utility) { AppRemnants().files(bundleID: id, name: name).filter { $0.evidence == .bundleID } }.value
                if !files.isEmpty {
                    send(.appTrashed, String(localized: "\(name) a laissé des fichiers"), String(localized: "\(Bytes.string(files.reduce(0) { $0 + $1.size })) à retirer dans Résidus d'applications."), .applications)
                }
            }
        }
    }

    // MARK: Notifications

    private func canSend(_ k: AlertKind) -> Bool { k.canRepeat(last: defaults.object(forKey: Pref.lastAlert(k.rawValue)) as? Date) }

    private func send(_ k: AlertKind, _ title: String, _ body: String, _ section: AppSection?) {
        guard canSend(k) else { return }
        defaults.set(Date(), forKey: Pref.lastAlert(k.rawValue))
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.userInfo = ["kind": k.rawValue, "section": section?.rawValue ?? ""]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// Clic sur une notification : ouvre le bon écran, avec le bon contenu.
    func opened(kind: String, section: String) {
        let app = AppState.shared, excluded = app.exclusions.paths
        app.show(AppSection(rawValue: section))
        switch AlertKind(rawValue: kind) {
        case .threat:
            if let found { app.modules.protection.present(found, exclusions: excluded) }
            threat = nil
            found = nil
        case .appTrashed: if app.modules.applications.phase != .scanning { app.modules.applications.startScan(focus: .leftovers) }
        case .trash: if ![.scanning, .executing].contains(app.modules.cleanup.phase) { app.modules.cleanup.startScan(exclusions: excluded, focus: .trashBins) }
        default: break
        }
    }

    /// Demande l'autorisation au moment où une alerte est activée, jamais avant.
    static func authorize() async -> Bool { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false }
}
