import AppKit
import SwiftUI

// MARK: - Objets des modules

/// Les illustrations de module intègrent leur ombre de contact.
struct ModuleEmblem: View {
    let section: AppSection
    var size: CGFloat = 320

    var body: some View {
        section.art.resizable().scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

// MARK: - Transitions

extension EnvironmentValues {
    @Entry var moduleNavigation: ModuleNavigation? = nil
}

struct ModuleNavigation {
    let section: AppSection
    let isCurrent: Bool
    let dissolve: PageDissolve?
}

/// Le fond et le bouton dans sa fenêtre attachée lisent la même horloge.
struct PageDissolve {
    static let duration = 0.45
    let start: Date
    let source: Palette
    let destination: Palette

    func progress(at date: Date) -> Double {
        let t = min(1, max(0, date.timeIntervalSince(start) / Self.duration))
        return t * t * (3 - 2 * t)
    }

    func palette(at date: Date) -> Palette {
        source.blended(toward: destination, fraction: progress(at: date))
    }
}

/// Deux pages en règle générale. Un nouveau clic repart des positions à l'écran
/// et laisse finir la sortie des pages encore visibles.
struct PageDeck<Page: View, Sidebar: View>: View {
    let selection: AppSection
    private let page: (AppSection) -> Page
    private let sidebar: () -> Sidebar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayed: AppSection
    @State private var flight: Flight?

    init(selection: AppSection, @ViewBuilder page: @escaping (AppSection) -> Page, @ViewBuilder sidebar: @escaping () -> Sidebar) {
        self.selection = selection
        self.page = page
        self.sidebar = sidebar
        _displayed = State(initialValue: selection)
    }

    var body: some View {
        let active = flight?.destination ?? displayed
        HStack(spacing: 0) {
            sidebar()
            TimelineView(.animation(paused: flight == nil)) { context in
                let progress = flight?.dissolve.progress(at: context.date) ?? 1
                let layers = flight?.layers ?? [Layer(section: displayed, from: .rest, to: .rest)]
                ZStack {
                    ForEach(layers) { layer in
                        let isCurrent = layer.section == active
                        let pose = layer.pose(at: progress, arriving: isCurrent)
                        page(layer.section)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .environment(\.moduleNavigation, ModuleNavigation(section: layer.section, isCurrent: isCurrent, dissolve: flight?.dissolve))
                            .tint(layer.section.palette.button)
                            .offset(y: pose.y)
                            .blur(radius: pose.blur)
                            .opacity(pose.opacity)
                            .allowsHitTesting(isCurrent && flight == nil)
                            .accessibilityHidden(!isCurrent)
                            .transition(.identity)
                    }
                }
            }
        }
        .background {
            TimelineView(.animation(paused: flight == nil)) { context in
                ModuleBackground(palette: flight?.dissolve.palette(at: context.date) ?? displayed.palette)
            }
        }
        .tint(active.palette.button)
        .onChange(of: selection) { _, target in navigate(to: target) }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { settle(on: selection) }
        }
        .task(id: flight?.dissolve.start) {
            guard let flight else { return }
            let remaining = PageDissolve.duration - Date.now.timeIntervalSince(flight.dissolve.start)
            if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
            guard !Task.isCancelled, self.flight?.dissolve.start == flight.dissolve.start else { return }
            settle(on: flight.destination)
        }
    }

    private func settle(on target: AppSection) {
        displayed = target
        flight = nil
    }

    private func navigate(to target: AppSection) {
        let current = flight?.destination ?? displayed
        guard target != current else { return }
        guard !reduceMotion else { settle(on: target); return }

        let now = Date.now
        let order = AppSection.allCases
        let direction: CGFloat = order.firstIndex(of: target)! > order.firstIndex(of: current)! ? 1 : -1
        let progress = flight?.dissolve.progress(at: now) ?? 1
        let poses = flight?.layers.map { layer in
            (layer.section, layer.pose(at: progress, arriving: layer.section == current))
        } ?? [(displayed, .rest)]
        var destinationPose = Pose(y: 90 * direction, blur: 16, opacity: 0)
        var layers: [Layer] = []
        for (section, pose) in poses {
            if section == target {
                if pose.opacity > 0 { destinationPose = pose }
            } else if pose.opacity > 0 {
                layers.append(Layer(section: section, from: pose, to: Pose(y: -90 * direction, blur: 16, opacity: 0)))
            }
        }
        layers.append(Layer(section: target, from: destinationPose, to: .rest))
        let dissolve = PageDissolve(start: now, source: flight?.dissolve.palette(at: now) ?? displayed.palette, destination: target.palette)
        flight = Flight(destination: target, layers: layers, dissolve: dissolve)
    }

    private struct Flight {
        let destination: AppSection
        let layers: [Layer]
        let dissolve: PageDissolve
    }

    private struct Layer: Identifiable {
        let section: AppSection
        let from: Pose
        let to: Pose
        var id: AppSection { section }

        func pose(at progress: Double, arriving: Bool) -> Pose {
            let t = arriving ? progress : min(1, 2 * progress)
            return Pose(
                y: from.y + (to.y - from.y) * t,
                blur: from.blur + (to.blur - from.blur) * t,
                opacity: from.opacity + (to.opacity - from.opacity) * t
            )
        }
    }

    private struct Pose {
        let y: CGFloat
        let blur: CGFloat
        let opacity: Double

        static var rest: Self { Pose(y: 0, blur: 0, opacity: 1) }
    }
}

/// Entrée en cascade des tuiles et des lignes.
private struct Cascade: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.moduleNavigation) private var navigation

    func body(content: Content) -> some View {
        let immediate = still || navigation?.dissolve != nil
        let visible = shown || immediate
        content
            .offset(y: visible ? 0 : 36).blur(radius: visible ? 0 : 10).opacity(visible ? 1 : 0).scaleEffect(visible ? 1 : 0.96)
            .onAppear {
                if immediate {
                    shown = true
                } else {
                    withAnimation(.spring(duration: 0.55, bounce: 0.22).delay(Double(index) * 0.06)) { shown = true }
                }
            }
    }
}

