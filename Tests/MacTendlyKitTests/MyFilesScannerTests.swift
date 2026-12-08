import Foundation
import Testing
@testable import MacTendlyKit

@Suite("MyFilesScanner")
struct MyFilesScannerTests {
    private func write(_ s: Sandbox, _ rel: String, _ data: Data) throws -> String {
        let p = s.root + "/" + rel
        try FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try data.write(to: URL(fileURLWithPath: p))
        return p
    }

    @Test func findsTrueDuplicatesOnly() throws {
        let s = try Sandbox()
        var a = Data(repeating: 1, count: 300_000)
        _ = try write(s, "x/a.bin", a)
        _ = try write(s, "y/a-copie.bin", a)
        a[299_999] = 2 // même taille, même début, contenu différent à la fin
        _ = try write(s, "z/presque.bin", a)
        let groups = MyFilesScanner().duplicates(in: s.root)
        #expect(groups.count == 1)
        #expect(Set(groups[0].files.map(\.name)) == ["a.bin", "a-copie.bin"])
        #expect(groups[0].reclaimable >= 290_000)
    }

    @Test func hardLinksAreNotDuplicates() throws {
        let s = try Sandbox()
        let p = try write(s, "x/a.bin", Data(repeating: 3, count: 200_000))
        try FileManager.default.linkItem(atPath: p, toPath: s.root + "/y-link.bin")
        #expect(MyFilesScanner().duplicates(in: s.root).isEmpty)
    }

    @Test func apfsClonesFreeNothing() throws {
        let s = try Sandbox()
        let p = try write(s, "x/a.bin", Data(repeating: 5, count: 400_000))
        try FileManager.default.copyItem(atPath: p, toPath: s.root + "/y-clone.bin") // clone APFS
        let groups = MyFilesScanner().duplicates(in: s.root)
        #expect(groups.count == 1, "contenu identique : bien un doublon")
        #expect(groups.first?.reclaimable == 0, "mais un clone ne libère pas d'espace")
    }

    @Test func largeFilesRespectThreshold() throws {
        let s = try Sandbox()
        _ = try write(s, "big.bin", Data(repeating: 4, count: 3_000_000))
        _ = try write(s, "small.bin", Data(repeating: 4, count: 10_000))
        let files = MyFilesScanner().files(in: s.root, minSize: 1_000_000)
        #expect(files.map(\.name) == ["big.bin"])
        #expect(files.first?.finding.mode == .trash)
        #expect(files.first?.finding.preselected == false)
    }

    @Test func downloadKinds() {
        #expect(MyFilesScanner.kind("/a/b/setup.dmg") == "Installateurs")
        #expect(MyFilesScanner.kind("/a/b/x.zip") == "Archives")
        #expect(MyFilesScanner.kind("/a/b/x.crdownload") == "Téléchargements incomplets")
    }
}
