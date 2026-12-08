import SwiftUI

/// Surface des commandes secondaires, lisible aussi lorsque la fenêtre est inactive.
private struct ControlSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false
    var pressed = false

    func body(content: Content) -> some View {
        let emphasized = enabled && (hovered || pressed)
        let shape = RoundedRectangle(cornerRadius: 12)
        content
            .background((scheme == .dark ? Color.white : Color.black).opacity(emphasized ? 0.19 : 0.09), in: shape)
            .overlay(shape.strokeBorder(.primary.opacity(emphasized ? 0.36 : 0.18)).allowsHitTesting(false))
            .contentShape(shape)
            .opacity(enabled ? 1 : 0.48)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: emphasized)
    }
}

struct WindowButtonStyle: ButtonStyle {
    var width: CGFloat? = nil
    var height: CGFloat? = nil

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Typo.body.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, height == nil ? Theme.Spacing.s : 0)
            .frame(width: width, height: height)
            .modifier(ControlSurface(pressed: configuration.isPressed))
    }
}

struct SidebarToggleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .frame(width: 34, height: 26)
            .modifier(ControlSurface(pressed: configuration.isPressed))
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

struct SidebarToggleGlyph: View {
    let compact: Bool

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "sidebar.left")
                .font(.system(size: 12, weight: .medium))
            Image(systemName: compact ? "chevron.right" : "chevron.left")
                .font(.system(size: 7, weight: .bold))
        }
        .accessibilityHidden(true)
    }
}

struct LocationLabel: View {
    let name: String
    let symbol: String

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: symbol).frame(width: 19).accessibilityHidden(true)
            Text(verbatim: name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: Theme.Spacing.s)
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).accessibilityHidden(true)
        }
        .font(Theme.Typo.body.weight(.medium))
        .padding(.horizontal, Theme.Spacing.m)
        .frame(width: 250, height: 43)
        .modifier(ControlSurface())
    }
}

struct WindowProgressStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        if let fraction = configuration.fractionCompleted {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                configuration.label
                GeometryReader { proxy in
                    Capsule().fill(.primary.opacity(0.13))
                        .overlay(alignment: .leading) {
                            Capsule().fill(.tint)
                                .frame(width: proxy.size.width * min(1, max(0, fraction)))
                        }
                }
                .frame(height: 6)
                configuration.currentValueLabel
            }
            .accessibilityRepresentation {
                ProgressView(value: fraction) { configuration.label } currentValueLabel: { configuration.currentValueLabel }
                    .progressViewStyle(.linear)
            }
        } else {
            ProgressView { configuration.label }.progressViewStyle(.circular)
        }
    }
}

extension View {
    func searchSurface() -> some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            self
        }
        .textFieldStyle(.plain)
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .modifier(ControlSurface())
    }

    /// Menu déroulant : son texte prendrait sinon la couleur du module, illisible sur le fond du même module.
    func menuSurface() -> some View { tint(.primary).windowControlSurface().fixedSize() }

    func windowControlSurface() -> some View {
        padding(.horizontal, Theme.Spacing.s)
            .padding(.vertical, Theme.Spacing.xs)
            .modifier(ControlSurface())
    }
}
