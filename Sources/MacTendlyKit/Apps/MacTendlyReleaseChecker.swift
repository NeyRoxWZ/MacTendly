import Foundation

/// Consulte la dernière version publique de MacTendly sans télécharger le DMG.
public struct MacTendlyReleaseChecker: Sendable {
    public struct Release: Equatable, Sendable {
        public let version: String
        public let page: URL

        var archiveName: String { "MacTendly-\(version).dmg" }
        var archive: URL {
            URL(string: "https://github.com/NeyRoxWZ/MacTendly/releases/download/v\(version)/\(archiveName)")!
        }
    }

    private static let endpoint = URL(string: "https://api.github.com/repos/NeyRoxWZ/MacTendly/releases/latest")!

    public init() {}

    public func check(installedVersion: String) async throws -> Release? {
        let session = UpdateTransport.session(host: Self.endpoint.host)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("MacTendly", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard UpdateTransport.accepts(response, host: Self.endpoint.host), data.count < 5_000_000 else {
            throw URLError(.badServerResponse)
        }
        return try Self.update(from: data, installedVersion: installedVersion)
    }

    static func update(from data: Data, installedVersion: String) throws -> Release? {
        let latest = try JSONDecoder().decode(GitHubRelease.self, from: data)
        guard !latest.draft, !latest.prerelease else { return nil }
        let version = String(latest.tag_name.dropFirst())
        guard latest.tag_name.hasPrefix("v"), isVersion(version), isVersion(installedVersion) else {
            throw URLError(.cannotParseResponse)
        }
        guard UpdateChecker.isNewer(version, than: installedVersion) else { return nil }
        let assets = Set(latest.assets.filter { $0.state == "uploaded" }.map(\.name))
        let name = "MacTendly-\(version).dmg"
        guard assets.contains(name), assets.contains(name + ".sha256"),
              let page = URL(string: "https://github.com/NeyRoxWZ/MacTendly/releases/tag/\(latest.tag_name)") else {
            throw URLError(.resourceUnavailable)
        }
        return Release(version: version, page: page)
    }

    static func isVersion(_ version: String) -> Bool {
        let components = version.split(separator: ".", omittingEmptySubsequences: false)
        return components.count == 3 && components.allSatisfy { component in
            guard let number = Int(component), number >= 0 else { return false }
            return String(number) == component
        }
    }

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let state: String
        }
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }
}
