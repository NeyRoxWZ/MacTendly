import AppKit
import SwiftUI

/// Icône de la barre des menus et son panneau. `MenuBarExtra` impose sa place sous l'icône ;
/// celui-ci reste toujours dans le coin supérieur droit et entre par le bord de l'écran.
@MainActor
final class MenuPanel: NSObject, ObservableObject {
    static let shared = MenuPanel()
    private static let name = "MacTendlyMenu"
    @Published private(set) var isOpen = false
    private var item: NSStatusItem?
    private var monitors: [Any] = []
    private var lastClose = Date.distantPast
    private lazy var panel: NSPanel = {
        let p = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false // dessinée avec le panneau, pour glisser avec lui
        p.level = .statusBar
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.animationBehavior = .none
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        return p
    }()

    /// Suit le réglage « Activer le menu », dès le lancement puis à chaque changement.
    func start() {
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged), name: UserDefaults.didChangeNotification, object: nil)
        refresh()
    }

    @objc nonisolated private func settingsChanged() { Task { @MainActor in self.refresh() } }

    private func refresh() {
        let wanted = UserDefaults.standard.bool(forKey: Pref.menu)
        if wanted, item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.autosaveName = Self.name
            item.button?.image = Self.icon
            item.button?.toolTip = "MacTendly"
            item.button?.target = self
            item.button?.action = #selector(toggle)
            self.item = item
        } else if !wanted, let item {
            close()
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    @objc func toggle() {
        if isOpen { return close() }
        // Le clic sur l'icône vient peut-être de fermer le panneau : ne pas le rouvrir aussitôt.
        guard Date().timeIntervalSince(lastClose) > 0.35 else { return }
        guard let screen = item?.button?.window?.screen ?? NSScreen.main else { return }
        let area = screen.visibleFrame, width = MenuPanelView.window
        panel.setFrame(NSRect(x: screen.frame.maxX - width, y: area.minY, width: width, height: area.height), display: false)
        // Seul un test de débit, en cours ou dont le résultat n'a pas été vu, garde son détail ouvert.
        if !MenuModel.shared.keepsSpeed { MenuModel.shared.detail = nil }
        // Contenu neuf à chaque ouverture : les mesures s'arrêtent avec lui.
        let host = NSHostingView(rootView: MenuPanelView(panel: self))
        host.sizingOptions = []
        panel.contentView = host
        panel.makeKeyAndOrderFront(nil)
        isOpen = true
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        monitors = [NSEvent.addGlobalMonitorForEvents(matching: clicks) { _ in MainActor.assumeIsolated { MenuPanel.shared.clickedOutside() } },
                    NSEvent.addLocalMonitorForEvents(matching: clicks) { event in
                        MainActor.assumeIsolated { if event.window !== MenuPanel.shared.panel { MenuPanel.shared.clickedOutside() } }
                        return event
                    }].compactMap { $0 }
    }

    /// Un clic ailleurs ferme le panneau, sauf pendant une mesure du débit. L'icône et Échap le ferment toujours.
    private func clickedOutside() {
        if !MenuModel.shared.isTestingSpeed { close() }
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        lastClose = Date()
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        Task {
            try? await Task.sleep(for: .seconds(MenuPanelView.exit))
            guard !isOpen else { return }
            panel.orderOut(nil)
            panel.contentView = nil
        }
    }

    /// Hors d'une scène SwiftUI, les Réglages s'ouvrent par leur commande de menu (⌘,).
    func openSettings() {
        close()
        NSApp.activate()
        guard let menu = NSApp.mainMenu?.items.first?.submenu, let i = menu.items.firstIndex(where: { $0.keyEquivalent == "," }) else { return }
        menu.performActionForItem(at: i)
    }

    /// L'étoile de MacTendly et son éclat. Image modèle : macOS la teinte selon la barre.
    static let icon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            func star(_ c: CGPoint, _ r: CGFloat) {
                let path = NSBezierPath(), k = r * 0.2
                path.move(to: NSPoint(x: c.x, y: c.y + r))
                for (dx, dy, px, py) in [(r, 0, k, k), (0, -r, k, -k), (-r, 0, -k, -k), (0, r, -k, k)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                    path.curve(to: NSPoint(x: c.x + dx, y: c.y + dy), controlPoint: NSPoint(x: c.x + px, y: c.y + py))
                }
                path.fill()
            }
            NSColor.black.setFill()
            star(CGPoint(x: 7.6, y: 7.8), 7.4)
            star(CGPoint(x: 14.6, y: 14.4), 3.2)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "MacTendly"
        return image
    }()
}

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { MenuPanel.shared.close() }
}

/// Glisse du bord droit vers la gauche, et repart par où il est venu.
struct MenuPanelView: View {
    static let width: CGFloat = 430
    /// Deux panneaux, leur espace et la place des ombres.
    static let window = 2 * width + 60
    static let exit = 0.2
    @ObservedObject private var model = MenuModel.shared
    @ObservedObject var panel: MenuPanel
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let tile = model.detail {
                MenuDetail(tile: tile) { section in panel.close(); AppState.shared.show(section) }
                    .id(tile)
                    .transition(still ? .opacity : .asymmetric(insertion: .modifier(active: Slide(hidden: true), identity: Slide(hidden: false)), removal: .opacity))
            }
            MenuView(close: panel.close)
        }
        .animation(.smooth(duration: 0.28), value: model.detail)
        .padding(.top, Theme.Spacing.s).padding(.trailing, 10)
        .offset(x: shown || still ? 0 : Self.window)
        .opacity(shown || !still ? 1 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .tint(Theme.brand)
        .environment(\.layoutDirection, .appLanguage)
        .onAppear { withAnimation(.smooth(duration: 0.32)) { shown = true } }
        .onChange(of: panel.isOpen) { _, open in if !open { withAnimation(.easeIn(duration: Self.exit)) { shown = false } } }
    }

    /// Le détail sort de derrière le panneau principal.
    private struct Slide: ViewModifier {
        let hidden: Bool
        func body(content: Content) -> some View { content.offset(x: hidden ? 70 : 0).blur(radius: hidden ? 12 : 0).opacity(hidden ? 0 : 1) }
    }
}

/// Élément flou et transparent, qui devient net à son tour.
private struct Reveal: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        let visible = shown || still
        content
            .blur(radius: visible ? 0 : 14).opacity(visible ? 1 : 0).offset(x: visible ? 0 : 26)
            .onAppear { withAnimation(.smooth(duration: 0.3).delay(0.05 + Double(index) * 0.028)) { shown = true } }
    }
}

extension View {
    func reveal(_ index: Int) -> some View { modifier(Reveal(index: index)) }
}
