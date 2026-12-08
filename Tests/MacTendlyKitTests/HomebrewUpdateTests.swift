import CryptoKit
import Foundation
import Testing
@testable import MacTendlyKit

@Suite("Mises à jour Homebrew")
struct HomebrewUpdateTests {
    private let arm = HomebrewCatalog.Platform(architecture: .arm, majorVersion: 26)
    private let intel = HomebrewCatalog.Platform(architecture: .intel, majorVersion: 26)

    private func app(in sandbox: Sandbox, name: String = "Demo", id: String = "org.example.demo",
                     version: String = "1.0", feed: URL? = nil, appStore: Bool = false,
                     publisherKey: Bool = false) throws -> InstalledApp {
        let root = try sandbox.dir("Applications/\(name).app/Contents")
        var info = ["CFBundleIdentifier": id, "CFBundleName": name,
                    "CFBundleVersion": version, "CFBundleShortVersionString": version]
        info["SUFeedURL"] = feed?.absoluteString
        if publisherKey { info["SUPublicEDKey"] = "test-key" }
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: URL(fileURLWithPath: root + "/Info.plist"))
        if appStore { try sandbox.file("Applications/\(name).app/Contents/_MASReceipt/receipt") }
        return try #require(AppInventory.read((root as NSString).deletingLastPathComponent))
    }

    private func row(name: String = "Demo", bundleID: String? = "org.example.demo", version: String = "2.0",
                     url: String = "https://example.invalid/Demo.zip",
                     sha: String = String(repeating: "a", count: 64)) -> [String: Any] {
        var artifacts: [[String: Any]] = [["app": ["\(name).app"]]]
        if let bundleID { artifacts.append(["uninstall": [["quit": bundleID]]]) }
        return ["artifacts": artifacts, "version": version, "url": url, "sha256": sha,
                "homepage": "https://example.invalid/éditeur"]
    }

    private func catalog(_ rows: [[String: Any]], in sandbox: Sandbox) throws -> (URL, Data) {
        let url = URL(fileURLWithPath: try sandbox.file("cask.json", bytes: 0))
        try JSONSerialization.data(withJSONObject: rows).write(to: url)
        return (url, try Data(contentsOf: url))
    }

    @Test func matchesRenamedBundleAndPrioritizesExplicitIdentifier() throws {
        let s = try Sandbox()
        let installed = try app(in: s)
        var renamed = row(version: "2.4,987")
        renamed["artifacts"] = [
            ["app": ["Upstream.app", ["target": "Demo.app"]]],
            ["uninstall": [["quit": ["org.example.helper", "org.example.demo"]]]],
        ]
        let (_, data) = try catalog([row(bundleID: nil, version: "3.0"), renamed], in: s)
        let update = try #require(HomebrewCatalog(data: data, platform: arm).update(for: installed))
        #expect(update.source == .homebrew)
        #expect(update.latest == "2.4")
        #expect(update.isInstallable)
    }

    @Test func rejectsAmbiguousNamesMismatchingIdentifiersAndLatest() throws {
        let s = try Sandbox()
        let installed = try app(in: s)
        let cases = [
            [row(bundleID: nil), row(bundleID: nil, version: "3.0")],
            [row(), row(version: "3.0")],
            [row(bundleID: "org.example.unrelated")],
            [row(version: "latest")],
            [row(version: "1.0,987")],
        ]
        for rows in cases {
            let (_, data) = try catalog(rows, in: s)
            #expect(try HomebrewCatalog(data: data, platform: arm).update(for: installed) == nil)
        }
    }

    @Test func appliesArchitectureVariationAsAUnit() throws {
        let s = try Sandbox()
        let installed = try app(in: s)
        var entry = row(url: "https://example.invalid/Demo-newest-arm.zip")
        let armHash = String(repeating: "b", count: 64)
        let intelHash = String(repeating: "c", count: 64)
        entry["variations"] = [
            "tahoe": ["url": "https://example.invalid/Demo-intel.zip", "sha256": intelHash, "version": "2.2"],
            "arm64_tahoe": ["url": "https://example.invalid/Demo-arm.dmg", "sha256": armHash, "version": "2.3"],
            "arm64_linux": ["url": "https://example.invalid/Demo.linux"],
        ]
        let (_, data) = try catalog([entry], in: s)
        let armUpdate = try #require(HomebrewCatalog(data: data, platform: arm).update(for: installed))
        let intelUpdate = try #require(HomebrewCatalog(data: data, platform: intel).update(for: installed))
        #expect(armUpdate.latest == "2.3")
        #expect(armUpdate.download?.lastPathComponent == "Demo-arm.dmg")
        #expect(armUpdate.sha256 == armHash)
        #expect(intelUpdate.latest == "2.2")
        #expect(intelUpdate.download?.lastPathComponent == "Demo-intel.zip")
        #expect(intelUpdate.sha256 == intelHash)
    }

    @Test func keepsPublisherLinkWhenArchiveIsUnverifiable() throws {
        let s = try Sandbox()
        let installed = try app(in: s)
        var script = row()
        script["artifacts"] = [["app": ["Demo.app"]], ["installer": [["script": "Setup"]]]]
        var insufficientOS = row()
        insufficientOS["depends_on"] = ["macos": [">=": ["27"]]]
        let unsupported = [row(sha: "no_check"), row(sha: "123"), row(url: "http://example.invalid/Demo.zip"),
                           row(url: "https://example.invalid/Demo.pkg"), script]
        for entry in unsupported {
            let (_, data) = try catalog([entry], in: s)
            let update = try #require(HomebrewCatalog(data: data, platform: arm).update(for: installed))
            #expect(update.link?.scheme == "https")
            #expect(update.download == nil)
            #expect(!update.isInstallable)
        }
        let (_, data) = try catalog([insufficientOS], in: s)
        #expect(try HomebrewCatalog(data: data, platform: arm).update(for: installed) == nil)

        let other = try app(in: s, name: "Signed", publisherKey: true)
        let (_, signedData) = try catalog([row(name: "Signed")], in: s)
        let signed = try #require(HomebrewCatalog(data: signedData, platform: arm).update(for: other))
        #expect(signed.link != nil)
        #expect(!signed.isInstallable)
    }

    @Test func preservesPrimarySourcesAndFetchesWholeCatalogOnce() async throws {
        let s = try Sandbox()
        let feed = try #require(URL(string: "https://example.invalid/feed.xml"))
        let sparkleApp = try app(in: s, name: "Sparkle", feed: feed)
        let storeApp = try app(in: s, name: "Store", appStore: true)
        let other = try app(in: s)
        let (_, data) = try catalog([row(name: "Sparkle"), row(name: "Store"), row()], in: s)
        let calls = Requests(data)
        let cache = HomebrewCatalogCache(platform: arm, fetch: { await calls.fetch() })
        let checker = UpdateChecker(homebrew: cache) { url in
            if url.host == "itunes.apple.com" {
                return Data(#"{"results":[{"version":"5.0","trackViewUrl":"https://apps.apple.com/example"}]}"#.utf8)
            }
            return Data("""
            <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>
              <item><enclosure url="https://example.invalid/Sparkle.zip" sparkle:version="3.0" /></item>
            </channel></rss>
            """.utf8)
        }
        let updates = await checker.check([sparkleApp, storeApp, other])
        #expect(Dictionary(uniqueKeysWithValues: updates.map { ($0.app.name, $0.source) }) ==
                ["Sparkle": .sparkle, "Store": .appStore, "Demo": .homebrew])
        _ = await checker.check([other])
        #expect(await calls.count == 1)
    }

    @Test func expiresCacheAndSharesConcurrentRequests() async throws {
        let s = try Sandbox()
        let (file, data) = try catalog([row()], in: s)
        let requests = Requests(data)
        let clock = TestClock()
        let cacheFile = file.deletingLastPathComponent().appendingPathComponent("cache/cask.json")
        let cache = HomebrewCatalogCache(url: cacheFile, platform: arm, now: { clock.now }, fetch: { await requests.fetch() })
        async let first = cache.catalog()
        async let second = cache.catalog()
        let both = await (first, second)
        #expect(both.0 != nil && both.1 != nil)
        let concurrentRequestCount = await requests.count
        #expect(concurrentRequestCount == 1)
        let nextSession = HomebrewCatalogCache(url: cacheFile, platform: arm, now: { clock.now }, fetch: { await requests.fetch() })
        #expect(await nextSession.catalog() != nil)
        let requestCountAfterReadingDisk = await requests.count
        #expect(requestCountAfterReadingDisk == 1)
        clock.advance(by: HomebrewCatalogCache.maxAge)
        #expect(await nextSession.catalog() != nil)
        let countAfterExpiry = await requests.count
        #expect(countAfterExpiry == 2)
    }

    @Test func verifiesChecksumBeforeExtractionAndLeavesFakeAppUntouched() throws {
        let s = try Sandbox()
        let installed = try app(in: s)
        let file = URL(fileURLWithPath: try s.file("Demo.zip", bytes: 1_100_000))
        let expected = SHA256.hash(data: try Data(contentsOf: file)).map { String(format: "%02x", $0) }.joined()
        #expect(UpdateInstaller.matchesSHA256(file, expected: expected.uppercased()))
        let handle = try FileHandle(forWritingTo: file)
        try handle.seek(toOffset: 1_075_000)
        try handle.write(contentsOf: Data([31]))
        try handle.close()
        let (_, data) = try catalog([row(sha: expected)], in: s)
        let update = try #require(HomebrewCatalog(data: data, platform: arm).update(for: installed))
        let work = URL(fileURLWithPath: s.root + "/extraction-interdite")
        #expect(throws: UpdateInstaller.Failure.checksumMismatch) {
            try UpdateInstaller(workRoot: work).prepare(archive: file, update: update, in: work)
        }
        #expect(!s.exists(work.path))
        #expect(AppInventory.read(installed.path)?.version == "1.0")
    }

    @Test func redirectPolicyRequiresSecureTransport() throws {
        #expect(UpdateTransport.accepts(URL(string: "https://formulae.brew.sh/api/cask.json"), host: "formulae.brew.sh"))
        #expect(!UpdateTransport.accepts(URL(string: "https://elsewhere.invalid/api/cask.json"), host: "formulae.brew.sh"))
        #expect(!UpdateTransport.accepts(URL(string: "http://formulae.brew.sh/api/cask.json")))
        #expect(!UpdateTransport.accepts(URL(string: "https://user:password@formulae.brew.sh/api/cask.json")))
    }
}

private actor Requests {
    private let data: Data
    private(set) var count = 0

    init(_ data: Data) { self.data = data }

    func fetch() async -> Data {
        count += 1
        await Task.yield()
        return data
    }
}

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded(.down))
    var now: Date { lock.withLock { date } }

    func advance(by seconds: TimeInterval) {
        lock.withLock { date.addTimeInterval(seconds) }
    }
}
