import AppKit
import Foundation
import Testing
@testable import MacTendlyKit

@Suite("Apps")
struct AppsTests {
    @Test func findsAppFilesByBundleIDAndAgent() throws {
        let s = try Sandbox()
        let home = s.root + "/home"
        try s.file("home/Library/Application Support/com.acme.Editor/db.sqlite")
        try s.file("home/Library/Caches/com.acme.Editor/c.bin")
        try s.file("home/Library/Preferences/com.acme.Editor.plist")
        try s.file("home/Library/Application Support/Editor/x.json")       // nom seulement
        try s.file("home/Library/Application Support/com.acme.EditorPro/y") // autre app : ne doit PAS sortir
        try s.dir("home/Library/LaunchAgents")
        let agent: NSDictionary = ["Label": "com.acme.helper", "ProgramArguments": ["/Applications/Editor.app/Contents/MacOS/Helper"]]
        agent.write(toFile: home + "/Library/LaunchAgents/com.acme.helper.plist", atomically: true)
        let files = AppRemnants(home: home).files(bundleID: "com.acme.Editor", name: "Editor",
                                                  executable: "/Applications/Editor.app/Contents/MacOS/Editor")
        let byName = Dictionary(files.map { (($0.path as NSString).lastPathComponent, $0.evidence) }, uniquingKeysWith: { a, _ in a })
        #expect(byName["com.acme.Editor"] == .bundleID)
        #expect(byName["com.acme.Editor.plist"] == .bundleID)
        #expect(byName["com.acme.helper.plist"] == .bundleID, "agent qui lance l'exécutable de l'app")
        #expect(byName["Editor"] == .nameOnly)
        #expect(byName["com.acme.EditorPro"] == nil, "un identifiant voisin n'est pas une preuve")
        #expect(files.allSatisfy { $0.finding.preselected == false && $0.finding.mode == .trash })
    }

    @Test func leftoversOnlyForUninstalledBundleIDs() throws {
        let s = try Sandbox()
        let home = s.root + "/home"
        try s.file("home/Library/Application Support/com.gone.App/a")
        try s.file("home/Library/Preferences/com.gone.App.plist")
        try s.file("home/Library/Application Support/com.here.App/b")
        try s.file("home/Library/Application Support/com.apple.something/c")
        try s.file("home/Library/Application Support/RandomFolder/d")
        try s.file("home/Library/Group Containers/ABCDE.com.gone.shared/e")
        try s.file("home/Library/Application Support/com.here.SharedEngine/f") // même éditeur qu'une app installée
        try s.file("home/Library/Caches/org.sparkle-project.Downloader/g")       // composant partagé
        let left = AppRemnants(home: home).leftovers(isInstalled: { $0 == "com.here.App" }, installedVendors: ["com.here"])
        #expect(Set(left.map { ($0.path as NSString).lastPathComponent }) == ["com.gone.App", "com.gone.App.plist"])
    }

    @Test func versionComparison() {
        #expect(UpdateChecker.isNewer("1.10", than: "1.9"))
        #expect(UpdateChecker.isNewer("2.0.1", than: "2.0"))
        #expect(!UpdateChecker.isNewer("2.0", than: "2.0.0"))
        #expect(!UpdateChecker.isNewer("1.2 (45)", than: "1.2 (45)"))
    }

    @Test func parsesSparkleAppcast() throws {
        let xml = """
        <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>
        <item><title>1.9</title><enclosure url="https://x/a.zip" sparkle:shortVersionString="1.9" sparkle:version="190"/></item>
        <item><title>1.10</title><sparkle:shortVersionString>1.10</sparkle:shortVersionString><sparkle:releaseNotesLink>https://x/notes</sparkle:releaseNotesLink><enclosure url="https://x/b.zip" sparkle:version="200"/><sparkle:deltas><enclosure url="https://x/b.delta" sparkle:deltaFrom="190" sparkle:edSignature="delta"/></sparkle:deltas></item>
        <item><sparkle:channel>beta</sparkle:channel><sparkle:version>209</sparkle:version><sparkle:shortVersionString>2.0-alpha.17</sparkle:shortVersionString><enclosure url="https://x/c.zip"/></item>
        <item><sparkle:channel>beta</sparkle:channel><sparkle:version>210</sparkle:version><sparkle:shortVersionString>2.0-rc.2</sparkle:shortVersionString><enclosure url="https://x/d.zip"/></item>
        </channel></rss>
        """
        let latest = try #require(UpdateChecker.latestSparkleVersion(Data(xml.utf8), installedBuild: "190"))
        #expect(latest.version == "1.10", "une app stable ne se voit pas proposer une bêta")
        #expect(latest.url?.lastPathComponent == "b.zip", "archive complète, pas le .delta")
        let beta = UpdateChecker.latestSparkleVersion(Data(xml.utf8), installedBuild: "209")
        #expect(beta?.version == "2.0-rc.2", "comparaison par build, pas par « 17 > 2 »")
        #expect(latest.notes?.absoluteString == "https://x/notes")
    }

    @Test func readsArchitectures() {
        #expect(AppInventory.architectures("/usr/bin/true").contains("arm64") || AppInventory.architectures("/usr/bin/true").contains("x86_64"))
    }
}

/// MT_REAL_SCAN=1 swift test --filter realApps — lecture seule (+ réseau pour les mises à jour).
@Suite("RealApps", .enabled(if: ProcessInfo.processInfo.environment["MT_REAL_SCAN"] == "1"))
struct RealAppsTests {
    @Test func realApps() async {
        let t = Date()
        let apps = AppInventory().scan()
        let fmt = ByteCountFormatter()
        print("APPS \(apps.count) apps en \(String(format: "%.1f", Date().timeIntervalSince(t)))s, inutilisées=\(apps.filter(\.isUnused).count), AppStore=\(apps.filter { $0.source == .appStore }.count), Sparkle=\(apps.filter { $0.sparkleFeed != nil }.count)")
        for a in apps.prefix(5) { print("APPS   \(a.name) \(a.version) \(a.archLabel) \(fmt.string(fromByteCount: a.size)) \(a.source)") }
        let ids = Set(apps.map(\.bundleID))
        let left = AppRemnants().leftovers(isInstalled: { ids.contains($0) || NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil },
                                           installedVendors: Set(apps.map { AppRemnants.vendor($0.bundleID) }))
        print("APPS restes=\(left.count) \(fmt.string(fromByteCount: left.reduce(0) { $0 + $1.size }))")
        for l in left.prefix(6) { print("APPS   reste \(fmt.string(fromByteCount: l.size)) \(l.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))") }
        let t2 = Date()
        let updates = await UpdateChecker().check(apps)
        print("APPS mises à jour=\(updates.count) en \(String(format: "%.1f", Date().timeIntervalSince(t2)))s")
        for u in updates.prefix(8) { print("APPS   \(u.app.name) \(u.app.version) → \(u.latest) (\(u.source))") }
    }
}
