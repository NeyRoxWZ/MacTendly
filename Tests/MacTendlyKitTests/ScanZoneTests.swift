import Foundation
import Testing
@testable import MacTendlyKit

struct ScanZoneTests {
    private func paths(_ zones: [ScanZone], exclusions: [String] = []) -> Set<String> {
        Set(Antivirus().files(in: zones, mode: .quick, exclusions: exclusions).list.map(\.path))
    }

    @Test func recognizesProgramsByContentEvenUnderAFalseName() throws {
        let s = try Sandbox()
        func write(_ rel: String, _ bytes: [UInt8]) throws -> String {
            let p = try s.file(rel, bytes: 0)
            try Data(bytes + Array(repeating: 0, count: 32)).write(to: URL(fileURLWithPath: p))
            return p
        }
        func machO(_ type: UInt8) -> [UInt8] { [0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0, 0, 1, 0, 0, 0, 0, type, 0, 0, 0] }
        var kept = [try write("in/vacances.jpg", machO(2)), try write("in/notes.txt", Array("#!/bin/sh".utf8)),
                    try write("in/facture.png", [0x50, 0x4B, 3, 4]), try write("in/A.app/Contents/Resources/logo.png", machO(6)),
                    try s.file("in/rapport.pdf")]
        let page = try s.file("in/A.app/Contents/Resources/aide.html")
        _ = [try write("in/module.o", machO(1)), try s.file("in/photo.jpg"), try s.file("in/sans-extension")]
        // Marque « exécutable » : le texte est un script possible, l'image non.
        let script = s.root + "/in/lance", image = try s.file("in/usb.jpg")
        try Data("echo bonjour; echo encore".utf8).write(to: URL(fileURLWithPath: script))
        for p in [script, image] { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: p) }
        kept.append(script)
        #expect(paths([ScanZone(s.root + "/in", .launchable)]) == Set(kept))
        #expect(paths([ScanZone(s.root + "/in", .risky)]) == Set(kept + [page]))
        #expect(paths([ScanZone(s.root + "/in", .launchable), ScanZone(s.root + "/in")]).count == 11)
    }

    @Test func modesCoverMoreAndMoreAndHonorExclusions() throws {
        let s = try Sandbox()
        let home = s.root + "/home"
        let download = try s.file("home/Downloads/photo.jpg"), agent = try s.file("home/Library/LaunchAgents/demo.plist")
        let daemon = try s.file("Library/LaunchDaemons/demo.plist"), tool = try s.file("Applications/A.app/Contents/Resources/tool.sh")
        let added = try s.file("home/Library/Application Support/Google/Chrome/Default/Extensions/abc/1.0/texte.txt")
        let desktopPhoto = try s.file("home/Desktop/photo.jpg"), page = try s.file("Applications/A.app/Contents/Resources/aide.html"), music = try s.file("home/Music/x.zip")
        let hidden = try s.dir("home/Downloads/prive")
        try s.file("home/Downloads/prive/secret.zip")
        let quick = paths(Antivirus.quickZones(home: home, system: s.root), exclusions: [hidden])
        #expect(quick == [download, agent, daemon, tool, added])
        #expect(paths(Antivirus.intermediateZones(home: home, system: s.root), exclusions: [hidden]) == quick.union([desktopPhoto, page, music]))
    }
}

struct VerifiedFilesTests {
    @Test func onlyUnchangedCleanFilesAreReusedAndFullScanRereadsEverything() async throws {
        let s = try Sandbox()
        let clean = try s.file("in/sain.zip"), changed = try s.file("in/change.zip"), bad = try s.file("in/virus.zip"), unread = try s.file("in/illisible.zip")
        let root = URL(fileURLWithPath: try s.dir("av"))
        func scan(_ mode: Antivirus.Mode, pua: Bool = false) async -> (AntivirusScan, Set<String>) {
            nonisolated(unsafe) var engine: FakeEngine?
            var av = Antivirus(root: root)
            av.makeEngine = { o in
                engine = FakeEngine(o) { p, _ in p == bad ? p + ": Osx.Test FOUND" : p == unread ? p + ": Access denied. ERROR" : p + ": OK" }
                return engine!
            }
            let r = await av.scan([ScanZone(s.root + "/in")], mode: mode, detectUnwantedApps: pua)
            return (r, Set(engine?.asked ?? []))
        }
        let first = await scan(.quick)
        #expect(first.1 == [clean, changed, bad, unread] && first.0.reused == 0 && first.0.skipped == 1 && first.0.threats.map(\.path) == [bad])
        try Data(repeating: 9, count: 8192).write(to: URL(fileURLWithPath: changed)) // même taille, autre contenu
        let second = await scan(.quick)
        #expect(second.1 == [changed, bad, unread] && second.0.reused == 1 && second.0.scanned == 3)
        #expect(second.0.threats.map(\.path) == [bad], "une menace n'est jamais mémorisée comme saine")
        #expect(await scan(.full).1 == [clean, changed, bad, unread])
        #expect(await scan(.quick, pua: true).1.count == 4, "d'autres options demandent une nouvelle lecture")
        let stored = try Data(contentsOf: root.appendingPathComponent("verified.bin"))
        #expect(stored.range(of: Data("sain".utf8)) == nil, "aucun nom de fichier n'est gardé")
    }

    @Test func memoryExpiresAfterSevenDaysAndRejectsTheFuture() throws {
        let s = try Sandbox()
        let url = URL(fileURLWithPath: s.root + "/v.bin"), file = ScanCandidate(path: "/a", size: 1, stamp: "x"), day = 86_400.0, now = Date(timeIntervalSince1970: 1_796_000_000)
        var v = VerifiedFiles(url: url, context: "c", now: now)
        v.insert(file)
        v.save()
        func knows(_ days: Double, context: String = "c") -> Bool { VerifiedFiles(url: url, context: context, now: now.addingTimeInterval(days * day)).contains(file) }
        #expect(knows(0) && knows(6) && !knows(7) && !knows(-1) && !knows(0, context: "autre"))
        try Data("abîmé".utf8).write(to: url)
        #expect(!knows(0))
    }

    @Test func aDeadEngineProvesNothing() async throws {
        let s = try Sandbox()
        for i in 0..<30 { try s.file("in/\(i).zip") }
        var av = Antivirus(root: URL(fileURLWithPath: try s.dir("av")))
        av.makeEngine = { FakeEngine($0) { p, _ in p.hasSuffix("7.zip") ? nil : p + ": OK" } }
        let r = await av.scan([s.root + "/in"], mode: .quick)
        #expect(r.failed && r.peakEngineBytes == 42 && r.elapsedSeconds != nil)
    }
}
