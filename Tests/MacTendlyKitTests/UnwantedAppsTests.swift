import Foundation
import Testing
@testable import MacTendlyKit

/// Moteur factice : répond comme ClamAV, sans processus.
final class FakeEngine: ScanEngine, @unchecked Sendable {
    let options: [String]
    let answer: @Sendable (String, [String]) -> String?
    private let lock = NSLock()
    private(set) var asked: [String] = []
    init(_ options: [String], _ answer: @escaping @Sendable (String, [String]) -> String?) { self.options = options; self.answer = answer }
    func start() async throws {}
    func check(_ path: String) -> String? { lock.withLock { asked.append(path) }; return answer(path, options) }
    func cancel() {}
    func stop() async -> Int64? { 42 }
}

struct UnwantedAppsTests {
    @Test func optInLoadsTheOptionAndFindingsStayUnselected() async throws {
        let s = try Sandbox()
        let payload = try s.file("files/demo.txt")
        var av = Antivirus(root: URL(fileURLWithPath: try s.dir("scanner")))
        av.makeEngine = { FakeEngine($0) { path, options in options.contains("DetectPUA yes") ? path + ": PUA.Osx.Adware.Fixture-1 FOUND" : path + ": OK" } }
        let defaultScan = await av.scan([payload])
        #expect(!defaultScan.failed && defaultScan.scanned == 1 && defaultScan.threats.isEmpty)
        var optedIn = await av.scan([payload], detectUnwantedApps: true)
        #expect(!optedIn.failed && optedIn.threats.map(\.path) == [payload])
        #expect(optedIn.threats.allSatisfy { $0.isPotentiallyUnwanted })
        optedIn.threats.append(Threat(path: s.root + "/other.txt", name: "Osx.Fixture"))
        #expect(optedIn.defaultSelectedThreatIDs == [s.root + "/other.txt"])
        #expect(s.exists(payload))
    }
}
