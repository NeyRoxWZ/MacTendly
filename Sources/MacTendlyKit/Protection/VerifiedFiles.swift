import CryptoKit
import Foundation

/// Mémoire des fichiers trouvés sains, pour ne pas relire ce qui n'a pas changé.
/// Aucun nom n'est gardé : seulement une empreinte du chemin et de l'état du fichier, et le jour du contrôle.
/// Au bout de 7 jours le fichier est relu, car les signatures ont évolué. L'analyse complète relit toujours tout.
struct VerifiedFiles {
    static let validDays: UInt32 = 7
    private struct Key: Hashable { let a: UInt64, b: UInt64 }
    private static let magic = Data("MTVF0001".utf8)

    private let url: URL
    /// Moteur, règles et options : un changement rend toutes les anciennes réponses inutilisables.
    private let context: String
    private let today: UInt32
    private var days: [Key: UInt32] = [:]

    init(url: URL, context: String, now: Date = .now) {
        self.url = url
        self.context = context
        today = UInt32(max(0, now.timeIntervalSince1970) / 86_400)
        guard let data = try? Data(contentsOf: url), data.prefix(8) == Self.magic, (data.count - 8) % 20 == 0 else { return }
        days.reserveCapacity((data.count - 8) / 20)
        data.withUnsafeBytes { raw in
            for o in stride(from: 8, to: raw.count, by: 20) {
                let day = raw.loadUnaligned(fromByteOffset: o + 16, as: UInt32.self)
                // Un jour futur (horloge changée) n'est pas une preuve.
                guard day <= today, today - day < Self.validDays else { continue }
                days[Key(a: raw.loadUnaligned(fromByteOffset: o, as: UInt64.self), b: raw.loadUnaligned(fromByteOffset: o + 8, as: UInt64.self))] = day
            }
        }
    }

    private func key(_ f: ScanCandidate) -> Key {
        SHA256.hash(data: Data((context + "\0" + f.stamp + "\0" + f.path).utf8)).withUnsafeBytes {
            Key(a: $0.loadUnaligned(fromByteOffset: 0, as: UInt64.self), b: $0.loadUnaligned(fromByteOffset: 8, as: UInt64.self))
        }
    }

    func contains(_ f: ScanCandidate) -> Bool { days[key(f)] != nil }
    mutating func insert(_ f: ScanCandidate) { days[key(f)] = today }

    func save() {
        var data = Self.magic
        data.reserveCapacity(8 + days.count * 20)
        for (k, day) in days {
            withUnsafeBytes(of: k.a) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: k.b) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: day) { data.append(contentsOf: $0) }
        }
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
