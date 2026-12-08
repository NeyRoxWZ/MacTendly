import Foundation
import Testing
@testable import MacTendlyKit

struct DeletedUserArchivesTests {
    @Test func listsOnlyDiskImagesAndReadsTheirAllocatedSize() throws {
        let s = try Sandbox()
        let folder = try s.dir("Deleted Users")
        let image = try s.file("Deleted Users/alex.DMG", bytes: 12_345)
        try s.file("Deleted Users/note.txt")
        try s.dir("Deleted Users/missing.dmg")
        try s.file("Deleted Users/.hidden.dmg")
        try FileManager.default.createSymbolicLink(atPath: folder + "/alias.dmg", withDestinationPath: image)
        let results = try DeletedUserArchives(directory: URL(fileURLWithPath: folder)).scan()
        #expect(results.map(\.id) == [image])
        #expect(results.first?.allocatedBytes == FileInspector.allocatedSize(ofSingle: image))
        #expect(s.exists(image))
    }

    @Test func absentFolderIsEmptyAndAliasIsRejected() throws {
        let s = try Sandbox()
        let absent = URL(fileURLWithPath: s.root + "/absent")
        #expect(try DeletedUserArchives(directory: absent).scan().isEmpty)
        let real = try s.dir("real")
        let alias = URL(fileURLWithPath: s.root + "/alias")
        try FileManager.default.createSymbolicLink(atPath: alias.path, withDestinationPath: real)
        #expect(throws: FileSafetyError.notCanonical) { try DeletedUserArchives(directory: alias).scan() }
    }
}
