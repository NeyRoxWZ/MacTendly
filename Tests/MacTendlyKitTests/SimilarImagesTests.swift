import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import MacTendlyKit

@Suite("SimilarImages")
struct SimilarImagesTests {
    /// Image de test : un fond, un disque, des bandes. `variant` décale légèrement le dessin.
    private func png(_ path: String, size: Int, variant: CGFloat, hue: (CGFloat, CGFloat, CGFloat), noise: Bool = false) throws {
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: hue.0, green: hue.1, blue: hue.2, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        let s = CGFloat(size)
        ctx.fillEllipse(in: CGRect(x: s * (0.2 + variant), y: s * 0.3, width: s * 0.4, height: s * 0.4))
        for i in stride(from: 0, to: size, by: size / 8) {
            ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 0.5)
            ctx.fill(CGRect(x: CGFloat(i), y: 0, width: s / 32, height: s))
        }
        if noise { // grain aléatoire : pour que le PNG dépasse 100 Ko comme une vraie photo
            for _ in 0..<(size * size / 3) {
                ctx.setFillColor(red: .random(in: 0...1), green: .random(in: 0...1), blue: .random(in: 0...1), alpha: 0.06)
                ctx.fill(CGRect(x: .random(in: 0...s), y: .random(in: 0...s), width: 1, height: 1))
            }
        }
        let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        #expect(CGImageDestinationFinalize(dest))
    }

    @Test func groupsNearImagesAndRecommendsLargest() throws {
        let s = try Sandbox()
        try png(s.root + "/a.png", size: 512, variant: 0, hue: (0.2, 0.4, 0.8), noise: true)
        try png(s.root + "/a-retouche.png", size: 768, variant: 0.02, hue: (0.2, 0.42, 0.8), noise: true)
        try png(s.root + "/autre.png", size: 512, variant: 0, hue: (0.9, 0.1, 0.1), noise: true)
        let groups = SimilarImages().find(in: s.root)
        #expect(groups.count == 1)
        #expect(Set(groups.first?.images.map(\.name) ?? []) == ["a.png", "a-retouche.png"])
        #expect(groups.first?.recommended.hasSuffix("a-retouche.png") == true, "la plus grande résolution est conseillée")
    }

    @Test func photoLibraryComparisonUsesLocalImagesAndCountsUnavailableOnes() throws {
        let s = try Sandbox()
        try png(s.root + "/one.png", size: 512, variant: 0, hue: (0.2, 0.4, 0.8))
        let source = try #require(CGImageSourceCreateWithURL(URL(fileURLWithPath: s.root + "/one.png") as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let result = try #require(PhotoLibrarySimilarImages().compare(total: 5, limit: 3, progress: { _, _ in }) { index in
            (.init(id: "fixture-\(index)", width: 512 + index, height: 512, date: nil), index == 2 ? nil : image)
        })
        #expect(result.scanned == 2 && result.unavailable == 1 && result.total == 5)
        #expect(result.groups.first?.recommended == "fixture-1")
    }
}
