import Foundation
import Testing
@testable import MacTendlyKit

@Suite("KnowledgeBase")
struct KnowledgeBaseTests {
    @Test func bundledRulesLoadAndAreConsistent() throws {
        let kb = try KnowledgeBase.bundled()
        #expect(kb.rules.count > 100, "règles manuelles + Mole")
        #expect(Set(kb.rules.map(\.id)).count == kb.rules.count, "identifiants uniques")
        for rule in kb.rules { #expect(rule.problems().isEmpty, "\(rule.problems())") }
    }

    @Test func bundledRulesNeverTargetProtectedPaths() throws {
        // Une règle qui viserait une zone protégée serait un bug : la liste de refus l'arrêterait, mais on le détecte ici.
        let deny = DenyList(home: "/Users/test")
        for rule in try KnowledgeBase.bundled().rules {
            for pattern in rule.paths {
                let probe = pattern.replacingOccurrences(of: "~", with: "/Users/test")
                    .replacingOccurrences(of: "{uid}", with: "501")
                    .replacingOccurrences(of: "*", with: "x")
                #expect(deny.refusal(forCanonicalPath: probe + (rule.keepContainer ? "/x" : ""), policy: .automatic) == nil,
                        "\(rule.id) vise \(probe)")
            }
        }
    }

    @Test func onlySafeRegenerableRulesArePreselected() throws {
        for rule in try KnowledgeBase.bundled().rules where rule.preselect {
            #expect(rule.risk == .safe && rule.regenerable, "\(rule.id)")
        }
    }

    @Test func rejectsUnknownSchema() {
        let data = Data(#"{"schemaVersion": 99, "rules": []}"#.utf8)
        #expect(throws: (any Error).self) { try KnowledgeBase.decode(data) }
    }

    @Test func flagsUnsafePreselection() throws {
        let rule = try #require(try KnowledgeBase.bundled().rule("user.caches"))
        var dict = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(rule)) as? [String: Any])
        dict["risk"] = "manual"
        let bad = try JSONDecoder().decode(Rule.self, from: JSONSerialization.data(withJSONObject: dict))
        #expect(!bad.problems().isEmpty)
    }

    @Test func scannerFindsAppCachesAndHonorsExclusions() throws {
        let s = try Sandbox()
        let home = s.root + "/home"
        try s.file("home/Library/Caches/com.spotify.client/data.bin", bytes: 40_000)
        try s.file("home/Library/Caches/com.apple.Safari/keep.bin")
        try s.file("home/Library/Caches/Homebrew/keep.bin")
        let rule = try #require(try KnowledgeBase.bundled().rule("user.caches"))
        let result = RuleScanner(home: home).scan(rule)
        #expect(result.findings.map(\.url.lastPathComponent) == ["com.spotify.client"])
        #expect(result.findings.first?.allocatedBytes ?? 0 >= 40_000)
        #expect(result.findings.first?.keepContainer == true)
        #expect(result.findings.first?.preselected == true)
    }

    @Test func keepContainerEmptiesFolderButKeepsIt() throws {
        let s = try Sandbox()
        let home = s.root + "/home"
        try s.file("home/Library/Logs/SomeApp/a.log", bytes: 12_000)
        try s.file("home/Library/Logs/SomeApp/sub/b.log", bytes: 12_000)
        let rule = try #require(try KnowledgeBase.bundled().rule("user.logs"))
        let findings = RuleScanner(home: home).scan(rule).findings
        let report = FileSafety(denyList: DenyList(home: home)).execute(findings, policy: .automatic)
        #expect(report.failures.isEmpty, "\(report.failures.map(\.reason))")
        #expect(report.freedBytes >= 24_000)
        #expect(s.exists(home + "/Library/Logs/SomeApp"), "le dossier de l'app est conservé")
        #expect(try FileManager.default.contentsOfDirectory(atPath: home + "/Library/Logs/SomeApp").isEmpty)
    }

    @Test func wildcardInMiddleOfPathIsExpanded() throws {
        let s = try Sandbox()
        let home = s.root + "/home"
        try s.file("home/Library/Application Support/Cursor/Cache/x.bin", bytes: 9_000)
        try s.file("home/.cache/huggingface/hub/models--a/blob", bytes: 9_000)
        try s.file("home/.cache/huggingface/hub/.locks/l")
        let hf = try #require(try KnowledgeBase.bundled().rule("ai.huggingface"))
        let found = RuleScanner(home: home).scan(hf).findings
        #expect(found.map(\.url.lastPathComponent) == ["models--a"], "les dossiers exclus et cachés sont ignorés")
        #expect(found.first?.preselected == false, "un modèle n'est jamais présélectionné")
        #expect(found.first?.mode == .trash)
    }

    @Test func missingPathsYieldNothing() throws {
        let s = try Sandbox()
        let rule = try #require(try KnowledgeBase.bundled().rule("dev.npm"))
        #expect(RuleScanner(home: s.root + "/home").scan(rule).findings.isEmpty)
    }

    @Test func symlinkedFolderIsNotTraversed() throws {
        let s = try Sandbox()
        try s.file("elsewhere/precious/keep.bin")
        try s.dir("home/Library")
        try FileManager.default.createSymbolicLink(atPath: s.root + "/home/Library/Logs", withDestinationPath: s.root + "/elsewhere")
        let rule = try #require(try KnowledgeBase.bundled().rule("user.logs"))
        let findings = RuleScanner(home: s.root + "/home").scan(rule).findings
        let report = FileSafety(denyList: DenyList(home: s.root + "/home")).execute(findings, policy: .automatic)
        #expect(s.exists(s.root + "/elsewhere/precious/keep.bin"))
        #expect(report.deleted.isEmpty)
    }
}
