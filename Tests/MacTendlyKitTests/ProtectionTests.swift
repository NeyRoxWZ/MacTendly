import Foundation
import Testing
@testable import MacTendlyKit

@Suite("Protection")
struct ProtectionTests {
    @Test func parsesClamAVOutput() {
        #expect(Antivirus.threat("/a/b: c.zip: Eicar-Test-Signature FOUND") == Threat(path: "/a/b: c.zip", name: "Eicar-Test-Signature"))
        #expect(Antivirus.threat("/a/b: OK") == nil)
        #expect(Threat(path: "/Applications/X.app/Contents/MacOS/x", name: "n").target == "/Applications/X.app")
    }

    @Test func fileListSkipsLinksAndExclusions() throws {
        let s = try Sandbox()
        try s.file("in/a.txt")
        try s.file("in/no/b.txt")
        try s.file("out/secret.txt")
        try FileManager.default.createSymbolicLink(atPath: s.root + "/in/link", withDestinationPath: s.root + "/out")
        let list = Antivirus().files(in: [ScanZone(s.root + "/in")], mode: .full, exclusions: [s.root + "/in/no"]).list
        #expect(list.map { ($0.path as NSString).lastPathComponent } == ["a.txt"])
    }

    @Test func targetReachedThroughALinkIsStillScanned() throws {
        let s = try Sandbox()
        let real = try s.file("Cellar/outil/1.0/bin/outil")
        try FileManager.default.createSymbolicLink(atPath: s.root + "/opt", withDestinationPath: s.root + "/Cellar/outil/1.0")
        let av = Antivirus()
        #expect(av.files(in: [ScanZone(s.root + "/opt/bin/outil")], mode: .full, exclusions: []).list.map(\.path) == [real])
        #expect(av.files(in: [ScanZone(s.root + "/opt")], mode: .full, exclusions: [s.root + "/Cellar"]).list.isEmpty)
    }

    @Test func quarantineIsolatesRestoresAndDeletes() throws {
        let s = try Sandbox()
        let q = Quarantine(root: URL(fileURLWithPath: s.root + "/q"))
        let path = try s.file("mal.bin")
        #expect(q.isolate([Threat(path: path, name: "Test")]).failures.isEmpty)
        let item = try #require(q.items().first)
        #expect(!s.exists(path) && item.threat == "Test")
        #expect(FileManager.default.contents(atPath: s.root + "/q/" + item.id.uuidString) == nil, "illisible en quarantaine")
        try s.file("mal.bin")
        #expect(throws: (any Error).self) { try q.restore(item) }
        try FileManager.default.removeItem(atPath: path)
        try q.restore(item)
        #expect(FileManager.default.contents(atPath: path) != nil && q.items().isEmpty)
        _ = q.isolate([Threat(path: path, name: "Test")])
        #expect(q.delete(try #require(q.items().first)) && q.items().isEmpty && !s.exists(path))
    }