extension View {
    func cascade(_ index: Int) -> some View { modifier(Cascade(index: index)) }
}

// MARK: - Bouton à cheval sur le bord

/// Le gros bouton rond vit dans sa propre petite fenêtre, attachée à la fenêtre principale :
/// il peut ainsi dépasser du bord, et reste en place quand la page change.
@MainActor
final class EdgeButton: ObservableObject {
    struct Spec {
        var title: LocalizedStringKey
        var progress: Double?
        var prominent: Bool
        var enabled: Bool
        var palette: Palette
        var action: () -> Void
    }

    static let shared = EdgeButton()
    @Published private(set) var spec: Spec?
    private(set) var dissolve: PageDissolve?
    private var owner: ObjectIdentifier?
    private weak var parent: NSWindow?
    private var observers: [NSObjectProtocol] = []
    private lazy var window: NSWindow = {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: .borderless, backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.isReleasedWhenClosed = false
        w.isExcludedFromWindowsMenu = true
        w.contentView = FirstClickView(rootView: EdgeButtonView())
        return w
    }()

    func show(_ anchor: NSView, _ spec: Spec, dissolve: PageDissolve?, claim: Bool) {
        let id = ObjectIdentifier(anchor)
        if claim { owner = id }
        guard owner == id else { return }
        self.dissolve = dissolve
        withAnimation(dissolve == nil ? .smooth(duration: 0.4) : nil) { self.spec = spec }
        if let host = anchor.window { attach(to: host, centerX: anchor.convert(anchor.bounds, to: nil).midX) }
    }

    func hide(_ anchor: ObjectIdentifier) {
        // L'ancre de la page entrante peut prendre le relais dans la même mise à jour.
        DispatchQueue.main.async {
            guard self.owner == anchor else { return }
            self.owner = nil
            self.dissolve = nil
            withAnimation(.smooth(duration: 0.25)) { self.spec = nil }
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                guard self.owner == nil else { return }
                self.parent?.removeChildWindow(self.window)
                self.parent = nil
                self.window.orderOut(nil)
            }
        }
    }

    private func attach(to host: NSWindow, centerX: CGFloat) {
        let full = host.styleMask.contains(.fullScreen)
        // Un tiers dépasse ; jamais derrière le Dock ni hors de l'écran.
        var y = host.frame.minY + (full ? 74 : 16)
        if !full, let visible = host.screen?.visibleFrame { y = max(y, visible.minY + 52) }
        window.setFrameOrigin(NSPoint(x: host.frame.minX + centerX - 100, y: y - 100))
        guard parent !== host else { return }
        parent?.removeChildWindow(window)
        parent = host
        host.addChildWindow(window, ordered: .above)
        observers.forEach(NotificationCenter.default.removeObserver)
        // Pendant une demande de confirmation, le bouton ne doit pas répondre.
        observers = [(NSWindow.willBeginSheetNotification, true), (NSWindow.didEndSheetNotification, false)].map { name, blocked in
            NotificationCenter.default.addObserver(forName: name, object: host, queue: .main) { _ in MainActor.assumeIsolated { EdgeButton.shared.window.ignoresMouseEvents = blocked } }
        }
    }
}

