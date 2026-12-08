import Foundation
import Testing
@testable import MacTendlyKit

struct FilePreviewTests {
    @Test func acceptsRegularLocalItemsAndRejectsMissingFilesAndAliases() throws {
        let s = try Sandbox()
        let file = URL(fileURLWithPath: try s.file("sample.txt"))
        let folder = URL(fileURLWithPath: try s.dir("samples"), isDirectory: true)
        let link = URL(fileURLWithPath: s.root + "/link.txt")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: file.path)
        #expect(FilePreview.localURL(file) == file)
        #expect(FilePreview.localURL(folder) == folder)
        #expect(FilePreview.localURL(link) == nil)
        #expect(FilePreview.localURL(URL(fileURLWithPath: s.root + "/absent.txt")) == nil)
        #expect(FilePreview.localURL(try #require(URL(string: "https://example.invalid/fixture.txt"))) == nil)
    }
}
