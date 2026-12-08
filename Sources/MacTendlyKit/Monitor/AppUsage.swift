import Darwin
import Foundation

/// Mémoire et temps de processeur d'une app, processus auxiliaires compris. Seuls les processus de l'utilisateur sont lisibles.
public struct AppUsage: Identifiable, Sendable {
    public var id: String { path }
    /// Chemin du paquet .app.
    public let path: String
    public internal(set) var memory: Int64 = 0
    /// Temps de processeur cumulé, en secondes.
    public internal(set) var cpuSeconds = 0.0

    public static func now() -> [String: AppUsage] {
        var pids = [pid_t](repeating: 0, count: 8192)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        var apps: [String: AppUsage] = [:]
        var buffer = [UInt8](repeating: 0, count: 4096)
        for pid in pids.prefix(Int(max(0, n))) {
            let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
            guard length > 0, let path = outerApp(String(decoding: buffer.prefix(Int(length)), as: UTF8.self)) else { continue }
            var info = rusage_info_v4()
            let r = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard r == 0 else { continue }
            var app = apps[path] ?? AppUsage(path: path)
            app.memory += Int64(info.ri_phys_footprint)
            app.cpuSeconds += Double(info.ri_user_time + info.ri_system_time) * Double(base.numer) / Double(base.denom) / 1e9
            apps[path] = app
        }
        return apps
    }

    /// « /Applications/X.app/…/Aide.app/… » appartient à X.app.
    static func outerApp(_ executable: String) -> String? {
        executable.range(of: ".app/").map { String(executable[..<$0.lowerBound]) + ".app" }
    }
}

extension SpeedTest {
    public enum Use: CaseIterable, Sendable { case messaging, audioCalls, music, videoCalls, hdVideo, fourKVideo }

    /// Usages confortables à ce débit, selon les besoins courants annoncés par les services (en Mbit/s, réception puis envoi).
    public var uses: [Use] {
        let needs: [(Use, Double, Double)] = [(.fourKVideo, 25, 0), (.hdVideo, 5, 0), (.videoCalls, 4, 4), (.music, 1, 0), (.audioCalls, 0.1, 0.1), (.messaging, 0.05, 0.05)]
        return needs.filter { download >= $0.1 * 1e6 && upload >= $0.2 * 1e6 }.map(\.0)
    }
}
