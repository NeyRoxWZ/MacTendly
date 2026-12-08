import AppKit
import MacTendlyKit
import SwiftUI
import UserNotifications

@main
enum Main {
    static func main() {
        // Relancée par AdminClient avec les droits administrateur : une demande, une réponse, aucune interface.
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--admin" {
            guard let response = AdminService.main(CommandLine.arguments[2]) else { exit(1) }
            print(response)
            exit(0)
        }
        MacTendlyApp.main()
    }
}

struct MacTendlyApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @ObservedObject private var state = AppState.shared

    var body: some Scene {
        WindowGroup("MacTendly", id: "main") {
            RootView(state: state)
                .frame(minWidth: Theme.Layout.minWindow.width, minHeight: Theme.Layout.minWindow.height)
                .environmentObject(state.exclusions)
                .environment(\.layoutDirection, .appLanguage)
        }
        .defaultSize(Theme.Layout.defaultWindow)
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {} // une seule fenêtre
            CommandGroup(before: .sidebar) {
                ForEach(Array(AppSection.allCases.enumerated()), id: \.element) { i, s in
                    Button(s.title) { state.show(s) }.keyboardShortcut(KeyEquivalent(Character("\((i + 1) % 10)")))
                }
                Divider()
            }
        }

        Settings {
            SettingsView()
                .environmentObject(state.exclusions)
                .environment(\.layoutDirection, .appLanguage)
                .tint(Theme.brand)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        Pref.register()
        UNUserNotificationCenter.current().delegate = self
        BackgroundMonitor.registerVolumeActions()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        BackgroundMonitor.shared.refresh()
        MenuPanel.shared.start()
        Task { await Art.shared.preload() }
        if !AppState.isSetupPreview { Task { await MacTendlyUpdates.shared.runAutomaticChecks() } }
        // Ouverte avec la session : seulement le menu, sans fenêtre.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == AEEventID(kAEOpenApplication) && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        if atLogin && UserDefaults.standard.bool(forKey: Pref.menu) {
            NSApp.setActivationPolicy(.accessory)
            DispatchQueue.main.async { AppState.mainWindow?.close() }
        } else {
            // Lancée hors d'Xcode, l'app doit se déclarer app « normale » (Dock, menus).
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if AppState.isSetupPreview {
            AppState.shared.showSetupPreview = true
        }
        return true
    }

    @MainActor @objc(scanSelectedFolder:userData:error:)
    func scanSelectedFolder(_ pasteboard: NSPasteboard, userData: String?,
                            error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let state = AppState.shared
        let exclusions = state.exclusions.paths
        guard let path = FinderScanTarget.folder(from: urls, exclusions: exclusions) else {
            error.pointee = String(localized: "Sélectionnez un seul dossier local et accessible dans le Finder.") as NSString
            return
        }
        guard UserDefaults.standard.bool(forKey: Pref.onboarded) else {
            state.show()
            error.pointee = String(localized: "Terminez l’accueil de MacTendly avant de lancer une analyse depuis le Finder.") as NSString
            return
        }
        let model = state.modules.storage
        guard model.phase != .scanning else {
            state.show(.storageMap)
            error.pointee = String(localized: "Une analyse du stockage est déjà en cours.") as NSString
            return
        }
        model.target = path
        state.show(.storageMap)
        model.startScan(exclusions: Set(exclusions))
    }

    /// Avec le menu activé, l'app reste présente dans la barre des menus, sans icône dans le Dock.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        guard UserDefaults.standard.bool(forKey: Pref.menu) else { return true }
        sender.setActivationPolicy(.accessory)
        return false
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let kind = info["kind"] as? String ?? "", section = info["section"] as? String ?? ""
        if kind == AlertKind.externalDrive.rawValue {
            await BackgroundMonitor.shared.openedVolume(path: info["volumePath"] as? String,
                                                        identifier: info["volumeID"] as? String,
                                                        action: response.actionIdentifier)
        } else {
            await BackgroundMonitor.shared.opened(kind: kind, section: section)
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}

