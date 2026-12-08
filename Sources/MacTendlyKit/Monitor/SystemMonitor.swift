import CoreWLAN
import Darwin
import Foundation
import IOKit
import IOKit.ps

/// Compteurs du processeur depuis le démarrage, par cœur. L'occupation se déduit de deux relevés.
public struct CPUTicks: Sendable {
    public var cores: [(busy: UInt64, total: UInt64)] = []
    /// Tous cœurs réunis : apps, puis macOS.
    var user: UInt64 = 0, system: UInt64 = 0, total: UInt64 = 0

    public static func now() -> CPUTicks {
        var count: natural_t = 0, info: processor_info_array_t?, size: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &size) == KERN_SUCCESS, let info else { return CPUTicks() }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(size) * vm_size_t(MemoryLayout<integer_t>.stride)) }
        var all = CPUTicks()
        all.cores = (0..<Int(count)).map { c in
            let t = (0..<Int(CPU_STATE_MAX)).map { UInt64(UInt32(bitPattern: info[c * Int(CPU_STATE_MAX) + $0])) }
            let total = t.reduce(0, +)
            all.user += t[Int(CPU_STATE_USER)] + t[Int(CPU_STATE_NICE)]
            all.system += t[Int(CPU_STATE_SYSTEM)]
            all.total += total
            return (total - t[Int(CPU_STATE_IDLE)], total)
        }
        return all
    }

    /// Parts (0…1) des apps et de macOS depuis un relevé précédent.
    public func split(since old: CPUTicks) -> (user: Double, system: Double) {
        guard total > old.total, user >= old.user, system >= old.system else { return (0, 0) }
        let span = Double(total - old.total)
        return (Double(user - old.user) / span, Double(system - old.system) / span)
    }

    /// Occupation (0…1) de chaque cœur depuis un relevé précédent.
    public func usage(since old: CPUTicks) -> [Double] {
        guard old.cores.count == cores.count else { return [] }
        return zip(cores, old.cores).map { new, old in
            // Compteurs 32 bits : après débordement, la mesure est ignorée plutôt que fausse.
            guard new.total > old.total, new.busy >= old.busy else { return 0 }
            return min(1, Double(new.busy - old.busy) / Double(new.total - old.total))
        }
    }
}

/// Mémoire, avec les mêmes définitions que le Moniteur d'activité.
public struct MemoryUsage: Sendable {
    public var total = Int64(ProcessInfo.processInfo.physicalMemory)
    public var app: Int64 = 0
    public var wired: Int64 = 0
    public var compressed: Int64 = 0
    public var swap: Int64 = 0
    /// 1 normale, 2 élevée, 4 critique.
    public var pressure: Int32 = 1
    /// Part de la mémoire que macOS ne peut plus rendre disponible, de 0 à 100.
    public var pressurePercent: Int?
    public var used: Int64 { app + wired + compressed }

    public static func now() -> MemoryUsage {
        var m = MemoryUsage(), s = vm_statistics64(), count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &s) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        if ok == KERN_SUCCESS {
            let page = Int64(getpagesize())
            m.app = max(0, Int64(s.internal_page_count) - Int64(s.purgeable_count)) * page
            m.wired = Int64(s.wire_count) * page
            m.compressed = Int64(s.compressor_page_count) * page
        }
        var size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &m.pressure, &size, nil, 0)
        var free: Int32 = 0
        if sysctlbyname("kern.memorystatus_level", &free, &size, nil, 0) == 0, (0...100).contains(free) { m.pressurePercent = 100 - Int(free) }
        var swap = xsw_usage()
        size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 { m.swap = Int64(swap.xsu_used) }
        return m
    }

    /// Apps les plus gourmandes. Seuls les processus de l'utilisateur sont lisibles.
    public static func top(_ limit: Int = 5) -> [(name: String, bytes: Int64)] {
        var pids = [pid_t](repeating: 0, count: 8192)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var sums: [String: Int64] = [:]
        for pid in pids.prefix(Int(max(0, n))) {
            var info = rusage_info_v4()
            let r = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard r == 0 else { continue }
            var name = [UInt8](repeating: 0, count: 256)
            let length = proc_name(pid, &name, UInt32(name.count))
            guard length > 0 else { continue }
            sums[String(decoding: name.prefix(Int(length)), as: UTF8.self), default: 0] += Int64(info.ri_phys_footprint)
        }
        return sums.sorted { $0.value > $1.value }.prefix(limit).map { ($0.key, $0.value) }
    }
}

public struct BatteryInfo: Sendable {
    public let level: Int
    public let isCharging: Bool
    public let isPluggedIn: Bool
    /// Minutes restantes (décharge) ou avant la charge complète ; nil tant que macOS ne le sait pas.
    public let minutes: Int?
    public let cycles: Int?
    /// Capacité par rapport à l'origine, en %.
    public let health: Int?
    /// Cycles prévus par Apple pour cette batterie.
    public let designCycles: Int?

    /// nil sur un Mac de bureau.
    public static func now() -> BatteryInfo? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType, let current = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let minutes = d[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? -1
            let raw = registry()
            return BatteryInfo(level: current * 100 / max, isCharging: charging, isPluggedIn: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                               minutes: minutes > 0 ? minutes : nil, cycles: raw["CycleCount"] as? Int, health: health(raw),
                               designCycles: raw["DesignCycleCount9C"] as? Int)
        }
        return nil
    }

    static func health(_ raw: [String: Any]) -> Int? {
        let nested = raw["BatteryData"] as? [String: Any] ?? [:]
        func value(_ key: String) -> Int? { raw[key] as? Int ?? nested[key] as? Int }
        guard let design = value("DesignCapacity"), design > 0, let now = value("NominalChargeCapacity") ?? value("AppleRawMaxCapacity") else { return nil }
        return min(100, now * 100 / design)
    }

    private static func registry() -> [String: Any] {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return [:] }
        defer { IOObjectRelease(service) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, nil, 0) == KERN_SUCCESS else { return [:] }
        return props?.takeRetainedValue() as? [String: Any] ?? [:]
    }
}

