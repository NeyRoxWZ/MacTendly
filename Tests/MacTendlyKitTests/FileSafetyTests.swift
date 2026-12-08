import Foundation
import Testing
@testable import MacTendlyKit

/// Bac à sable : tout se passe dans un dossier temporaire généré, jamais ailleurs.
final class Sandbox {
    let root: String

    static var temporaryRoot: URL {
        if let configured = ProcessInfo.processInfo.environment["MT_TEST_FIXTURES"], configured.hasPrefix("/") {
            return URL(fileURLWithPath: configured, isDirectory: true)
        }
        return FileManager.default.temporaryDirectory
    }

    init() throws {
        // realPath : resolvingSymlinksInPath() retire « /private », ce que FileSafety refuse à juste titre.
        let base = FileInspector.realPath(Self.temporaryRoot.path)!
        root = base + "/mactendly-tests-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(atPath: root) }

    @discardableResult
    func file(_ rel: String, bytes: Int = 8192) throws -> String {
        let path = root + "/" + rel
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(repeating: 7, count: bytes).write(to: URL(fileURLWithPath: path))
        return path
    }

    @discardableResult
    func dir(_ rel: String) throws -> String {
        let path = root + "/" + rel
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }

    func exists(_ path: String) -> Bool { (try? FileInspector.identity(atPath: path)) != nil }

    func finding(_ path: String, root allowed: String, mode: RemovalMode = .delete) throws -> Finding {
        Finding(url: URL(fileURLWithPath: path), ruleID: "test", identity: try FileInspector.identity(atPath: path),
                allocatedBytes: FileInspector.allocatedSize(atPath: path).bytes, risk: .safe, regenerable: true,
                mode: mode, preselected: true, allowedRoot: URL(fileURLWithPath: allowed))
    }

    var safety: FileSafety { FileSafety(denyList: DenyList(home: root + "/home")) }
}

final class TrashRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [URL] = []
    var urls: [URL] { lock.withLock { items } }
    func record(_ url: URL) { lock.withLock { items.append(url) } }
}

@Suite("FileSafety")
struct FileSafetyTests {
    @Test func deletesDirectoryTreeAndReportsFreedSpace() throws {
        let s = try Sandbox()
        let caches = try s.dir("caches")
        try s.file("caches/app/a.bin", bytes: 50_000)
        try s.file("caches/app/sub/b.bin", bytes: 20_000)
        let report = s.safety.execute([try s.finding(caches + "/app", root: caches)], policy: .automatic)
        #expect(report.failures.isEmpty, "\(report.failures.map(\.reason))")
        #expect(report.deleted.count == 1)
        #expect(report.freedBytes >= 70_000)
        #expect(!s.exists(caches + "/app"))
        #expect(s.exists(caches))
    }

    @Test func neverFollowsSymlinkInsideTree() throws {
        let s = try Sandbox()
        let precious = try s.file("precious/keep.txt")
        let caches = try s.dir("caches/app")
        try FileManager.default.createSymbolicLink(atPath: caches + "/link", withDestinationPath: s.root + "/precious")
        let report = s.safety.execute([try s.finding(caches, root: s.root + "/caches")], policy: .automatic)
        #expect(report.failures.isEmpty)
        #expect(s.exists(precious), "la cible du lien doit rester intacte")
        #expect(!s.exists(caches))
    }

    @Test func refusesItemReplacedAfterScan() throws {
        let s = try Sandbox()
        let caches = try s.dir("caches")
        let path = try s.file("caches/data.bin")
        let f = try s.finding(path, root: caches)
        try FileManager.default.removeItem(atPath: path)
        try s.file("caches/data.bin", bytes: 100) // remplacé par un autre fichier
        let report = s.safety.execute([f], policy: .automatic)
        #expect(report.failures.first?.reason == .changedSinceScan)
        #expect(s.exists(path), "le nouveau fichier ne doit pas être touché")
    }

    @Test func refusesPathThroughSymlinkedParent() throws {
        let s = try Sandbox()
        try s.file("real/data.bin")
        try FileManager.default.createSymbolicLink(atPath: s.root + "/alias", withDestinationPath: s.root + "/real")
        let path = s.root + "/alias/data.bin"
        let f = Finding(url: URL(fileURLWithPath: path), ruleID: "t", identity: try FileInspector.identity(atPath: path),
                        allocatedBytes: 0, risk: .safe, regenerable: true, mode: .delete, preselected: true,
                        allowedRoot: URL(fileURLWithPath: s.root + "/alias"))
        let report = s.safety.execute([f], policy: .automatic)
        #expect(report.failures.first?.reason == .parentIsSymlink)
        #expect(s.exists(s.root + "/real/data.bin"))
    }

