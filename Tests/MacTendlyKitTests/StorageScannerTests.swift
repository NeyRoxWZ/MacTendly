import Foundation
import Testing
@testable import MacTendlyKit

@Suite("StorageScanner")
struct StorageScannerTests {
    @Test func sizesTreeAndAggregatesSmallFiles() throws {
        let s = try Sandbox()
        try s.file("a/big.bin", bytes: 3_000_000)
        try s.file("a/small1.txt", bytes: 1000)
        try s.file("a/small2.txt", bytes: 1000)
        try s.file("b/c/big2.bin", bytes: 2_000_000)
        let scan = StorageScanner().scan(s.root)
        let a = try #require(scan.root.children.first { $0.name == "a" })
        #expect(scan.root.children.first?.name == "a", "trié par taille décroissante")
        #expect(a.children.map(\.name) == ["big.bin"], "les petits fichiers sont agrégés")
        #expect(a.otherCount == 2)
        #expect(a.size >= 3_000_000)
        #expect(scan.root.size >= a.size + 2_000_000)
        #expect(scan.root.itemCount >= 6)
    }

    @Test func hardLinksCountedOnce() throws {
        let s = try Sandbox()
        let f = try s.file("a/big.bin", bytes: 4_000_000)
        try FileManager.default.linkItem(atPath: f, toPath: s.root + "/a/link.bin")
        let scan = StorageScanner().scan(s.root)
        #expect(scan.root.size < 8_000_000)
    }

    @Test func symlinkedDirectoryNotFollowed() throws {
        let s = try Sandbox()
        try s.file("elsewhere/huge.bin", bytes: 5_000_000)
        try s.dir("scanned")
        try FileManager.default.createSymbolicLink(atPath: s.root + "/scanned/link", withDestinationPath: s.root + "/elsewhere")
        let scan = StorageScanner().scan(s.root + "/scanned")
        #expect(scan.root.size < 1_000_000)
    }

    @Test func volumesAreListed() {
        #expect(VolumeInfo.mounted().contains { $0.path == "/" })
    }
}

/// MT_REAL_SCAN=1 swift test --filter realDiskScan — lecture seule.
@Suite("RealDisk", .enabled(if: ProcessInfo.processInfo.environment["MT_REAL_SCAN"] == "1"))
struct RealDiskTests {
    @Test func realDiskScan() {
        let start = Date()
        let scan = StorageScanner().scan("/")
        let fmt = ByteCountFormatter()
        print("DISQUE durée=\(String(format: "%.1f", Date().timeIntervalSince(start)))s total=\(fmt.string(fromByteCount: scan.root.size)) éléments=\(scan.root.itemCount) illisibles=\(scan.unreadable) iCloud=\(scan.cloudPlaceholders)")
        print("DISQUE enfants racine: \(scan.root.children.map(\.name))")
        for c in scan.root.children.prefix(8) { print("DISQUE   \(fmt.string(fromByteCount: c.size)) \(c.path) enfants=\(c.children.prefix(6).map(\.name))") }
    }
}
