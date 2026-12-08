import AppKit
import SwiftUI

// Disposition commune aux modules :
// objet 3D à gauche, titre + capacités à droite, gros bouton rond en bas au centre.

/// Capacité listée sur l'écran d'accueil d'un module.
struct Capability: Identifiable {
    let id = UUID()
    let symbol: String
    let title: LocalizedStringKey
}

/// Écran d'accueil / d'analyse d'un module.
struct ModuleStage<Accessory: View>: View {
    let art: AppSection
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    let capabilities: [Capability]
    var emblemFooter: AnyView? = nil
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: Theme.Spacing.xl * 1.5) {
            ModuleEmblem(section: art)
                .overlay(alignment: .bottom) { emblemFooter?.offset(y: 27) }
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    Text(title).font(.system(size: 36, weight: .medium))
                    Text(subtitle).font(.system(size: 15)).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    ForEach(capabilities) { c in
                        Label { Text(c.title).font(Theme.Typo.body.weight(.medium)) } icon: {
                            Image(systemName: c.symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 24, height: 24)
                                .background(LinearGradient(colors: [art.palette.button.mix(.white, 0.3), art.palette.button], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.white.opacity(0.35)))
                        }
                    }
                }
                accessory
            }
            .frame(maxWidth: 380, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 120)
    }
}

/// Gros bouton rond d'action principale (Analyser, Stop, Nettoyer), à cheval sur le bas de la fenêtre.
struct RoundActionButton: View {
    let title: LocalizedStringKey
    var progress: Double? = nil
    var prominent = true
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @Environment(\.moduleNavigation) private var navigation

    var body: some View {
        let section = navigation?.section ?? AppState.shared.section ?? .smartScan
        EdgeAnchor(spec: .init(title: title, progress: progress, prominent: prominent, enabled: enabled, palette: section.palette, action: action), navigation: navigation)
            .frame(width: 110, height: 64)
    }
}

extension Color {
    /// `Color.mix` d'Apple demande macOS 15.
    func mix(_ other: Color, _ fraction: Double) -> Color {
        Color(nsColor: NSColor(self).usingColorSpace(.sRGB)?.blended(withFraction: fraction, of: NSColor(other).usingColorSpace(.sRGB) ?? .white) ?? NSColor(self))
    }
}

/// Tuile de résultat, une par catégorie.
struct ResultTile: View {
    let title: LocalizedStringKey
    let value: String
    let caption: LocalizedStringKey
    @Binding var isOn: Bool
    var enabled = true
    var showsToggle = true
    let review: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack {
                if showsToggle {
                    Toggle(isOn: $isOn) { Text(title).font(Theme.Typo.body.weight(.semibold)) }
                        .toggleStyle(Checkbox())
                        .disabled(!enabled)
                } else {
                    Text(title).font(Theme.Typo.body.weight(.semibold))
                }
                Spacer()
            }
            Spacer(minLength: Theme.Spacing.m)
            Text(value)
                .font(enabled ? .system(size: 28, weight: .semibold).monospacedDigit() : Theme.Typo.section)
                .foregroundStyle(enabled ? .primary : .secondary)
            HStack {
                Text(caption).font(Theme.Typo.caption).foregroundStyle(.secondary)
                Spacer()
                if enabled { Button("Examiner", action: review).buttonStyle(PillStyle()) }
            }
        }
        .padding(Theme.Spacing.l)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .glassTile()
        .cascade(1)
    }
}

/// Bouton translucide des tuiles, cerclé de lumière.
struct PillStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let dark = scheme == .dark
        configuration.label.font(.system(size: 12, weight: .semibold)).foregroundStyle(dark ? .white : Theme.action)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background((dark ? Color.white : Theme.action).opacity(configuration.isPressed ? 0.3 : dark ? 0.17 : 0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder((dark ? Color.white : Theme.action).opacity(0.22)))
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: configuration.isPressed)
    }
}

/// Liseré lumineux : clair en haut à gauche, presque éteint au milieu.
struct LightRim: View {
    let radius: CGFloat
    var strength = 1.0
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(LinearGradient(colors: [.white.opacity(0.5 * strength), .white.opacity(0.1 * strength), .white.opacity(0.26 * strength)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .allowsHitTesting(false)
    }
}

private struct GlassTile: ViewModifier {
    @State private var hover = false
    func body(content: Content) -> some View {
        content
            .background(LinearGradient(colors: [.white.opacity(hover ? 0.18 : 0.13), .white.opacity(hover ? 0.1 : 0.06)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(LightRim(radius: 20, strength: hover ? 1.2 : 0.75))
            .onHover { hover = $0 }
            .animation(.smooth(duration: 0.25), value: hover)
    }
}

/// Titre du module au centre et « Recommencer » à gauche, dans la barre de titre.
private struct RestartBar: ViewModifier {
    let shown: Bool
    let action: () -> Void
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            if shown {
                ZStack {
                    Text((AppState.shared.section ?? .smartScan).title).font(Theme.Typo.body.weight(.semibold))
                    HStack {
                        Button("Recommencer", systemImage: "arrow.counterclockwise", action: action).buttonStyle(.plain).font(Theme.Typo.body.weight(.semibold))
                        Spacer()
                    }
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, Theme.Spacing.l).frame(height: 24)
                .transition(.opacity)
            }
        }
    }
}

extension View {
    func glassTile() -> some View { modifier(GlassTile()) }
    func restartBar(_ shown: Bool, action: @escaping () -> Void) -> some View { modifier(RestartBar(shown: shown, action: action)) }

    /// Panneau clair des gestionnaires, posé sur la couleur du module : de longues listes s'y lisent mieux.
    @MainActor func managerPanel() -> some View {
        self.foregroundStyle(Color.black.opacity(0.86), Color.black.opacity(0.58), Color.black.opacity(0.5))
            .tint(Theme.action)
            .background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .environment(\.colorScheme, .light)
            .shadow(color: .black.opacity(0.4), radius: 24, y: 8)
            .padding(Theme.Spacing.s)
            .ignoresSafeArea(.container, edges: .top)
            // Les listes ont besoin de largeur : la barre latérale se réduit aux icônes.
            .onAppear { AppState.shared.compact = true }
            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .scale(scale: 0.94, anchor: .bottom).combined(with: .opacity)))
    }
}

enum Bytes {
    static func string(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
    /// Mémoire vive : 1 Go = 1024 Mo, comme macOS (« 16 Go », pas « 17,18 Go »).
    static func memory(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .memory) }
}

/// Bandeau affiché quand l'accès complet au disque manque : on dit ce qu'on ne voit pas, sans alarmer.
struct FullDiskAccessBanner: View {
    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            Image(systemName: "lock").foregroundStyle(.secondary)
            Text("Certains dossiers protégés n'ont pas été analysés. Accordez l'accès complet au disque pour tout voir.")
                .font(Theme.Typo.caption).foregroundStyle(.secondary)
            Spacer()
            Button("Ouvrir les Réglages") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
            }
            .controlSize(.small)
        }
        .padding(Theme.Spacing.m)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    }
}
