import Foundation
import Testing
@testable import MacTendlyKit

struct StorageBubblesTests {
    @Test func placesFileBubblesWithoutOverlapAndFitsTheViewport() throws {
        let s = try Sandbox()
        try s.file("documents/large.bin", bytes: 6_000_000)
        try s.file("media/medium.bin", bytes: 2_500_000)
        try s.file("archive.bin", bytes: 1_500_000)
        for index in 0..<18 { try s.file("folder-\(index)/small.txt", bytes: 1024) }
        try s.file("small.txt", bytes: 650)
        let root = StorageScanner().scan(s.root).root
        let layout = StorageBubbles(node: root)
        let bounds = CGRect(x: 8, y: 8, width: 354, height: 224)
        #expect(layout.bubbles.count == 17)
        #expect(layout.groupedNodeIDs.count == root.children.count - 16)
        #expect(layout.bubbles.reduce(0) { $0 + $1.bytes } == root.children.reduce(root.otherSize) { $0 + $1.size })
        let frames = layout.bubbles.map { layout.fittedFrame(for: $0, in: CGSize(width: 370, height: 240), padding: 8) }
        let cover = bounds.insetBy(dx: -0.01, dy: -0.01)
        for (index, rect) in frames.enumerated() {
            #expect(cover.contains(rect))
            for other in frames.dropFirst(index + 1) {
                #expect(hypot(rect.midX - other.midX, rect.midY - other.midY) >= (rect.width + other.width) / 2)
            }
        }
        let large = try #require(layout.bubbles.first { $0.node?.name == "documents" })
        let medium = try #require(layout.bubbles.first { $0.node?.name == "media" })
        #expect(large.frame.width > medium.frame.width)
        #expect(large.node?.parent === root)
        #expect(layout.bubbles.map(\.frame) == StorageBubbles(node: root).bubbles.map(\.frame))
    }

    @Test func keepsTheGroupCompactInsteadOfAStrip() throws {
        let s = try Sandbox()
        for (i, size) in [8_590_000, 8_560_000, 4_520_000, 4_500_000, 1_980_000, 1_900_000].enumerated() { try s.file("d\(i)/f.bin", bytes: size) }
        let bounds = StorageBubbles(node: StorageScanner().scan(s.root).root).bounds
        #expect(max(bounds.width, bounds.height) / min(bounds.width, bounds.height) < 1.4)
    }

    @Test func handlesEmptyAndNewlyEnteredFolders() throws {
        let s = try Sandbox()
        let empty = try s.dir("empty")
        #expect(StorageBubbles(node: StorageScanner().scan(empty).root).bubbles.isEmpty)
        try s.file("child/inside.bin", bytes: 1_500_000)
        let root = StorageScanner().scan(s.root).root
        let folder = try #require(StorageBubbles(node: root).bubbles.first { $0.node?.isDirectory == true }?.node)
        #expect(StorageBubbles(node: folder).bubbles.map { $0.node?.name } == ["inside.bin"])
    }
}
