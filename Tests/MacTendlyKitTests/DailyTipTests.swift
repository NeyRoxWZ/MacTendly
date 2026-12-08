import Foundation
import Testing
@testable import MacTendlyKit

struct DailyTipTests {
    @Test func changesEveryDayAndSkipsWhatIsAlreadyDone() {
        let start = Date(timeIntervalSince1970: 1_796_000_000)
        let days = (0..<12).map { start.addingTimeInterval(Double($0) * 86_400) }
        let tips = days.map { DailyTip.pick(date: $0, calendar: Calendar(identifier: .gregorian), antivirusInstalled: true, lastScan: $0) }
        #expect(zip(tips, tips.dropFirst()).allSatisfy { $0 != $1 })
        #expect(!tips.contains(.antivirus) && !tips.contains(.smartScan))
        let fresh = days.map { DailyTip.pick(date: $0, calendar: Calendar(identifier: .gregorian), antivirusInstalled: false, lastScan: nil) }
        #expect(Set(fresh) == Set(DailyTip.allCases))
    }
}
