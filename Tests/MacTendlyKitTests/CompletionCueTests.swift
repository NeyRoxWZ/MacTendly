import Foundation
import Testing
@testable import MacTendlyKit

struct CompletionCueTests {
    @Test func soundsAreDistinctAndSilencedWhenDisabledOrInterrupted() throws {
        let s = try Sandbox()
        let root = URL(fileURLWithPath: try s.dir("Sounds"))
        let tink = try s.file("Sounds/Tink.aiff")
        #expect(CompletionCue.scan.soundURL(enabled: false, completed: true, directory: root) == nil)
        #expect(CompletionCue.scan.soundURL(enabled: true, completed: false, directory: root) == nil)
        #expect(CompletionCue.cleanup.soundURL(enabled: true, completed: true, directory: root) == nil)
        let pop = try s.file("Sounds/Pop.aiff")
        #expect(CompletionCue.scan.soundURL(enabled: true, completed: true, directory: root)?.path == tink)
        #expect(CompletionCue.cleanup.soundURL(enabled: true, completed: true, directory: root)?.path == pop)
    }
}