/// Octets échangés depuis le démarrage sur les interfaces physiques (Wi-Fi, Ethernet).
public struct NetworkCounters: Sendable {
    public var received: UInt64 = 0
    public var sent: UInt64 = 0

    /// macOS remet ces compteurs à zéro tous les 4 Gio : un seul tour est rattrapé, un recul sans raison compte pour rien.
    public static func delta(_ new: UInt64, _ old: UInt64) -> UInt64 {
        if new >= old { return new - old }
        let turn: UInt64 = 1 << 32
        return old < turn && old - new > turn / 2 ? new + turn - old : 0
    }

    public static func now() -> NetworkCounters {
        var out = NetworkCounters(), mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0], length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0 else { return out }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return out }
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let m = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    // « en » seulement : un VPN (utun) compterait deux fois le même trafic.
                    if if_indextoname(UInt32(m.ifm_index), &name) != nil, name[0] == 101, name[1] == 110 {
                        out.received += m.ifm_data.ifi_ibytes
                        out.sent += m.ifm_data.ifi_obytes
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        return out
    }
}

public enum WiFi {
    public enum Security: Sendable { case secure, weak, open }
    /// nil : Wi-Fi éteint, non connecté ou type inconnu. Le nom du réseau n'est pas lu (il exigerait la localisation).
    public static func security() -> Security? {
        guard let i = CWWiFiClient.shared().interface(), i.powerOn(), i.wlanChannel() != nil else { return nil }
        switch i.security() {
        case .none: return .open
        case .WEP, .dynamicWEP, .wpaPersonal, .wpaEnterprise: return .weak
        case .unknown: return nil
        default: return .secure
        }
    }
}

/// Débit mesuré par l'outil d'Apple, en bits par seconde.
public struct SpeedTest: Sendable {
    public let download: Double
    public let upload: Double

    public static func run() -> SpeedTest? { parse(Data(Tool.run("/usr/bin/networkQuality", ["-c"]).output.utf8)) }

    static func parse(_ data: Data) -> SpeedTest? {
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = (j["dl_throughput"] as? NSNumber)?.doubleValue, let u = (j["ul_throughput"] as? NSNumber)?.doubleValue, d > 0 else { return nil }
        return SpeedTest(download: d, upload: u)
    }
}

/// Appareil Bluetooth connecté. Batterie seulement si l'appareil la communique.
public struct ConnectedDevice: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let battery: Int?

    public static func bluetooth() -> [ConnectedDevice] {
        parse(Data(Tool.run("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"]).output.utf8))
    }

    static func parse(_ data: Data) -> [ConnectedDevice] {
        let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return (root?["SPBluetoothDataType"] as? [[String: Any]] ?? []).flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }.flatMap { $0 }.map { name, value in
            // Écouteurs : le plus faible des deux, le boîtier ne compte pas.
            let levels = (value as? [String: Any] ?? [:]).filter { $0.key.hasPrefix("device_batteryLevel") && $0.key != "device_batteryLevelCase" }
                .compactMap { Int(String(describing: $0.value).filter(\.isNumber)) }
            return ConnectedDevice(name: name, battery: levels.min())
        }
        .sorted { $0.name < $1.name }
    }
}

public enum DiskHealth {
    /// Verdict du disque lui-même (SMART). nil si le disque ne le communique pas.
    public static func isHealthy() -> Bool? {
        let plist = try? PropertyListSerialization.propertyList(from: Data(Tool.run("/usr/sbin/diskutil", ["info", "-plist", "/"]).output.utf8), format: nil)
        switch (plist as? [String: Any])?["SMARTStatus"] as? String {
        case "Verified": return true
        case "Failing": return false
        default: return nil
        }
    }
}

/// Constats mesurés sur l'état du Mac : pas de note globale inventée.
public enum HealthIssue: Hashable, Sendable {
    case diskFull(free: Int64), diskFailing, memory(critical: Bool), hot, battery(health: Int), protection(SystemProtection)

    /// `protections` : celles qui sont réellement désactivées (« non vérifiable » n'est pas un constat).
    public static func find(volume: VolumeInfo?, diskHealthy: Bool?, memory: MemoryUsage, thermal: ProcessInfo.ThermalState, battery: BatteryInfo?, protectionsOff: [SystemProtection]) -> [HealthIssue] {
        var out: [HealthIssue] = []
        if diskHealthy == false { out.append(.diskFailing) }
        if let v = volume, v.total > 0, v.available < min(v.total / 10, 20_000_000_000) { out.append(.diskFull(free: v.available)) }
        if memory.pressure >= 2 { out.append(.memory(critical: memory.pressure >= 4)) }
        if thermal == .serious || thermal == .critical { out.append(.hot) }
        if let h = battery?.health, h < 80 { out.append(.battery(health: h)) }
        return out + protectionsOff.map { .protection($0) }
    }

    /// Lance quelques outils système : à appeler hors du fil principal.
    public static func current() -> [HealthIssue] {
        find(volume: VolumeInfo.mounted().first { $0.path == "/" }, diskHealthy: DiskHealth.isHealthy(), memory: .now(), thermal: ProcessInfo.processInfo.thermalState,
             battery: .now(), protectionsOff: SystemProtection.allCases.filter { $0.isOn() == false })
    }
}
