import SwiftUI

struct ActivityCardSurface: ViewModifier {
    func body(content: Content) -> some View {
        let corner = Theme.Radius.card
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        content
            .background(LinearGradient(colors: [.white.opacity(0.17), .white.opacity(0.07)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(shape)
            .overlay(LightRim(radius: corner))
    }
}

struct ActivityMetric: View {
    let title: LocalizedStringKey
    let info: LocalizedStringKey
    let art: AppSection
    let value: String?
    let action: LocalizedStringKey
    let open: () -> Void
    @State private var explained = false

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            HStack {
                Text(title).font(Theme.Typo.section).lineLimit(1)
                Spacer(minLength: 0)
                Button("Informations", systemImage: "info.circle") { explained.toggle() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .popover(isPresented: $explained, arrowEdge: .top) {
                        Text(info).padding(Theme.Spacing.m).frame(width: 220)
                    }
            }
            .frame(height: 22)
            GeometryReader { space in
                Group {
                    if let value {
                        Text(verbatim: value).font(.system(size: 29, weight: .light)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.55)
                    } else {
                        art.art.resizable().scaledToFit()
                            .frame(width: space.size.width * 0.66, height: space.size.height * 0.9)
                            .accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button(action: open) {
                Text(action).lineLimit(1).minimumScaleFactor(0.72).frame(maxWidth: .infinity)
            }
            .buttonStyle(WindowButtonStyle(height: 32))
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(ActivityCardSurface())
    }
}
