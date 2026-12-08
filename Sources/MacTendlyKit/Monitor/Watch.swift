import CoreServices
import Foundation

/// Alertes facultatives. Les identifiants sont stables : les préférences en dépendent.
public enum AlertKind: String, CaseIterable, Sendable {
    case scanReminder, trash, deviceBattery, memory, diskSpace, appTrashed, threat, externalDrive

    /// Délai minimal entre deux alertes du même type. Une menace est toujours signalée.
    public var interval: TimeInterval {
        switch self {
        case .threat, .appTrashed, .externalDrive: 0
        case .deviceBattery, .memory: 6 * 3600
        case .scanReminder, .trash, .diskSpace: 3 * 86_400
        }
    }

    public func canRepeat(last: Date?, now: Date = Date()) -> Bool { last.map { now.timeIntervalSince($0) >= interval } ?? true }
}

/// Prévient quand un fichier change dans les dossiers suivis (FSEvents : aucune activité entre deux changements).
public final class FolderWatcher: @unchecked Sendable {
    private var stream: FSEventStreamRef?
    /// Détenu par le flux lui-même : reste valide si un évènement arrive pendant l'arrêt.
    private final class Box { let handler: @Sendable ([String]) -> Void; init(_ h: @escaping @Sendable ([String]) -> Void) { handler = h } }
    private let queue = DispatchQueue(label: "app.mactendly.watch", qos: .utility)

    public init?(_ paths: [String], latency: TimeInterval = 2, handler: @escaping @Sendable ([String]) -> Void) {
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passRetained(Box(handler)).toOpaque(), retain: nil,
                                           release: { $0.map { Unmanaged<Box>.fromOpaque($0).release() } }, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, paths, _, _ in
            guard let info else { return }
            Unmanaged<Box>.fromOpaque(info).takeUnretainedValue().handler(unsafeBitCast(paths, to: NSArray.self) as? [String] ?? [])
        }
        let flags = UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents)
        guard let s = FSEventStreamCreate(nil, callback, &context, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, flags) else { return nil }
        stream = s
        FSEventStreamSetDispatchQueue(s, queue)
        guard FSEventStreamStart(s) else { return nil }
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}

extension Antivirus {
    /// Fichiers changés à analyser : terminés, encore présents, et d'un type qui peut porter un programme malveillant.
    public static func worthScanning(_ paths: [String]) -> [String] {
        Set(paths).filter { path in
            let name = (path as NSString).lastPathComponent
            guard !name.hasPrefix("."), !["crdownload", "download", "part", "partial", "tmp"].contains((path as NSString).pathExtension.lowercased()) else { return false }
            var dir: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &dir) && !dir.boolValue
        }
        .sorted()
    }
}
