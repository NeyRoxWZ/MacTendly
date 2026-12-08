import SwiftUI

struct GlyphIcon: View {
    let section: AppSection
    let selected: Bool
    let hovered: Bool

    var body: some View {
        let p = section.palette
        let accented = selected || hovered
        let symbol = ModuleGlyph(section: section)
        ZStack {
            symbol.fill(accented ? p.top.mix(.black, 0.25) : Color(hex: 0x746B92), style: FillStyle(eoFill: true))
                .frame(width: 21, height: 21)
                .offset(y: 2)
            symbol.fill(
                LinearGradient(colors: accented ? [p.accent, p.button] : [.white, Color(hex: 0xBBB2D1)], startPoint: .top, endPoint: .bottom),
                style: FillStyle(eoFill: true)
            )
            .frame(width: 21, height: 21)
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

/// Silhouettes originales des illustrations de MacTendly, dessinées sur une grille de 24 points.
private struct ModuleGlyph: Shape {
    let section: AppSection

    func path(in rect: CGRect) -> Path {
        var path = Path()
        func polygon(_ points: [(CGFloat, CGFloat)]) {
            guard let first = points.first else { return }
            path.move(to: CGPoint(x: first.0, y: first.1))
            for (x, y) in points.dropFirst() { path.addLine(to: CGPoint(x: x, y: y)) }
            path.closeSubpath()
        }
        func round(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) {
            path.addRoundedRect(in: CGRect(x: x, y: y, width: width, height: height), cornerSize: CGSize(width: radius, height: radius))
        }
        func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            path.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }

        switch section {
        case .smartScan:
            round(4, 3, 16, 13, 2)
            round(6, 5, 12, 9, 0.8)
            polygon([(4, 17), (20, 17), (23, 21), (1, 21)])
            polygon([(12, 6), (13.2, 8.7), (16, 10), (13.2, 11), (12, 13.2), (10.8, 11), (8, 10), (10.8, 8.7)])
        case .cleanup:
            polygon([(14, 2), (17, 1), (19, 3), (16, 10), (12, 9)])
            polygon([(9, 10), (16, 11), (17, 15), (21, 21), (17, 22), (14, 21), (11, 23), (7, 22), (3, 20), (7, 15)])
            circle(6, 6, 2.4)
            circle(21, 9, 1.7)
        case .protection:
            path.move(to: CGPoint(x: 12, y: 1.5))
            path.addQuadCurve(to: CGPoint(x: 22, y: 5.5), control: CGPoint(x: 17, y: 5))
            path.addQuadCurve(to: CGPoint(x: 12, y: 23), control: CGPoint(x: 23, y: 18))
            path.addQuadCurve(to: CGPoint(x: 2, y: 5.5), control: CGPoint(x: 1, y: 18))
            path.addQuadCurve(to: CGPoint(x: 12, y: 1.5), control: CGPoint(x: 7, y: 5))
            path.closeSubpath()
            polygon([(12, 6), (15, 8), (15, 11), (13.5, 12.5), (15, 17.5), (9, 17.5), (10.5, 12.5), (9, 11), (9, 8)])
        case .performance:
            circle(12, 12, 10.5)
            path.move(to: CGPoint(x: 4, y: 13))
            path.addQuadCurve(to: CGPoint(x: 16.8, y: 5.3), control: CGPoint(x: 3.8, y: 1))
            path.addLine(to: CGPoint(x: 15.6, y: 6.7))
            path.addQuadCurve(to: CGPoint(x: 5.6, y: 13), control: CGPoint(x: 5.5, y: 3))
            path.closeSubpath()
            polygon([(11, 12), (18.5, 6.3), (14, 14), (11.5, 15), (10, 13.6)])
        case .applications:
            round(7.5, 2, 9, 9, 2)
            round(1.5, 12, 10, 10, 2)
            round(12.5, 12, 10, 10, 2)
            round(9, 3.6, 5.8, 1.1, 0.55)
        case .myFiles:
            polygon([(3, 2), (12, 2), (17, 7), (17, 8.2), (12, 8.2), (12, 5), (5, 5), (5, 20), (3, 20)])
            round(6, 6, 5, 14, 1)
            circle(16.1, 13.5, 4.9)
            circle(16.1, 13.5, 2.9)
            polygon([(17.8, 18.3), (20, 16.8), (23.3, 20.2), (21.5, 22)])
        case .storageMap:
            circle(12, 11, 7.3)
            let ring = CGAffineTransform(rotationAngle: -.pi / 7).concatenating(CGAffineTransform(translationX: 12, y: 13))
            path.addPath(Path(ellipseIn: CGRect(x: -11.8, y: -4.7, width: 23.6, height: 9.4)), transform: ring)
            path.addPath(Path(ellipseIn: CGRect(x: -9.8, y: -2.7, width: 19.6, height: 5.4)), transform: ring)
        case .cloud:
            path.move(to: CGPoint(x: 6, y: 18))
            path.addCurve(to: CGPoint(x: 5.6, y: 8), control1: CGPoint(x: -0.5, y: 18), control2: CGPoint(x: -0.5, y: 9))
            path.addCurve(to: CGPoint(x: 18, y: 7.7), control1: CGPoint(x: 5.9, y: 0), control2: CGPoint(x: 17, y: 0))
            path.addCurve(to: CGPoint(x: 18.5, y: 18), control1: CGPoint(x: 25.7, y: 9), control2: CGPoint(x: 24.7, y: 18))
            path.closeSubpath()
            polygon([(10.5, 8), (13.5, 8), (13.5, 12.5), (16.5, 12.5), (12, 16.8), (7.5, 12.5), (10.5, 12.5)])
        case .tools:
            polygon([(2, 8), (1, 4), (5, 7), (8, 5), (5, 1), (10, 2), (12, 6), (11, 9), (21, 18), (22, 21), (19, 23), (16, 22), (7, 11), (4, 11)])
            circle(19, 20, 1)
            polygon([(14, 9), (17, 5), (18, 3), (21, 1), (23, 3), (21, 6), (19, 7), (15.5, 10.5)])
            polygon([(3, 17), (8, 12), (12, 16), (7, 21), (4, 22), (2, 20)])
        case .activity:
            round(1.5, 15, 4.5, 7, 1.1)
            round(7, 12, 4.5, 10, 1.1)
            round(12.5, 9, 4.5, 13, 1.1)
            round(18, 6, 4.5, 16, 1.1)
            circle(20.3, 2.7, 2)
        }
        return path.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24).concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY)))
    }
}
