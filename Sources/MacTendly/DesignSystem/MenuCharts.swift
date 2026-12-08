import SwiftUI

/// Teintes des graphiques du panneau de la barre des menus.
enum ChartTint {
    static let sky = Color(hex: 0x3FB0FF), blue = Color(hex: 0x3A78FF), violet = Color(hex: 0x6A3DFF)
    static let mint = Color(hex: 0x45F0C0), pink = Color(hex: 0xFF82E6), coral = Color(hex: 0xFF6B78), lavender = Color(hex: 0x8494FF), white = Color(white: 0.93)
}

/// Anneau découpé en parts, total = 1. Le reste laisse voir le disque.
struct DonutChart<Center: View>: View {
    let parts: [(value: Double, tint: Color)]
    @ViewBuilder var center: Center

    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(0.08)).padding(4)
            ForEach(parts.indices, id: \.self) { i in
                let start = parts[..<i].reduce(0) { $0 + $1.value }
                Circle().inset(by: 13)
                    .trim(from: start, to: max(start, min(1, start + parts[i].value - 0.004)))
                    .stroke(parts[i].tint, lineWidth: 26).rotationEffect(.degrees(-90))
                    .shadow(color: parts[i].tint.opacity(0.45), radius: 7)
            }
            center
        }
        .frame(width: 206, height: 206)
        .accessibilityElement(children: .combine)
    }
}

/// Couronne de segments : niveau de la batterie, ou progression du test de débit.
struct SegmentRing: View {
    let level: Double
    let tint: Color
    var count = 40
    var width: CGFloat = 26
    var gap: CGFloat = 2.5

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2), radius = min(size.width, size.height) / 2 - width / 2 - 4
            let step = 2 * Double.pi / Double(count), half = Double(gap / radius) / 2
            for i in 0..<count {
                var path = Path()
                let start = Double(i) * step - .pi / 2
                path.addArc(center: center, radius: radius, startAngle: .radians(start + half), endAngle: .radians(start + step - half), clockwise: false)
                context.stroke(path, with: .color(Double(i) < level * Double(count) - 0.01 ? tint : .white.opacity(0.12)), lineWidth: width)
            }
        }
        .shadow(color: tint.opacity(0.4), radius: 8)
        .accessibilityHidden(true)
    }
}

/// Courbe des derniers relevés ; le plus récent est à droite.
struct Sparkline: View {
    let values: [Double]
    let tint: Color
    let top: Double
    var capacity = 60

    var body: some View {
        GeometryReader { g in
            let points = values.suffix(capacity).enumerated().map { i, v in
                CGPoint(x: g.size.width * CGFloat(capacity - min(values.count, capacity) + i) / CGFloat(capacity - 1),
                        y: g.size.height * (1 - min(1, max(0, v / max(top, .leastNonzeroMagnitude)))))
            }
            if let first = points.first, let last = points.last {
                let line = Path { p in p.addLines(points) }
                Path { p in
                    p.addLines(points)
                    p.addLine(to: CGPoint(x: last.x, y: g.size.height))
                    p.addLine(to: CGPoint(x: first.x, y: g.size.height))
                }
                .fill(LinearGradient(colors: [tint.opacity(0.4), tint.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                line.stroke(tint, style: StrokeStyle(lineWidth: 1.2, lineJoin: .round)).shadow(color: tint.opacity(0.6), radius: 4)
                Rectangle().fill(tint).frame(width: 5, height: 5).rotationEffect(.degrees(45)).position(last)
            }
        }
        .accessibilityHidden(true)
    }
}

struct ChartGrid: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            for x in stride(from: 0, through: size.width, by: 10) { path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height)) }
            for y in stride(from: 0, through: size.height, by: 10) { path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)) }
            context.stroke(path, with: .color(.white.opacity(0.07)), lineWidth: 0.5)
        }
        .accessibilityHidden(true)
    }
}
