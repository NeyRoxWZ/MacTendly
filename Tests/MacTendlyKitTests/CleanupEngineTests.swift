import Foundation
import Testing
@testable import MacTendlyKit

@Suite("CleanupEngine")
struct CleanupEngineTests {
    private func engine(_ s: Sandbox) throws -> CleanupEngine {
        let home = s.root + "/home"
        // Sans les règles système : leurs chemins absolus sortiraient du bac à sable.
        let kb = KnowledgeBase(rules: try KnowledgeBase.bundled().rules.filter { $0.paths.allSatisfy { $0.hasPrefix("~/") } })
        return CleanupEngine(knowledgeBase: kb, scanner: RuleScanner(home: home),
                             safety: FileSafety(denyList: DenyList(home: home)) { _ in throw CocoaError(.featureUnsupported) })
    }

    @Test func scansCategoriesAndNeverCountsTwice() throws {
        let s = try Sandbox()
        try s.file("home/Library/Caches/com.spotify.client/a.bin", bytes: 20_000)
        try s.file("home/Library/Caches/com.openai.chat/b.bin", bytes: 20_000)
        try s.file("home/.npm/_cacache/c.bin", bytes: 20_000)
        let scan = try engine(s).scan()
        #expect(scan.items(in: .systemJunk).map(\.finding.url.lastPathComponent) == ["com.spotify.client"])
        #expect(scan.items(in: .aiJunk).map(\.finding.url.lastPathComponent) == ["com.openai.chat"])
        #expect(scan.items(in: .devJunk).map(\.finding.url.lastPathComponent) == ["_cacache"])
        #expect(Set(scan.items.map(\.id)).count == scan.items.count)
    }

    @Test func skipsItemsOfRunningApps() throws {
        let s = try Sandbox()
        try s.file("home/Library/Caches/com.spotify.client/a.bin", bytes: 20_000)
        try s.file("home/Library/Caches/com.figma.Desktop/b.bin", bytes: 20_000)
        let e = try engine(s)
        let scan = e.scan(categories: [.systemJunk])
        let (report, skipped) = e.execute(scan.items, runningBundleIDs: ["com.figma.Desktop"])
        #expect(skipped.map(\.bundleID) == ["com.figma.Desktop"])
        #expect(report.deleted.count == 1)
        #expect(s.exists(s.root + "/home/Library/Caches/com.figma.Desktop/b.bin"))
    }

    @Test func systemRulesNeverRunWithoutAdmin() throws {
        let s = try Sandbox()
        let path = try s.file("system/app/a.bin")
        let rule = try #require(try KnowledgeBase.bundled().rule("system.logs"))
        #expect(rule.requiresAdmin && !rule.preselect)
        let item = CleanupItem(finding: try s.finding(path, root: s.root), rule: rule, bundleID: nil)
        #expect(try engine(s).execute([item], runningBundleIDs: []).report.deleted.isEmpty)
        #expect(s.exists(path))
    }

    @Test func bundleIDDetection() {
        #expect(CleanupEngine.bundleID(in: "/Users/x/Library/Caches/com.spotify.client") == "com.spotify.client")
        #expect(CleanupEngine.bundleID(in: "/Users/x/Library/Logs/Zed") == nil)
    }

    @Test func activityLogRoundTrip() throws {
        let s = try Sandbox()
        let log = ActivityLog(url: URL(fileURLWithPath: s.root + "/log/activity.jsonl"))
        var report = OperationReport()
        report.freedBytes = 1234
        try log.append(ActivityEntry(module: "cleanup", report: report))
        try log.append(ActivityEntry(module: "cleanup", report: report, skipped: 2))
        let entries = log.entries()
        #expect(entries.count == 2)
        #expect(entries.first?.skippedCount == 2, "le plus récent d'abord")
        try log.clear()
        #expect(log.entries().isEmpty)
    }
}

/// Analyse réelle du dossier personnel, en LECTURE SEULE (rien n'est supprimé).
/// Lancée seulement à la demande : MT_REAL_SCAN=1 swift test --filter realHomeScan
@Suite("RealScan", .enabled(if: ProcessInfo.processInfo.environment["MT_REAL_SCAN"] == "1"))
struct RealScanTests {
    @Test func realHomeScan() throws {
        let engine = CleanupEngine(knowledgeBase: try KnowledgeBase.bundled())
        let start = Date()
        let scan = engine.scan()
        let fmt = ByteCountFormatter()
        print("RÉEL durée=\(String(format: "%.1f", Date().timeIntervalSince(start)))s éléments=\(scan.items.count) total=\(fmt.string(fromByteCount: scan.totalBytes)) inaccessibles=\(scan.inaccessible.count)")
        for c in CleanupCategory.allCases {
            print("RÉEL \(c.rawValue): \(fmt.string(fromByteCount: scan.bytes(in: c))) (\(scan.items(in: c).count))")
        }
        for item in scan.items.sorted(by: { $0.finding.allocatedBytes > $1.finding.allocatedBytes }).prefix(12) {
            print("RÉEL   \(fmt.string(fromByteCount: item.finding.allocatedBytes)) \(item.rule.id) \(item.finding.url.path) présélection=\(item.finding.preselected)")
        }
    }
}

/// Suppression réelle dans le vrai dossier personnel, limitée à un dossier factice créé par le test.
/// MT_REAL_SCAN=1 swift test --filter realHomeDeletion
@Suite("RealDeletion", .enabled(if: ProcessInfo.processInfo.environment["MT_REAL_SCAN"] == "1"))
struct RealDeletionTests {
    @Test func realHomeDeletionOfOwnDummyCache() throws {
        let dir = NSHomeDirectory() + "/Library/Caches/app.mactendly.selftest"
        try FileManager.default.createDirectory(atPath: dir + "/sub", withIntermediateDirectories: true)
        try Data(repeating: 1, count: 100_000).write(to: URL(fileURLWithPath: dir + "/sub/dummy.bin"))
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let base = try #require(try KnowledgeBase.bundled().rule("user.caches"))
        let rule = try JSONDecoder().decode(Rule.self, from: JSONSerialization.data(withJSONObject:
            (try JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as! [String: Any])
                .merging(["paths": ["~/Library/Caches/app.mactendly.selftest"], "exclude": []]) { $1 }))
        let findings = RuleScanner().scan(rule).findings
        #expect(findings.count == 1)
        let report = FileSafety().execute(findings, policy: .automatic)
        #expect(report.failures.isEmpty, "\(report.failures.map(\.reason))")
        #expect(report.freedBytes >= 100_000)
        #expect(FileManager.default.fileExists(atPath: dir), "dossier conservé")
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir).isEmpty, "contenu supprimé")
    }
}
