import Foundation

public enum CompletionCue: Sendable {
    case scan, cleanup

    public func soundURL(enabled: Bool, completed: Bool) -> URL? {
        soundURL(enabled: enabled, completed: completed, directory: URL(fileURLWithPath: "/System/Library/Sounds", isDirectory: true))
    }

    func soundURL(enabled: Bool, completed: Bool, directory: URL) -> URL? {
        guard enabled, completed else { return nil }
        let url = directory.appendingPathComponent(self == .scan ? "Tink.aiff" : "Pop.aiff")
        guard (try? FileInspector.identity(atPath: url.path))?.kind == .file else { return nil }
        return url
    }
}
