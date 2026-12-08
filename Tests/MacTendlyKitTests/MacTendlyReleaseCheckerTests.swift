import Foundation
import Testing
@testable import MacTendlyKit

struct MacTendlyReleaseCheckerTests {
    @Test func findsNewerPublicReleaseWithDownload() throws {
        let update = try MacTendlyReleaseChecker.update(from: payload(tag: "v0.10.0"), installedVersion: "0.8.0")
        let release = try #require(update)
        #expect(release.version == "0.10.0")
        #expect(release.page.absoluteString == "https://github.com/NeyRoxWZ/MacTendly/releases/tag/v0.10.0")
    }

    @Test(arguments: ["v0.7.0", "v0.8.0"])
    func ignoresOlderAndCurrentVersions(tag: String) throws {
        #expect(try MacTendlyReleaseChecker.update(from: payload(tag: tag), installedVersion: "0.8.0") == nil)
    }

    @Test func ignoresDraftsAndPrereleases() throws {
        let draft = try payload(tag: "v0.9.0", draft: true)
        let prerelease = try payload(tag: "v0.9.0-beta.1", prerelease: true)
        #expect(try MacTendlyReleaseChecker.update(from: draft, installedVersion: "0.8.0") == nil)
        #expect(try MacTendlyReleaseChecker.update(from: prerelease, installedVersion: "0.8.0") == nil)
    }

    @Test func rejectsInvalidAndIncompleteReleases() throws {
        let malformed = try payload(tag: "v0.9/0")
        let incomplete = try payload(tag: "v0.9.0", assetState: "starter")
        #expect(throws: URLError(.cannotParseResponse)) {
            try MacTendlyReleaseChecker.update(from: malformed, installedVersion: "0.8.0")
        }
        #expect(throws: URLError(.resourceUnavailable)) {
            try MacTendlyReleaseChecker.update(from: incomplete, installedVersion: "0.8.0")
        }
    }

    private func payload(tag: String, draft: Bool = false, prerelease: Bool = false, assetState: String = "uploaded") throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "tag_name": tag,
            "draft": draft,
            "prerelease": prerelease,
            "assets": [
                ["name": "MacTendly-\(tag.dropFirst()).dmg", "state": assetState],
                ["name": "MacTendly-\(tag.dropFirst()).dmg.sha256", "state": "uploaded"],
            ],
        ])
    }
}
