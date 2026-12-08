import Foundation
import Testing
@testable import MacTendlyKit

struct BrokenPreferencesTests {
    @Test func onlyOffersMalformedThirdPartyPreferences() throws {
        let s = try Sandbox()
        let root = try s.dir("home/Library/Preferences")
        let bad = try s.file("home/Library/Preferences/org.example.bad.plist")
        let empty = try s.file("home/Library/Preferences/org.example.empty.plist", bytes: 0)
        try s.file("home/Library/Preferences/com.apple.finder.plist")
        try s.file("home/Library/Preferences/group.com.apple.example.plist")
        try s.file("home/Library/Preferences/.GlobalPreferences.plist")
        try s.file("home/Library/Preferences/org.example.data.txt")
        let good = try s.file("home/Library/Preferences/org.example.good.plist", bytes: 0)
        let plist = try PropertyListSerialization.data(fromPropertyList: ["enabled": true], format: .binary, options: 0)
        try plist.write(to: URL(fileURLWithPath: good))
        try FileManager.default.createSymbolicLink(atPath: root + "/org.example.alias.plist", withDestinationPath: bad)
        let items = BrokenPreferences(directory: URL(fileURLWithPath: root)).scan()
        #expect(Set(items.map(\.id)) == [bad, empty])
        #expect(items.allSatisfy { !$0.preselected && $0.mode == .trash })
    }

    @Test func rereadsBeforeMovingOnlyUnchangedSelectionToFakeTrash() throws {
        let s = try Sandbox()
        let root = try s.dir("Preferences")
        let chosen = try s.file("Preferences/org.example.chosen.plist")
        let repaired = try s.file("Preferences/org.example.repaired.plist")
        let untouched = try s.file("Preferences/org.example.untouched.plist")
        let bin = try s.dir("fake-trash")
        let scanner = BrokenPreferences(directory: URL(fileURLWithPath: root))
        let items = scanner.scan()
        let plist = try PropertyListSerialization.data(fromPropertyList: [:] as [String: String], format: .xml, options: 0)
        try plist.write(to: URL(fileURLWithPath: repaired))
        let safety = FileSafety(trasher: { url in
            try FileManager.default.moveItem(atPath: url.path, toPath: bin + "/" + url.lastPathComponent)
        })
        let report = scanner.trash(items.filter { $0.id != untouched }, safety: safety)
        #expect(report.trashed.map(\.path) == [chosen])
        #expect(report.failures.map { $0.url.path } == [repaired])
        #expect(s.exists(bin + "/org.example.chosen.plist") && s.exists(untouched) && s.exists(repaired))
    }
}
