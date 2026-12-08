import SwiftUI

// MARK: - Boutons (Liquid Glass sur macOS 26+, styles classiques avant)

extension View {
    /// Action principale de l'écran.
    func primaryAction() -> some View { buttonStyle(ActionStyle()) }

    /// Action secondaire : verre neutre.
    func secondaryAction() -> some View { buttonStyle(WindowButtonStyle()) }

    /// Élément flottant au-dessus du contenu (barre d'action).
    @ViewBuilder
    func floatingGlass() -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular, in: .capsule)
        } else {
            self.background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.hairline))
        }
    }

    /// Carte plate à filet (langage de Jarvis).
    func card(padding: CGFloat = Theme.Spacing.m) -> some View {
        self.padding(padding)
            .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(LightRim(radius: Theme.Radius.card, strength: 0.6))
    }
}

// MARK: - En-tête d'écran (aligné à gauche, comme Jarvis)

struct ScreenHeader<Trailing: View>: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.Typo.title)
                Text(subtitle).font(Theme.Typo.body).foregroundStyle(.secondary)
            }
            Spacer()
            trailing
        }
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: LocalizedStringKey, subtitle: LocalizedStringKey) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

// MARK: - Ligne de liste

struct ItemRow: View {
    let symbol: String
    let title: String
    let detail: String
    var value: String = ""
    var checked: Bool? = nil
    var risk: RiskTag.Level? = nil
    var chevron = true
    @State private var on = false
    @State private var hover = false

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            if let checked {
                Toggle("", isOn: Binding(get: { on }, set: { on = $0 }))
                    .toggleStyle(Checkbox(showsLabel: false))
                    .onAppear { on = checked }
            }
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Theme.Typo.body.weight(.medium))
                if !detail.isEmpty {
                    Text(detail).font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: Theme.Spacing.m)
            if let risk { RiskTag(level: risk) }
            if !value.isEmpty {
                Text(value).font(Theme.Typo.body.monospacedDigit()).foregroundStyle(.secondary)
            }
            if chevron {
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, Theme.Spacing.m).padding(.vertical, 9)
        .background(hover ? Theme.cardHover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

/// Groupe de lignes séparées par des filets, dans une carte.
struct RowGroup<Content: View>: View {
    var title: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if let title {
                Text(title).font(Theme.Typo.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.leading, Theme.Spacing.xs)
            }
            // Pas de séparateurs : le survol de ligne suffit (Group(subviews:) exigerait macOS 15).
            VStack(spacing: 0) { content }
            .padding(Theme.Spacing.xs)
            .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline))
        }
    }
}

// MARK: - Barre d'action flottante

struct ActionBar: View {
    let summary: String
    let detail: String
    let action: String

    var body: some View {
        HStack(spacing: Theme.Spacing.l) {
            VStack(alignment: .leading, spacing: 1) {
                Text(summary).font(Theme.Typo.body.weight(.semibold))
                Text(detail).font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
            Button(action) {}.primaryAction()
        }
        .padding(.leading, Theme.Spacing.l).padding(.trailing, Theme.Spacing.s).padding(.vertical, Theme.Spacing.s)
        .floatingGlass()
        .padding(.bottom, Theme.Spacing.l)
    }
}

// MARK: - Petites pièces

struct RiskTag: View {
    enum Level { case safe, caution, manual }
    let level: Level

    var body: some View {
        let (text, color): (String, Color) = switch level {
        case .safe: (String(localized: "Sûr"), Theme.ok)
        case .caution: (String(localized: "Prudence"), Theme.caution)
        case .manual: (String(localized: "À examiner"), Theme.caution)
        }
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
        }
        .font(Theme.Typo.caption)
        .foregroundStyle(.secondary)
    }
}

struct Metric: View {
    let label: String
    let value: String
    let fraction: Double

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(label).font(Theme.Typo.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 20, weight: .semibold).monospacedDigit())
            ProgressView(value: fraction).tint(Theme.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Spacing.m)
    }
}

// MARK: - Gabarit de page commun

/// Toutes les pages utilisent ce gabarit : même marge, même largeur de lecture,
/// contenu centré dans la fenêtre. L'action principale reste près du titre,
/// même en plein écran.
struct Page<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) { content }
                .frame(maxWidth: Theme.Layout.contentWidth, alignment: .leading)
                .padding(.horizontal, Theme.Spacing.xl)
                .padding(.top, Theme.Spacing.l)
                .padding(.bottom, Theme.Layout.bottomInset)
                .frame(maxWidth: .infinity)
        }
    }
}

/// Ligne « icône, titre, détail, actions » des gestionnaires.
struct DetailRow<Trailing: View>: View {
    let symbol: String
    let title: Text
    let detail: Text
    let trailing: Trailing

    init(_ symbol: String, _ title: Text, _ detail: Text, @ViewBuilder trailing: () -> Trailing) {
        self.symbol = symbol
        self.title = title
        self.detail = detail
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            GlyphBadge(symbol: symbol, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                title.font(Theme.Typo.body.weight(.medium))
                detail.font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            trailing
        }
    }
}

/// Bouton plein dans la couleur du module.
struct ActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, 9)
            .background(LinearGradient(colors: [Theme.action.mix(.white, hover ? 0.2 : 0.1), Theme.action], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(LightRim(radius: 11))
            .shadow(color: Theme.action.opacity(enabled ? hover ? 0.6 : 0.35 : 0), radius: hover ? 12 : 7, y: 3)
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .onHover { hover = $0 }
            .animation(.spring(duration: 0.25, bounce: 0.35), value: configuration.isPressed)
            .animation(.smooth(duration: 0.2), value: hover)
    }
}

/// Case à cocher : verre sur la couleur du module, pleine sur les panneaux clairs.
struct Checkbox: ToggleStyle {
    var showsLabel = true
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let dark = scheme == .dark, on = configuration.isOn, shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: Theme.Spacing.s) {
                shape.fill(dark ? Color.white.opacity(0.14) : on ? Theme.action : .black.opacity(0.05))
                    .overlay(shape.strokeBorder(dark ? Color.white.opacity(0.3) : .black.opacity(on ? 0 : 0.25)))
                    .overlay { Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white).scaleEffect(on ? 1 : 0.3).opacity(on ? 1 : 0) }
                    .frame(width: 18, height: 18)
                    .animation(.spring(duration: 0.28, bounce: 0.5), value: on)
                if showsLabel { configuration.label }
            }
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}