    @Test func refusesOutsideAllowedRoot() throws {
        let s = try Sandbox()
        let path = try s.file("other/data.bin")
        try s.dir("caches")
        let report = s.safety.execute([try s.finding(path, root: s.root + "/caches")], policy: .automatic)
        #expect(report.failures.first?.reason == .outsideAllowedRoot)
        #expect(s.exists(path))
    }

    @Test func respectsUserExclusions() throws {
        let s = try Sandbox()
        let caches = try s.dir("caches")
        let path = try s.file("caches/keep/data.bin")
        let safety = FileSafety(denyList: DenyList(home: s.root + "/home"), exclusions: [caches + "/keep"])
        let report = safety.execute([try s.finding(caches + "/keep", root: caches)], policy: .automatic)
        #expect(report.failures.first?.reason == .excludedByUser)
        #expect(s.exists(path))
    }

    @Test func hardLinkFreesNothingAndKeepsOtherLink() throws {
        let s = try Sandbox()
        let caches = try s.dir("caches")
        let original = try s.file("elsewhere/big.bin", bytes: 64_000)
        try FileManager.default.linkItem(atPath: original, toPath: caches + "/big-link.bin")
        let report = s.safety.execute([try s.finding(caches + "/big-link.bin", root: caches)], policy: .automatic)
        #expect(report.failures.isEmpty)
        #expect(report.freedBytes == 0, "un lien physique ne libère pas d'espace")
        #expect(s.exists(original))
    }

    @Test func trashModeUsesTrashAndCountsSeparately() throws {
        let s = try Sandbox()
        let caches = try s.dir("caches")
        let path = try s.file("caches/old.dmg", bytes: 30_000)
        let recorder = TrashRecorder()
        // Corbeille simulée : le test ne touche pas à la vraie Corbeille de l'utilisateur.
        let safety = FileSafety(denyList: DenyList(home: s.root + "/home")) { url in
            recorder.record(url)
            try FileManager.default.removeItem(at: url)
        }
        let report = safety.execute([try s.finding(path, root: caches, mode: .trash)], policy: .automatic)
        #expect(report.failures.isEmpty)
        #expect(recorder.urls.map(\.path) == [path])
        #expect(report.freedBytes == 0)
        #expect(report.trashedBytes >= 30_000)
    }

    @Test func reportsMissingItemWithoutCrashing() throws {
        let s = try Sandbox()
        let caches = try s.dir("caches")
        let path = try s.file("caches/gone.bin")
        let f = try s.finding(path, root: caches)
        try FileManager.default.removeItem(atPath: path)
        let report = s.safety.execute([f], policy: .automatic)
        #expect(report.failures.first?.reason == .notFound)
    }

    @Test func normalizeDropsNestedAndDuplicateFindings() throws {
        let s = try Sandbox()
        let caches = try s.dir("caches")
        try s.file("caches/app/inner.bin")
        let outer = try s.finding(caches + "/app", root: caches)
        let inner = try s.finding(caches + "/app/inner.bin", root: caches)
        #expect([inner, outer, outer].normalized().map(\.url.path) == [caches + "/app"])
    }
}

@Suite("DenyList")
struct DenyListTests {
    let deny = DenyList(home: "/Users/test")

    @Test(arguments: ["/System/Library/Caches/x", "/usr/local/bin/brew", "/private/var/db/x", "/Users/test/.ssh/id_ed25519",
                      "/Users/test/Library/Keychains/login.keychain-db", "/", "/Users/test", "/Users/test/Library/Caches",
                      "/Applications", "/Volumes/Disque"])
    func alwaysProtected(path: String) {
        #expect(deny.refusal(forCanonicalPath: path, policy: .userExplicit) != nil)
        #expect(deny.refusal(forCanonicalPath: path, policy: .automatic) != nil)
    }

    @Test(arguments: ["/Users/test/Documents/rapport.pdf", "/Users/test/Desktop/photo.jpg",
                      "/Users/test/Projets/app/.git/objects/ab", "/Users/test/Pictures/Photos Library.photoslibrary/x"])
    func personalDataProtectedOnlyFromAutomaticRemoval(path: String) {
        #expect(deny.refusal(forCanonicalPath: path, policy: .automatic) != nil)
    }

    @Test func userCanExplicitlyRemoveOwnDocument() {
        #expect(deny.refusal(forCanonicalPath: "/Users/test/Documents/vieux.zip", policy: .userExplicit) == nil)
    }

    @Test func cacheContentIsAllowed() {
        #expect(deny.refusal(forCanonicalPath: "/Users/test/Library/Caches/com.spotify.client", policy: .automatic) == nil)
    }
}