    @Test func privacyNeverTouchesPasswordsOrBookmarks() throws {
        let s = try Sandbox()
        let chrome = "Library/Application Support/Google/Chrome/Default/"
        for f in ["History", "Network/Cookies", "Login Data", "Bookmarks", "Web Data"] { try s.file(chrome + f) }
        let firefox = "Library/Application Support/Firefox/Profiles/x.default/"
        for f in ["places.sqlite", "cookies.sqlite", "logins.json", "key4.db"] { try s.file(firefox + f) }
        let shared = "Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList."
        for f in ["RecentApplications.sfl3", "FavoriteItems.sfl3"] { try s.file(shared + f) }
        let p = BrowserPrivacy(home: s.root)
        let (report, open) = p.remove(p.scan(), runningBundleIDs: ["org.mozilla.firefox"])
        #expect(report.failures.isEmpty && open == ["Firefox"])
        #expect(!s.exists(s.root + "/" + chrome + "History") && !s.exists(s.root + "/" + chrome + "Network/Cookies"))
        for f in [chrome + "Login Data", chrome + "Bookmarks", chrome + "Web Data", firefox + "places.sqlite", firefox + "logins.json",
                  firefox + "cookies.sqlite", shared + "FavoriteItems.sfl3"] { #expect(s.exists(s.root + "/" + f), "\(f)") }
        #expect(!s.exists(s.root + "/" + shared + "RecentApplications.sfl3"))
    }

    @Test func passwords() {
        #expect(PasswordGenerator.wordCount == 7776)
        for _ in 0..<200 {
            let p = PasswordGenerator.password(length: 12, digits: true, symbols: true, avoidAmbiguous: true)
            #expect(p.count == 12 && p.contains(where: \.isNumber) && p.contains(where: \.isUppercase) && !p.contains { "l1IO0o".contains($0) })
        }
        #expect(PasswordGenerator.passphrase(words: 6) != PasswordGenerator.passphrase(words: 6))
        #expect(PasswordGenerator.entropy(length: 6, choices: 7776) == 77)
    }

    @Test func readsSystemProtections() { #expect(SystemProtection.sip.isOn() != nil && SystemProtection.gatekeeper.isOn() != nil) }
}

/// MT_REAL_SCAN=1 swift test --filter realAntivirus — vraie installation de ClamAV dans un dossier temporaire, fichier EICAR inoffensif.
@Suite("RealAntivirus", .enabled(if: ProcessInfo.processInfo.environment["MT_REAL_SCAN"] == "1"))
struct RealAntivirusTests {
    @Test func realAntivirus() async throws {
        let s = try Sandbox()
        let av = Antivirus(root: URL(fileURLWithPath: s.root + "/av avec espace"))
        try await av.install()
        #expect(av.isInstalled)
        let eicar = "X5O!P%@AP[4\\PZX54(P^)7CC)7}$" + "EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*"
        try FileManager.default.createDirectory(atPath: s.root + "/cible", withIntermediateDirectories: true)
        try eicar.write(toFile: s.root + "/cible/été: test.txt", atomically: true, encoding: .utf8)
        try "EvilOSX rien".write(toFile: s.root + "/cible/sain.txt", atomically: true, encoding: .utf8)
        let scan = await av.scan([s.root + "/cible"])
        print("AV \(scan)")
        #expect(scan.threats.count == 1 && scan.scanned == 2 && !scan.failed)
        #expect(scan.threats.first.map { s.exists($0.path) } == true, "le chemin accentué est bien relu")
        try await av.updateSignatures()
        let task = Task { await av.scan(["/Applications"]) }
        try await Task.sleep(for: .seconds(8))
        let t = Date()
        task.cancel()
        let c = await task.value
        print("AV annulation en \(Date().timeIntervalSince(t)) s, \(c.scanned) fichiers")
        #expect(c.cancelled && Date().timeIntervalSince(t) < 2)
    }
}

/// MT_REAL_SCAN=1 swift test --filter RealQuick — compte les fichiers ; avec MT_MODE=quick, les analyse aussi (lecture seule).
@Suite("RealQuick", .enabled(if: ProcessInfo.processInfo.environment["MT_REAL_SCAN"] == "1"))
struct RealQuickTests {
    @Test(arguments: [Antivirus.Mode.quick, .intermediate]) func realTargets(mode: Antivirus.Mode) {
        let t = Date(), (list, skipped) = Antivirus().files(in: Antivirus.zones(mode), mode: mode, exclusions: [])
        print("AVQ \(mode) \(list.count) fichiers, \(list.reduce(0) { $0 + $1.size } / 1_000_000) Mo, \(skipped) ignorés, \(Date().timeIntervalSince(t)) s")
    }

    /// Vraie analyse, deux fois : la seconde montre l'effet de la mémoire des fichiers vérifiés.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MT_MODE"] != nil)) func realScan() async {
        let mode = Antivirus.Mode(rawValue: ProcessInfo.processInfo.environment["MT_MODE"] ?? "") ?? .quick
        for _ in 0..<2 {
            let r = await Antivirus().scan(Antivirus.zones(mode), mode: mode)
            print("AVR \(mode) contrôlés=\(r.scanned) dont connus=\(r.reused) ignorés=\(r.skipped) menaces=\(r.threats) échec=\(r.failed) s=\(Int(r.elapsedSeconds ?? 0)) Mo=\((r.peakEngineBytes ?? 0) / 1_000_000)")
        }
    }
}
