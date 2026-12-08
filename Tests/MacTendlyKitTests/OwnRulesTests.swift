import Foundation
import Testing
@testable import MacTendlyKit

struct OwnRulesTests {
    private static let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("rules/macos.yara")

    /// En cas d'échec : compression_tool -encode -a lzfse -i rules/macos.yara -o Sources/MacTendlyKit/Resources/macos.yara.lzfse
    @Test func shippedRulesMatchTheirSource() throws { #expect(Antivirus.rules == (try Data(contentsOf: Self.source))) }

    @Test func ownRulesAreNotAThreatButAModifiedCopyIs() async throws {
        let s = try Sandbox()
        let own = URL(fileURLWithPath: s.root + "/in/macos.yara"), altered = URL(fileURLWithPath: s.root + "/in/b/macos.yara")
        try s.dir("in/b")
        let rules = try #require(Antivirus.rules)
        try rules.write(to: own)
        try (rules + Data("x".utf8)).write(to: altered)
        var av = Antivirus(root: URL(fileURLWithPath: try s.dir("av")))
        av.makeEngine = { FakeEngine($0) { p, _ in p + ": YARA.Test FOUND" } }
        #expect(await av.scan([s.root + "/in"]).threats.map(\.path) == [altered.path])
    }
}

struct ScanTimeEstimateTests {
    @Test func waitsForEnoughProgressThenCountsDownAndStops() {
        var e = ScanTimeEstimate()
        e.record(0.01, at: 0)
        e.record(0.02, at: 4)
        #expect(e.prediction == nil, "trop peu d'avance pour prédire")
        e.record(0.11, at: 10)
        #expect(e.prediction?.displaySeconds(at: 10) == 90)
        #expect(e.prediction?.displaySeconds(at: 19) == nil, "sans nouvelle mesure, rien n'est affiché")
        e.record(1, at: 100)
        #expect(e.prediction == nil)
    }
}
