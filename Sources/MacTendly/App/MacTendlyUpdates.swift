import MacTendlyKit
import SwiftUI

@MainActor
final class MacTendlyUpdates: ObservableObject {
    enum Result {
        case current
        case available(MacTendlyReleaseChecker.Release)
        case unavailable
    }

    static let shared = MacTendlyUpdates()
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    private static let interval: TimeInterval = 24 * 60 * 60
    private static let lastCheckKey = "mactendlyUpdates.lastSuccessfulCheck"
    private static let dismissedVersionKey = "mactendlyUpdates.dismissedVersion"

    @Published private(set) var result: Result?
    @Published private(set) var isChecking = false
    @Published private(set) var automaticOffer: MacTendlyReleaseChecker.Release?

    private let defaults = UserDefaults.standard

    func runAutomaticChecks() async {
        guard Self.version != nil else { return }
        while !Task.isCancelled {
            let lastCheck = defaults.object(forKey: Self.lastCheckKey) as? Date
            if let elapsed = lastCheck.map({ Date().timeIntervalSince($0) }),
               (0..<Self.interval).contains(elapsed) {
                try? await Task.sleep(for: .seconds(Self.interval - elapsed))
            } else {
                await check(automatically: true)
                // Réessaie après une heure si GitHub est indisponible.
                try? await Task.sleep(for: .seconds(60 * 60))
            }
        }
    }

    func check(automatically: Bool = false) async {
        guard !isChecking, let version = Self.version else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            let release = try await MacTendlyReleaseChecker().check(installedVersion: version)
            defaults.set(Date(), forKey: Self.lastCheckKey)
            result = release.map(Result.available) ?? .current
            if automaticOffer != release { automaticOffer = nil }
            if automatically, let release, release.version != defaults.string(forKey: Self.dismissedVersionKey) {
                automaticOffer = release
            }
        } catch {
            if !automatically { result = .unavailable }
        }
    }

    func dismissAutomaticOffer() {
        if let version = automaticOffer?.version { defaults.set(version, forKey: Self.dismissedVersionKey) }
        automaticOffer = nil
    }
}
