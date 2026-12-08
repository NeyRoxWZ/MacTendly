import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// Couleurs d'un module : fond (du haut vers le bas), accent clair lisible dessus, bouton principal.
struct Palette {
    let top: Color, bottom: Color, accent: Color, button: Color
    /// Seconde teinte, qui réchauffe un coin du fond.
    let glow: Color

    func blended(toward target: Palette, fraction: Double) -> Palette {
        guard fraction > 0 else { return self }
        guard fraction < 1 else { return target }
        return Palette(
            top: top.mix(target.top, fraction), bottom: bottom.mix(target.bottom, fraction),
            accent: accent.mix(target.accent, fraction), button: button.mix(target.button, fraction),
            glow: glow.mix(target.glow, fraction)
        )
    }
}

extension AppSection {
    var palette: Palette {
        func p(_ top: UInt32, _ bottom: UInt32, _ accent: UInt32, _ button: UInt32, _ glow: UInt32) -> Palette {
            Palette(top: Color(hex: top), bottom: Color(hex: bottom), accent: Color(hex: accent), button: Color(hex: button), glow: Color(hex: glow))
        }
        return switch self {
        case .smartScan: p(0x008A5E, 0x00261B, 0x6FF5C1, 0x00C088, 0x007CB0)
        case .cleanup: p(0x0084A3, 0x002533, 0x7CEBFF, 0x00AFD6, 0x2E5BE0)
        case .protection: p(0x6424C4, 0x190542, 0xD0B2FF, 0x9A40FF, 0xC42A9C)
        case .performance: p(0xC45400, 0x401200, 0xFFD08A, 0xFF8A00, 0xD42A1E)
        case .applications: p(0x0F4FE0, 0x02124C, 0xA3CAFF, 0x1F7BFF, 0x6E2AE0)
        case .myFiles: p(0xCC2E48, 0x42041C, 0xFFC4BB, 0xFF4F57, 0xE8701E)
        case .storageMap: p(0x3F38C4, 0x0D0842, 0xBBC1FF, 0x655CFF, 0x9A2AD4)
        case .cloud: p(0x0074CC, 0x001F46, 0xAEE3FF, 0x0A9CFF, 0x00ACA0)
        case .tools: p(0x8A2199, 0x270536, 0xF4BAFF, 0xCF3BE6, 0xD6286A)
        case .activity: p(0x007A80, 0x00262E, 0xB4F5D2, 0x00B8A9, 0x2E9E48)
        }
    }

    /// Illustration du module au repos.
    @MainActor var art: Image { Art.shared.image(rawValue) }
}

/// Illustrations décodées une seule fois, à la taille utile.
@MainActor
final class Art {
    static let shared = Art()
    private var cache: [String: CGImage] = [:]

    func image(_ name: String) -> Image {
        if cache[name] == nil { cache.merge(Self.load(name)) { old, _ in old } }
        return cache[name].map { Image(decorative: $0, scale: 2) } ?? Image(systemName: "square.dashed")
    }

    /// À l'ouverture, hors du fil principal : le premier changement de page est aussi fluide que les suivants.
    func preload() async {
        for s in AppSection.allCases where cache[s.rawValue] == nil {
            let name = s.rawValue
            cache.merge(await Task.detached(priority: .userInitiated) { Self.load(name) }.value) { old, _ in old }
        }
    }

    private nonisolated static func load(_ name: String) -> [String: CGImage] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "heic", subdirectory: "Art"), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 720, kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return [:] }
        let size = 720
        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return [:] }
        context.interpolationQuality = .high
        context.draw(image, in: rect)
        return context.makeImage().map { [name: $0] } ?? [:]
    }
}

/// Fond de la fenêtre : couleur du module, éclairée derrière l'objet.
struct ModuleBackground: View {
    let palette: Palette

    init(section: AppSection) { self.init(palette: section.palette) }
    init(palette: Palette) { self.palette = palette }

    var body: some View {
        let p = palette
        ZStack {
            LinearGradient(colors: [p.top, p.bottom], startPoint: .topTrailing, endPoint: .bottomLeading)
            RadialGradient(colors: [p.glow.opacity(0.75), p.glow.opacity(0)], center: UnitPoint(x: 0.95, y: 0.12), startRadius: 0, endRadius: 560)
            RadialGradient(colors: [p.button.opacity(0.5), p.button.opacity(0)], center: UnitPoint(x: 0.4, y: 0.45), startRadius: 0, endRadius: 480)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Symbole blanc dans une pastille de la couleur du module.
struct GlyphBadge: View {
    let symbol: String
    var size: CGFloat = 30

    var body: some View {
        let p = (AppState.shared.section ?? .smartScan).palette, shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        Image(systemName: symbol).font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [p.button.mix(.white, 0.25), p.top], startPoint: .top, endPoint: .bottom), in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.35)))
            .accessibilityHidden(true)
    }
}