private final class FirstClickView: NSHostingView<EdgeButtonView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Emplacement réservé dans la page ; pilote la petite fenêtre.
struct EdgeAnchor: NSViewRepresentable {
    let spec: EdgeButton.Spec
    let navigation: ModuleNavigation?

    func makeNSView(context: Context) -> Anchor { Anchor(spec: spec, navigation: navigation) }
    func updateNSView(_ view: Anchor, context: Context) {
        let wasCurrent = view.isCurrent
        view.spec = spec
        view.navigation = navigation
        if view.isCurrent {
            view.sync(claim: !wasCurrent)
        } else if wasCurrent {
            EdgeButton.shared.hide(ObjectIdentifier(view))
        }
    }
    static func dismantleNSView(_ view: Anchor, coordinator: ()) {
        EdgeButton.shared.hide(ObjectIdentifier(view))
    }

    final class Anchor: NSView {
        var spec: EdgeButton.Spec
        var navigation: ModuleNavigation?
        var isCurrent: Bool { navigation?.isCurrent ?? true }

        init(spec: EdgeButton.Spec, navigation: ModuleNavigation?) {
            self.spec = spec
            self.navigation = navigation
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                EdgeButton.shared.hide(ObjectIdentifier(self))
            } else {
                sync(claim: true)
            }
        }
        override func layout() {
            super.layout()
            sync(claim: false)
        }

        func sync(claim: Bool) {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil, self.isCurrent else { return }
                var button = self.spec
                button.action = { [weak self] in
                    guard let self, self.window != nil, self.isCurrent else { return }
                    self.spec.action()
                }
                EdgeButton.shared.show(self, button, dissolve: self.navigation?.dissolve, claim: claim)
            }
        }
    }
}

struct EdgeButtonView: View {
    @ObservedObject private var model = EdgeButton.shared
    @State private var hover = false

    var body: some View {
        TimelineView(.animation(paused: model.dissolve == nil)) { context in
            button(at: context.date)
        }
        .frame(width: 200, height: 200)
        .animation(.smooth(duration: 0.25), value: hover)
        .environment(\.colorScheme, .dark)
    }

    private func button(at date: Date) -> some View {
        ZStack {
            if let s = model.spec {
                let palette = model.dissolve?.palette(at: date) ?? s.palette
                let c = palette.button
                // Lueur extérieure à deux teintes.
                Circle().fill(c).frame(width: 92, height: 92).blur(radius: hover ? 30 : 22).opacity(s.enabled ? (hover ? 0.95 : 0.7) : 0)
                    .overlay(Circle().fill(palette.glow).frame(width: 50, height: 50).blur(radius: 22).offset(x: 26, y: -30).opacity(s.enabled ? 0.8 : 0))
                    .allowsHitTesting(false)
                Button(action: s.action) {
                    Text(s.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 3)
                        .contentTransition(.opacity).frame(width: 96, height: 96)
                }
                .buttonStyle(EdgeStyle(spec: s, color: c, hover: hover))
                .disabled(!s.enabled)
                .onHover { hover = $0 }
                if let p = s.progress {
                    Circle().trim(from: 0, to: max(0.01, p)).stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
                        .frame(width: 104, height: 104).animation(.linear(duration: 0.3), value: p).allowsHitTesting(false)
                }
            }
        }
    }
}

/// Disque sombre au centre, lumineux au bord, cerclé de blanc.
private struct EdgeStyle: ButtonStyle {
    let spec: EdgeButton.Spec
    let color: Color
    let hover: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Circle().fill(RadialGradient(colors: [color.mix(.black, hover ? 0.28 : 0.42), color.mix(.white, 0.16)], center: .center, startRadius: 8, endRadius: 50)))
            .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.6)], startPoint: .top, endPoint: .bottom), lineWidth: spec.progress == nil ? 2 : 1))
            .saturation(spec.enabled ? 1 : 0.35).brightness(spec.enabled ? 0 : -0.12)
            .scaleEffect(configuration.isPressed ? 0.94 : hover && spec.enabled ? 1.05 : 1)
            .contentShape(Circle())
            .animation(.spring(duration: 0.3, bounce: 0.4), value: configuration.isPressed)
    }
}
