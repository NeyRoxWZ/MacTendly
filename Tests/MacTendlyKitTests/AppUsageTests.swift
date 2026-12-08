import Foundation
import Testing
@testable import MacTendlyKit

struct AppUsageTests {
    @Test func helpersCountWithTheirApp() {
        #expect(AppUsage.outerApp("/Applications/X.app/Contents/Frameworks/Aide.app/Contents/MacOS/Aide") == "/Applications/X.app")
        #expect(AppUsage.outerApp("/usr/bin/ssh") == nil)
    }

    @Test func speedUsesNeedBothDirections() {
        #expect(SpeedTest(download: 600e6, upload: 100e6).uses.count == SpeedTest.Use.allCases.count)
        #expect(SpeedTest(download: 600e6, upload: 1e6).uses.contains(.videoCalls) == false)
        #expect(SpeedTest(download: 60_000, upload: 60_000).uses == [.messaging])
    }

    @Test func networkCountersSurviveTheirReset() {
        #expect(NetworkCounters.delta(500, 200) == 300)
        #expect(NetworkCounters.delta(100, (1 << 32) - 50) == 150)
        #expect(NetworkCounters.delta(100, 5_000) == 0)
    }

    @Test func splitsUserAndSystemTime() {
        let old = CPUTicks(cores: [(0, 0)], user: 100, system: 50, total: 1000)
        let new = CPUTicks(cores: [(0, 0)], user: 120, system: 60, total: 1100)
        let s = new.split(since: old)
        #expect(abs(s.user - 0.2) < 1e-9 && abs(s.system - 0.1) < 1e-9)
        #expect(old.split(since: new) == (0, 0))
    }
}