struct RootView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var updates = MacTendlyUpdates.shared
    @AppStorage(Pref.onboarded) private var onboarded = false

    var body: some View {
        Group {
            if onboarded && !state.showSetupPreview {
                PageDeck(selection: state.section ?? .smartScan) { page in
                    ModuleScreen(section: page, modules: state.modules)
                        .progressViewStyle(WindowProgressStyle())
                } sidebar: {
                    Sidebar(state: state)
                }
            } else {
                OnboardingView { scan in
                    onboarded = true
                    state.showSetupPreview = false
                    if scan { state.smart.startScan(exclusions: state.exclusions.paths) }
                }
                .background(ModuleBackground(section: .smartScan))
                .tint(AppSection.smartScan.palette.button)
            }
        }
        // Toujours sombre : le texte blanc se lit sur chaque couleur de module.
        .foregroundStyle(.white, .white.opacity(0.84), .white.opacity(0.68))
        .preferredColorScheme(.dark)
        .disabled(updates.isInstalling)
        .overlay(alignment: .top) {
            if updates.isInstalling {
                ProgressView("Installation de MacTendly…")
                    .padding(Theme.Spacing.m)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, Theme.Spacing.l)
            }
        }
        .alert("Mise à jour de MacTendly", isPresented: showUpdate, presenting: updates.automaticOffer) { release in
            Button("Installer") { Task { await updates.install(release) } }
            Button("Plus tard", role: .cancel) {}
        } message: { release in
            Text("MacTendly \(release.version) est disponible.")
        }
    }

    private var showUpdate: Binding<Bool> {
        Binding(
            get: { onboarded && !state.showSetupPreview && updates.automaticOffer != nil },
            set: { if !$0 { updates.dismissAutomaticOffer() } }
        )
    }
}

/// Barre latérale posée sur la couleur du module. Réduite aux icônes après une Analyse intelligente.
private struct Sidebar: View {
    @ObservedObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            sidebarControls
            ForEach(AppSection.allCases.filter { ![.tools, .activity].contains($0) }) { SidebarRow(section: $0, state: state) }
            Spacer(minLength: Theme.Spacing.l)
            SidebarRow(section: .tools, state: state)
            SidebarRow(section: .activity, state: state)
        }
        // Réserve la bande des commandes macOS, y compris l'indicateur de partage.
        .padding(.horizontal, Theme.Spacing.s)
        .padding(.top, Theme.Layout.sidebarTitlebarClearance)
        .padding(.bottom, Theme.Spacing.m)
        .ignoresSafeArea(.container, edges: .top)
        .frame(width: state.compact ? Theme.Layout.compactSidebar : Theme.Layout.sidebar, alignment: .leading)
        .overlay(alignment: .trailing) { LinearGradient(colors: [.clear, .white.opacity(0.14), .clear], startPoint: .top, endPoint: .bottom).frame(width: 1).ignoresSafeArea() }
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: state.compact)
    }

    private var sidebarControls: some View {
        let title: LocalizedStringKey = state.compact ? "Agrandir la barre latérale" : "Réduire la barre latérale"
        return Button {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
                state.compact.toggle()
            }
        } label: {
            SidebarToggleGlyph(compact: state.compact)
        }
        .buttonStyle(SidebarToggleStyle())
        .accessibilityLabel(Text(title))
        .help(title)
        .padding(.trailing, state.compact ? 0 : Theme.Spacing.xs)
        .frame(maxWidth: .infinity, minHeight: 28, alignment: state.compact ? .bottom : .bottomTrailing)
    }
}

private struct SidebarRow: View {
    let section: AppSection
    @ObservedObject var state: AppState
    @State private var hover = false

    var body: some View {
        let on = (state.section ?? .smartScan) == section
        Button { state.section = section } label: {
            HStack(spacing: Theme.Spacing.s) {
                GlyphIcon(section: section, selected: on, hovered: hover).frame(width: 28, height: 24)
                if !state.compact {
                    Text(section.title).font(Theme.Typo.body.weight(on ? .semibold : .regular))
                        .lineLimit(1)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
            .background {
                // Lueur interne : claire sur les bords, plus sombre au milieu.
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(LinearGradient(colors: [section.palette.accent.opacity(0.34), .white.opacity(0.06), section.palette.accent.opacity(0.2)], startPoint: .leading, endPoint: .trailing))
                    .overlay(LightRim(radius: 11, strength: 1.1))
                    .shadow(color: section.palette.accent.opacity(0.25), radius: 10)
                    .opacity(on ? 1 : hover ? 0.5 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.smooth(duration: 0.25), value: hover)
        .animation(.smooth(duration: 0.35), value: on)
        .help(state.compact ? section.name : "")
        .accessibilityLabel(Text(section.title))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
