import Foundation
import Testing
@testable import MacTendlyKit

struct FinderScanTargetTests {
    @Test func acceptsOneExplicitFolderAndKeepsTheScanScoped() throws {
        let s = try Sandbox()
        let folder = try s.dir("incoming")
        try s.file("incoming/example.bin", bytes: 1_500_000)
        try s.file("incoming/private/keep.bin", bytes: 1_500_000)
        try s.file("outside.txt", bytes: 1_500_000)
        let ignored = folder + "/private"
        let target = try #require(FinderScanTarget.folder(from: [URL(fileURLWithPath: folder)], exclusions: [ignored]))
        let result = StorageScanner(skipped: [ignored]).scan(target)
        #expect(target == folder)
        #expect(result.root.children.map(\.name) == ["example.bin"])
    }

    @Test func rejectsFilesAliasesAndExcludedFolders() throws {
        let s = try Sandbox()
        let folder = URL(fileURLWithPath: try s.dir("ignored/subfolder"))
        let link = URL(fileURLWithPath: s.root + "/alias")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: folder.path)
        let file = URL(fileURLWithPath: try s.file("other.txt"))
        #expect(FinderScanTarget.folder(from: [folder], exclusions: [s.root + "/ignored"]) == nil)
        #expect(FinderScanTarget.folder(from: [link], exclusions: []) == nil)
        #expect(FinderScanTarget.folder(from: [folder, folder], exclusions: []) == nil)
        #expect(FinderScanTarget.folder(from: [file], exclusions: []) == nil)
    }

    @Test func acceptsUsualFoldersBecauseTheScanOnlyReads() {
        #expect(FinderScanTarget.folder(from: [URL(fileURLWithPath: "/Applications")], exclusions: []) == "/Applications")
        #expect(FinderScanTarget.folder(from: [URL(fileURLWithPath: "/")], exclusions: []) == nil)
    }
}
