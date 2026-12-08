import Foundation
import Testing
@testable import MacTendlyKit

@Suite("Performance")
struct PerformanceTests {
    private func agent(_ dir: String, _ label: String, _ program: String) {
        (["Label": label, "ProgramArguments": [program], "RunAtLoad": true] as NSDictionary).write(toFile: dir + "/\(label).plist", atomically: true)
    }

    @Test func adminRefusesAnythingOutsideItsRules() throws {
        let s = try Sandbox()
        let precious = try s.file("precious.txt")
        var request = AdminRequest()
        request.remove = [precious, "/etc/hosts", "/Library/Caches"]
        let r = AdminService(uid: 501, knowledgeBase: try .bundled()) { _, _ in 0 }.perform(request)
        #expect(r.report.deleted.isEmpty && s.exists(precious), "un chemin demandé n'est qu'un filtre, jamais une cible")
        #expect(AdminService.main(Data("{}".utf8).base64EncodedString()) == nil, "refus hors administrateur")
    }

    @Test func adminRunsOnlyFixedCommandsAndReportsFailures() throws {
        var calls: [String] = []
        var request = AdminRequest()
        request.tasks = [.flushDNS, .repairHomePermissions]
        let r = AdminService(uid: 501, knowledgeBase: KnowledgeBase(rules: [])) { calls.append(([$0] + $1).joined(separator: " ")); return $0.hasSuffix("diskutil") ? 1 : 0 }.perform(request)
        #expect(calls == ["/usr/bin/dscacheutil -flushcache", "/usr/bin/killall -HUP mDNSResponder", "/usr/sbin/diskutil resetUserPermissions / 501"])
        #expect(r.failedTasks == [.repairHomePermissions])
    }

    @Test func daemonsMustExistAndNeverBeApple() throws {
        let s = try Sandbox()
        agent(s.root, "com.acme.daemon", "/usr/bin/true")
        agent(s.root, "com.apple.vital", "/usr/bin/true")
        var calls: [[String]] = []
        var request = AdminRequest()
        request.daemons = ["com.acme.daemon": false, "com.apple.vital": false, "x; rm -rf /": false]
        let r = AdminService(uid: 501, knowledgeBase: KnowledgeBase(rules: []), daemonDir: s.root) { calls.append($1); return 0 }.perform(request)
        #expect(Set(r.failedDaemons) == ["com.apple.vital", "x; rm -rf /"])
        #expect(calls == [["disable", "system/com.acme.daemon"], ["bootout", "system/com.acme.daemon"]])
    }

    @Test func startupItemsDetectOrphansAndState() throws {
        let s = try Sandbox()
        agent(s.root, "com.acme.gone", "/Applications/Gone.app/Contents/MacOS/Gone")
        agent(s.root, "com.acme.here", "/usr/bin/true")
        let items = StartupItems.read(dir: s.root, scope: .user)
        #expect(items.filter(\.isOrphan).map(\.label) == ["com.acme.gone"])
        #expect(items.first(where: \.isOrphan)?.appPath == "/Applications/Gone.app")
        #expect(StartupItems.disabled("\t\t\"a.b\" => disabled\n\t\t\"c.d\" => enabled\n") == ["a.b"])
    }

    @Test func diagnosisNeedsLastingEvidence() {
        func samples(_ cpu: [Double]) -> [PerformanceSample] { cpu.map { var s = PerformanceSample(); s.processes = ["Rendu": $0]; return s } }
        #expect(Diagnosis.analyze(samples([5, 5, 300, 5, 5]), free: 100, total: 200).contains { if case .busyProcess = $0 { true } else { false } } == false, "un pic isolé n'est pas une cause")
        #expect(Diagnosis.analyze(samples([100, 100, 100, 100]), free: 500_000_000_000, total: 1_000_000_000_000) == [.busyProcess(name: "Rendu", percent: 100)])
        #expect(Diagnosis.analyze(samples([0, 0, 0]), free: 5_000_000_000, total: 500_000_000_000) == [.diskFull(free: 5_000_000_000)])
    }

    @Test func crashesAreGroupedByApp() throws {
        let s = try Sandbox()
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss.SS Z"
        for (i, (name, type)) in [("Acme", "309"), ("Acme", "309"), ("Acme", "298"), ("Autre", "309")].enumerated() {
            let head = "{\"app_name\":\"\(name)\",\"timestamp\":\"\(fmt.string(from: Date()))\",\"bug_type\":\"\(type)\"}\n{}"
            try Data(head.utf8).write(to: URL(fileURLWithPath: s.root + "/\(i).ips"))
        }
        #expect(CrashSummary.recent(in: s.root).map { "\($0.name)\($0.count)" } == ["Acme2", "Autre1"])
    }

    @Test func liveSampleIsPlausible() {
        let s = PerformanceSample.now()
        #expect(s.processes.count > 20 && s.diskBytes > 0 && [1, 2, 4].contains(s.memoryPressure))
    }
}

/// MT_REAL_SCAN=1 swift test --filter realAgentToggle — agent factice, dans un dossier temporaire.
@Suite("RealAgent", .enabled(if: ProcessInfo.processInfo.environment["MT_REAL_SCAN"] == "1"))
struct RealAgentTests {
    @Test func realAgentToggle() throws {
        let s = try Sandbox()
        let label = "app.mactendly.selftest", target = "gui/\(getuid())/\(label)"
        (["Label": label, "ProgramArguments": ["/bin/sleep", "60"], "RunAtLoad": true] as NSDictionary).write(toFile: s.root + "/a.plist", atomically: true)
        let item = try #require(StartupItems.read(dir: s.root, scope: .user).first)
        func loaded() -> Bool { Tool.run("/bin/launchctl", ["print", target]).status == 0 }
        func off() -> Bool { StartupItems.disabled(Tool.run("/bin/launchctl", ["print-disabled", "gui/\(getuid())"]).output).contains(label) }
        defer { _ = Tool.run("/bin/launchctl", ["bootout", target]) }
        #expect(StartupItems.set(item, enabled: true) && loaded() && !off())
        #expect(StartupItems.set(item, enabled: false) && off())
        #expect(StartupItems.set(item, enabled: true) && !off(), "réversible")
    }
}

@Suite("AdminClient")
struct AdminClientTests {
    @Test func promptScriptCompilesAndQuotesArguments() throws {
        let s = try Sandbox()
        #expect(Tool.run("/usr/bin/osacompile", ["-o", s.root + "/a.scpt", "-e", AdminClient.script]).status == 0)
        // Même construction, sans droits administrateur : un chemin piégé reste un simple argument.
        let plain = AdminClient.script.replacingOccurrences(of: " with prompt (item 3 of argv) with administrator privileges", with: "")
        #expect(plain != AdminClient.script)
        let evil = "a'; touch \(s.root)/pwned; '"
        #expect(Tool.run("/usr/bin/osascript", ["-e", plain, "/bin/echo", evil, ""]).output.contains(evil))
        #expect(!s.exists(s.root + "/pwned"))
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: builtApp))) func builtAppSignatureIsAccepted() {
        #expect(UpdateInstaller.signingInfo(URL(fileURLWithPath: builtApp)) != nil)
    }
}

private let builtApp = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path + "/build/MacTendly.app"
