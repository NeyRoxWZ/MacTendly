import Foundation
import Testing
@testable import MacTendlyKit

struct MacTendlyUpdateInstallerTests {
    @Test func checksumMustNameTheExpectedArchive() {
        let hash = String(repeating: "a", count: 64)
        let name = "MacTendly-0.8.1.dmg"
        #expect(MacTendlyUpdateInstaller.digest(in: Data("\(hash)  \(name)\n".utf8), archiveName: name) == hash)
        #expect(MacTendlyUpdateInstaller.digest(in: Data("\(hash)  autre.dmg\n".utf8), archiveName: name) == nil)
        #expect(MacTendlyUpdateInstaller.digest(in: Data("invalide  \(name)\n".utf8), archiveName: name) == nil)
    }

    @MainActor
    @Test func launchesCandidateAtOriginalPath() async throws {
        let sandbox = try Sandbox()
        let update = try stagedUpdate(in: sandbox)
        try await update.installAndRelaunch { url in
            #expect(url == update.installed.url)
            #expect(FileManager.default.fileExists(atPath: url.appendingPathComponent("nouveau").path))
            #expect(FileManager.default.fileExists(atPath: update.candidate.url.appendingPathComponent("original").path))
        }
        #expect(!FileManager.default.fileExists(atPath: update.work.url.path))
    }

    @MainActor
    @Test func restoresOriginalWhenLaunchFails() async throws {
        let sandbox = try Sandbox()
        let update = try stagedUpdate(in: sandbox)
        await #expect(throws: MacTendlyUpdateInstaller.Failure.relaunchFailed) {
            try await update.installAndRelaunch { _ in throw URLError(.cannotOpenFile) }
        }
        #expect(FileManager.default.fileExists(atPath: update.installed.url.appendingPathComponent("original").path))
        #expect(!FileManager.default.fileExists(atPath: update.work.url.path))
    }

    @MainActor
    @Test func keepsReplacementInPlaceWhileUserConfirms() async throws {
        let sandbox = try Sandbox()
        let update = try stagedUpdate(in: sandbox)
        try await update.installAndRelaunch { url in
            await Task.yield()
            #expect(FileManager.default.fileExists(atPath: url.appendingPathComponent("nouveau").path))
            #expect(FileManager.default.fileExists(atPath: update.candidate.url.appendingPathComponent("original").path))
        }
        #expect(!FileManager.default.fileExists(atPath: update.work.url.path))
    }

    @MainActor
    @Test func restoresOriginalWhenSystemMovesCandidateToTrash() async throws {
        let sandbox = try Sandbox()
        let update = try stagedUpdate(in: sandbox)
        let trash = URL(fileURLWithPath: sandbox.root).appendingPathComponent("corbeille")
        await #expect(throws: MacTendlyUpdateInstaller.Failure.relaunchFailed) {
            try await update.installAndRelaunch { url in
                try FileManager.default.moveItem(at: url, to: trash)
                throw URLError(.cannotOpenFile)
            }
        }
        #expect(FileManager.default.fileExists(atPath: update.installed.url.appendingPathComponent("original").path))
        #expect(FileManager.default.fileExists(atPath: trash.appendingPathComponent("nouveau").path))
    }

    private func stagedUpdate(in sandbox: Sandbox) throws -> MacTendlyUpdateInstaller.PreparedUpdate {
        let parent = URL(fileURLWithPath: sandbox.root, isDirectory: true)
        let work = try UpdateInstaller.makeWorkDirectory(in: parent)
        let original = parent.appendingPathComponent("MacTendly.app")
        let replacement = work.url.appendingPathComponent("MacTendly.app")
        try sandbox.file("MacTendly.app/original")
        try sandbox.file("\(work.url.lastPathComponent)/MacTendly.app/nouveau")
        return .init(installed: try MacTendlyUpdateInstaller.finding(for: original, in: parent),
                     candidate: try MacTendlyUpdateInstaller.finding(for: replacement, in: work.url), work: work)
    }
}
