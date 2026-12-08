import AppKit
import MacTendlyKit
import SwiftUI

struct StorageBubbleView: View {
    let node: StorageNode
    let revision: Int
    @Binding var hovered: String?
    let select: (StorageNode?) -> Void
    @State private var layout: StorageBubbles?

    var body: some View {
        VStack(spacing: Theme.Spacing.s) {
            if let layout, !layout.bubbles.isEmpty {
                GeometryReader { geometry in
                    ForEach(layout.bubbles) { bubble in
                        let frame = layout.fittedFrame(for: bubble, in: geometry.size, padding: Theme.Spacing.s)
                        let active = hovered == bubble.id || (bubble.node == nil && hovered.map(layout.groupedNodeIDs.contains) == true)
                        bubbleButton(bubble, diameter: frame.width, active: active)
                            .position(x: frame.midX, y: frame.midY)
                    }
                }
                let active = layout.bubbles.first { bubble in
                    bubble.id == hovered || (bubble.node == nil && hovered.map(layout.groupedNodeIDs.contains) == true)
                }
                Text(active.map { Bytes.string($0.bytes) } ?? Bytes.string(node.size))
                    .font(Theme.Typo.figure).contentTransition(.numericText())
                Text(active.map(label) ?? node.name)
                    .font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(1)
            } else if layout != nil {
                ContentUnavailableView("Aucun élément à afficher", systemImage: "circle.dotted")
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: revision) { layout = StorageBubbles(node: node) }
    }

    private func label(_ bubble: StorageBubbles.Bubble) -> String {
        bubble.node?.name ?? String(localized: "Éléments regroupés")
    }

    private func icon(_ bubble: StorageBubbles.Bubble) -> Image {
        bubble.node.map { Image(nsImage: NSWorkspace.shared.icon(forFile: $0.path)) } ?? Image(systemName: "ellipsis")
    }

    private func bubbleButton(_ bubble: StorageBubbles.Bubble, diameter: CGFloat, active: Bool) -> some View {
        let tint = bubble.node == nil ? Color.secondary : Theme.accent
        let name = label(bubble)
        return Button { select(bubble.node) } label: {
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [tint.opacity(active ? 0.3 : 0.12), tint.opacity(active ? 0.75 : 0.5)],
                                         center: .center, startRadius: diameter * 0.2, endRadius: diameter * 0.5))
                    .overlay { Circle().strokeBorder(tint.opacity(active ? 1 : 0.56), lineWidth: active ? 2 : 1) }
                if diameter > 32 {
                    if diameter >= 74 {
                        VStack(spacing: 2) {
                            icon(bubble).resizable().scaledToFit().frame(width: min(72, diameter * 0.36))
                            Text(name).font(Theme.Typo.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                            Text(Bytes.string(bubble.bytes)).font(Theme.Typo.caption.monospacedDigit()).lineLimit(1)
                        }
                        .padding(.horizontal, Theme.Spacing.s)
                    } else {
                        icon(bubble).resizable().scaledToFit().frame(width: diameter * 0.5)
                    }
                }
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = bubble.id }
            else if hovered == bubble.id { hovered = nil }
        }
        .accessibilityLabel(Text(name))
        .accessibilityValue(Text(Bytes.string(bubble.bytes)))
        .help("\(name) · \(Bytes.string(bubble.bytes))")
    }
}
