import Foundation

/// Disposition déterministe. L'aire représente la taille, avec un rayon minimal
/// pour conserver une zone cliquable. Les petits éléments sont regroupés.
public struct StorageBubbles: Sendable {
    public struct Bubble: Identifiable, Sendable {
        public var id: String { node?.id ?? StorageBubbles.remainderID }
        public let node: StorageNode?
        public let bytes: Int64
        public let frame: CGRect
    }

    public static let remainderID = "storage.remainder"
    public let bubbles: [Bubble]
    public let bounds: CGRect
    public let groupedNodeIDs: Set<String>

    public init(node: StorageNode) {
        let visible = Array(node.children.filter { $0.size > 0 }.prefix(16))
        let visibleIDs = Set(visible.map(\.id))
        let grouped = node.children.filter { !visibleIDs.contains($0.id) }
        groupedNodeIDs = Set(grouped.map(\.id))
        var entries: [(StorageNode?, Int64)] = visible.map { ($0, $0.size) }
        let remainder = grouped.reduce(node.otherSize) { $0 + $1.size }
        if remainder > 0 || !grouped.isEmpty || node.otherCount > 0 { entries.append((nil, remainder)) }
        entries.sort { $0.1 == $1.1 ? ($0.0?.id ?? "") < ($1.0?.id ?? "") : $0.1 > $1.1 }
        let largest = Double(max(entries.first?.1 ?? 0, 1))
        var circles: [Bubble] = []
        var area = CGRect.null
        for (child, bytes) in entries {
            let radius = max(0.085, sqrt(Double(bytes) / largest))
            let frame = Self.place(radius: radius, around: circles, in: area)
            circles.append(Bubble(node: child, bytes: bytes, frame: frame))
            area = area.union(frame)
        }
        bubbles = circles
        bounds = area.isNull ? .zero : area
    }

    public func fittedFrame(for bubble: Bubble, in size: CGSize, padding: CGFloat) -> CGRect {
        guard bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = max(0, min((size.width - 2 * padding) / bounds.width, (size.height - 2 * padding) / bounds.height))
        let frame = bubble.frame
        return CGRect(x: (frame.minX - bounds.midX) * scale + size.width / 2,
                      y: (frame.minY - bounds.midY) * scale + size.height / 2,
                      width: frame.width * scale, height: frame.height * scale)
    }

    private static let gap = 0.045
    private static let directions: [CGPoint] = (0..<24).map {
        let angle = Double($0) * .pi / 12
        return CGPoint(x: cos(angle), y: sin(angle))
    }

    private static func place(radius: Double, around circles: [Bubble], in area: CGRect) -> CGRect {
        func frame(x: Double, y: Double) -> CGRect {
            CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
        }
        guard !circles.isEmpty else { return frame(x: 0, y: 0) }
        var best = frame(x: area.maxX + radius + gap, y: 0)
        var bestScore = Double.infinity
        for anchor in circles {
            let distance = anchor.frame.width / 2 + radius + gap
            for direction in directions {
                let x = anchor.frame.midX + direction.x * distance, y = anchor.frame.midY + direction.y * distance
                guard circles.allSatisfy({ other in
                    let minimum = other.frame.width / 2 + radius + gap - 1e-8
                    return hypot(other.frame.midX - x, other.frame.midY - y) >= minimum
                }) else { continue }
                let candidate = frame(x: x, y: y)
                let combined = area.union(candidate)
                // Le plus grand côté plutôt que l'aire : sinon les bulles s'alignent en bande et restent petites.
                let score = pow(max(combined.width, combined.height), 2) + (x * x + y * y) * 0.25
                if score < bestScore { best = candidate; bestScore = score }
            }
        }
        return best
    }
}
