import Darwin
import Foundation
import Testing
@testable import MacTendlyKit

struct ExternalVolumeTests {
    @Test func alertsOnlyForBrowsableExternalLocalDisks() {
        #expect(ExternalVolume.eligible(local: true, internalDrive: false, browsable: true, deviceProtocol: "USB"))
        #expect(!ExternalVolume.eligible(local: true, internalDrive: false, browsable: true, deviceProtocol: "Disk Image"))
        #expect(!ExternalVolume.eligible(local: false, internalDrive: false, browsable: true, deviceProtocol: "USB"))
        #expect(!ExternalVolume.eligible(local: true, internalDrive: true, browsable: true, deviceProtocol: "SATA"))
        #expect(!ExternalVolume.eligible(local: true, internalDrive: false, browsable: false, deviceProtocol: "USB"))
    }

    @Test func cleanupProposalOnlyInspectsSelectedDrivesTrash() throws {
        let s = try Sandbox()
        let volume = URL(fileURLWithPath: s.root + "/fake/Key [a]")
        let chosen = try s.file("fake/Key [a]/.Trashes/\(getuid())/item.txt")
        try s.file("fake/Other/.Trashes/\(getuid())/other.txt")
        try s.file("fake/Key [a]/keep.txt")
        try s.file("fake/Key [a]/.Trashes/\(getuid())/.DS_Store")
        let engine = CleanupEngine(knowledgeBase: try .bundled())
        let scan = engine.scan(categories: [.trashBins], externalTrashOn: volume)
        #expect(scan.items.map(\.id) == [chosen])
        #expect(scan.items.first?.finding.preselected == false)
        #expect(s.exists(chosen))
        let second = try s.dir("fake/Link/.Trashes")
        try FileManager.default.createSymbolicLink(atPath: second + "/\(getuid())",
                                                  withDestinationPath: volume.path + "/.Trashes/\(getuid())")
        #expect(engine.scan(categories: [.trashBins], externalTrashOn: URL(fileURLWithPath: s.root + "/fake/Link")).items.isEmpty)
    }
}
