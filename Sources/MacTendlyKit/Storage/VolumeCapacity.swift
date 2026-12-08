import Foundation

/// Distingue l'espace libre au niveau du système de fichiers de la capacité que
/// macOS estime pouvoir rendre disponible pour des données importantes.
public struct VolumeCapacity: Hashable, Sendable {
    public let total: Int64
    public let free: Int64?
    public let availableForImportantUsage: Int64?
    public var used: Int64? { free.map { total - $0 } }

    public var potentiallyReclaimable: Int64? {
        guard let free, let availableForImportantUsage, availableForImportantUsage >= free else { return nil }
        return availableForImportantUsage - free
    }

    init(total: Int64, free: Int64?, availableForImportantUsage: Int64?) {
        self.total = max(0, total)
        func valid(_ bytes: Int64?) -> Int64? {
            guard total > 0, let bytes, bytes >= 0 else { return nil }
            return min(bytes, total)
        }
        self.free = valid(free)
        self.availableForImportantUsage = valid(availableForImportantUsage)
    }

    static func freeSpace(at path: String) -> Int64? {
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: path)
        return (attributes?[.systemFreeSize] as? NSNumber)?.int64Value
    }
}
