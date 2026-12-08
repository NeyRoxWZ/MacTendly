import SwiftUI

/// Le contenu défile sous un en-tête dont les actions restent disponibles.
struct ScrollingPage<Trailing: View, Content: View>: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content
    @Namespace private var scrollSpace
    @State private var offset: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var expandedHeight: CGFloat { subtitle == nil ? 70 : 102 }
    private let collapsedHeight: CGFloat = 52

    var body: some View {
        let travel = expandedHeight - collapsedHeight
        let space = scrollSpace
        let ratio = min(1, max(0, offset / travel))
        let progress = reduceMotion ? (ratio >= 1 ? 1.0 : 0.0) : ratio

        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) { content }
                .frame(maxWidth: Theme.Layout.contentWidth, alignment: .leading)
                .padding(.horizontal, Theme.Spacing.xl)
                .padding(.top, expandedHeight + Theme.Spacing.m)
                .padding(.bottom, Theme.Layout.bottomInset)
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    min(travel, max(0, -geometry.frame(in: .named(space)).minY))
                } action: { offset = $0 }
        }
        .coordinateSpace(name: scrollSpace)
        .overlay(alignment: .top) {
            header(progress: progress)
                .frame(height: expandedHeight - travel * progress, alignment: .top)
                .clipped()
                .background {
                    Rectangle().fill(.regularMaterial).opacity(progress)
                        .ignoresSafeArea(.container, edges: .top)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .bottom) {
                    Rectangle().fill(.primary.opacity(0.13 * progress)).frame(height: 1).allowsHitTesting(false)
                }
                .accessibilitySortPriority(1)
        }
    }

    private func header(progress: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: Theme.Spacing.m) {
                Text(title)
                    .font(.system(size: 36 - 17 * progress, weight: progress == 1 ? .semibold : .medium))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    .offset(y: 8 * (1 - progress))
                Spacer(minLength: 0)
                trailing
            }
            .frame(height: 51)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.top, Theme.Spacing.s)
                    .opacity(1 - min(1, progress * 1.35))
                    .blur(radius: 7 * progress)
                    .offset(y: -14 * progress)
                    .allowsHitTesting(false)
                    .accessibilityHidden(progress >= 0.75)
            }
        }
        .frame(maxWidth: Theme.Layout.contentWidth, alignment: .leading)
        .padding(.horizontal, Theme.Spacing.xl)
        .frame(maxWidth: .infinity)
    }
}

extension ScrollingPage where Trailing == EmptyView {
    init(title: LocalizedStringKey, subtitle: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, subtitle: subtitle, trailing: { EmptyView() }, content: content)
    }
}
