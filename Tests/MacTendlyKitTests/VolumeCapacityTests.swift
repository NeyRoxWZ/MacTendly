import Foundation
import Testing
@testable import MacTendlyKit

struct VolumeCapacityTests {
    @Test func separatesActualFreeSpaceFromMacOSEstimate() {
        let reading = VolumeCapacity(total: 1000, free: 190, availableForImportantUsage: 255)
        #expect(reading.used == 810)
        #expect(reading.potentiallyReclaimable == 65)
        #expect(VolumeCapacity(total: 1000, free: 190, availableForImportantUsage: 185).potentiallyReclaimable == nil)
        #expect(VolumeCapacity(total: 1000, free: nil, availableForImportantUsage: 255).used == nil)
        #expect(VolumeCapacity(total: 1000, free: 190, availableForImportantUsage: nil).potentiallyReclaimable == nil)
    }

    @Test func readsFilesystemSpaceWithoutChangingFixture() throws {
        let s = try Sandbox()
        let file = try s.file("volume-check/marker", bytes: 1900)
        let contents = try Data(contentsOf: URL(fileURLWithPath: file))
        #expect(VolumeCapacity.freeSpace(at: file) != nil)
        #expect(try Data(contentsOf: URL(fileURLWithPath: file)) == contents)
    }
}
