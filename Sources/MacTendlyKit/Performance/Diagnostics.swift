import Darwin
import Foundation
import IOKit

/// Une mesure instantanée. Aucune conclusion n'est tirée d'une seule mesure.
public struct PerformanceSample: Sendable {
    /// Pourcentage d'un cœur, par nom de processus.
    public var processes: [String: Double] = [:]
    /// 1 normal, 2 élevée, 4 critique (macOS).
    public var memoryPressure: Int32 = 1
    public var swapUsed: UInt64 = 0
    public var thermal: ProcessInfo.ThermalState = .nominal
    /// Octets lus + écrits depuis le démarrage.
    public var diskBytes: UInt64 = 0
    public var date = Date()

    public init() {}

    public static func now() -> PerformanceSample {
        var s = PerformanceSample()
        for line in Tool.run("/bin/ps", ["-Aceo", "pcpu=,comm="]).output.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 1)
            // ps suit la langue du système : « 12,5 » en français.
            guard parts.count == 2, let cpu = Double(parts[0].replacingOccurrences(of: ",", with: ".")) else { continue }
            s.processes[String(parts[1]).trimmingCharacters(in: .whitespaces), default: 0] += cpu
        }
        var size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &s.memoryPressure, &size, nil, 0)
        var swap = xsw_usage()
        size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 { s.swapUsed = swap.xsu_used }
        s.thermal = ProcessInfo.processInfo.thermalState
        s.diskBytes = diskBytes()
        return s
    }

    private static func diskBytes() -> UInt64 {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &it) == KERN_SUCCESS else { return 0 }
        defer { IOObjectRelease(it) }
        var total: UInt64 = 0
        while case let service = IOIteratorNext(it), service != 0 {
            let stats = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, nil, 0)?.takeRetainedValue() as? [String: Any]
            total += (stats?["Bytes (Read)"] as? UInt64 ?? 0) + (stats?["Bytes (Write)"] as? UInt64 ?? 0)
            IOObjectRelease(service)
        }
        return total
    }
}

/// Cause probable d'un ralentissement, avec la mesure qui la fonde.
public enum Diagnosis: Hashable, Sendable {
    case busyProcess(name: String, percent: Int)
    case memoryPressure(critical: Bool, swap: UInt64)
    case hot
    case diskBusy(bytesPerSecond: UInt64)
    case diskFull(free: Int64)

    /// Règles fixes sur la durée : une condition doit tenir dans au moins 70 % des mesures.
    public static func analyze(_ samples: [PerformanceSample], free: Int64, total: Int64) -> [Diagnosis] {
        guard samples.count >= 3, let first = samples.first, let last = samples.last else { return [] }
        func lasting(_ test: (PerformanceSample) -> Bool) -> Bool { Double(samples.filter(test).count) >= 0.7 * Double(samples.count) }
        var out: [Diagnosis] = []
        for name in Set(samples.flatMap(\.processes.keys)).subtracting(["kernel_task"]) where lasting({ $0.processes[name, default: 0] >= 80 }) {
            out.append(.busyProcess(name: name, percent: Int(samples.reduce(0) { $0 + $1.processes[name, default: 0] } / Double(samples.count))))
        }
        out.sort { if case .busyProcess(_, let a) = $0, case .busyProcess(_, let b) = $1 { a > b } else { false } }
        if lasting({ $0.memoryPressure >= 2 }) { out.append(.memoryPressure(critical: lasting { $0.memoryPressure >= 4 }, swap: last.swapUsed)) }
        if lasting({ $0.thermal == .serious || $0.thermal == .critical }) { out.append(.hot) }
        let seconds = last.date.timeIntervalSince(first.date)
        if seconds > 0, last.diskBytes > first.diskBytes {
            let rate = UInt64(Double(last.diskBytes - first.diskBytes) / seconds)
            if rate > 200_000_000 { out.append(.diskBusy(bytesPerSecond: rate)) }
        }
        if total > 0, free < min(total / 10, 20_000_000_000) { out.append(.diskFull(free: free)) }
        return out
    }
}

/// App qui a planté récemment, d'après les rapports de macOS.
public struct CrashSummary: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let count: Int
    public let last: Date

    public static func recent(in dir: String = NSHomeDirectory() + "/Library/Logs/DiagnosticReports", days: Double = 30) -> [CrashSummary] {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss.SS Z"
        var dates: [String: [Date]] = [:]
        for folder in [dir, dir + "/Retired"] {
            for file in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where file.hasSuffix(".ips") {
                // La première ligne est un en-tête JSON ; 309 = plantage d'app. Le reste n'est pas lu.
                guard let h = FileHandle(forReadingAtPath: folder + "/" + file), let head = try? h.read(upToCount: 4096),
                      let line = head.split(separator: 0x0A).first,
                      let json = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                      json["bug_type"] as? String == "309", let name = json["app_name"] as? String,
                      let date = (json["timestamp"] as? String).flatMap(fmt.date(from:)),
                      date > Date().addingTimeInterval(-days * 86_400) else { continue }
                dates[name, default: []].append(date)
            }
        }
        return dates.map { CrashSummary(name: $0.key, count: $0.value.count, last: $0.value.max()!) }.sorted { $0.count > $1.count }
    }
}
