import Foundation
import Testing
@testable import MacTendlyKit

@Suite struct MonitorTests {
    @Test func cpuUsageIgnoresCounterOverflow() {
        let a = CPUTicks(cores: [(10, 100), (90, 100)]), b = CPUTicks(cores: [(60, 200), (5, 20)])
        #expect(b.usage(since: a) == [0.5, 0])
        #expect(b.usage(since: CPUTicks()) == [])
    }

    @Test func liveValuesArePlausible() {
        let m = MemoryUsage.now()
        #expect(m.used > 0 && m.used <= m.total)
        #expect(!CPUTicks.now().cores.isEmpty)
        #expect(MemoryUsage.top().first.map { $0.bytes > 1_000_000 && !$0.name.isEmpty } == true)
    }

    @Test func batteryHealthReadsBothLayouts() {
        #expect(BatteryInfo.health(["BatteryData": ["DesignCapacity": 4629, "NominalChargeCapacity": 4742]]) == 100)
        #expect(BatteryInfo.health(["DesignCapacity": 5000, "AppleRawMaxCapacity": 3900]) == 78)
        #expect(BatteryInfo.health([:]) == nil)
    }

    @Test func parsesBluetoothAndSpeed() {
        let json = #"{"SPBluetoothDataType":[{"device_connected":[{"Souris":{"device_batteryLevelMain":"62%"}},{"AirPods":{"device_batteryLevelLeft":"40%","device_batteryLevelRight":"35 %","device_batteryLevelCase":"5%"}},{"Clavier":{}}],"device_not_connected":[{"Casque":{}}]}]}"#
        #expect(ConnectedDevice.parse(Data(json.utf8)) == [.init(name: "AirPods", battery: 35), .init(name: "Clavier", battery: nil), .init(name: "Souris", battery: 62)])
        #expect(SpeedTest.parse(Data(#"{"dl_throughput":250000000,"ul_throughput":30000000}"#.utf8))?.download == 250_000_000)
        #expect(SpeedTest.parse(Data("erreur".utf8)) == nil)
    }

    @Test func healthReportsOnlyMeasuredIssues() {
        let ok = VolumeInfo(name: "x", path: "/", total: 500_000_000_000, available: 200_000_000_000)
        let full = VolumeInfo(name: "x", path: "/", total: 500_000_000_000, available: 5_000_000_000)
        var m = MemoryUsage()
        #expect(HealthIssue.find(volume: ok, diskHealthy: nil, memory: m, thermal: .nominal, battery: nil, protectionsOff: []).isEmpty)
        m.pressure = 4
        #expect(HealthIssue.find(volume: full, diskHealthy: false, memory: m, thermal: .serious, battery: nil, protectionsOff: [.firewall])
                == [.diskFailing, .diskFull(free: 5_000_000_000), .memory(critical: true), .hot, .protection(.firewall)])
    }

    @Test func alertsDoNotRepeatTooSoon() {
        let now = Date()
        #expect(AlertKind.trash.canRepeat(last: nil, now: now))
        #expect(!AlertKind.trash.canRepeat(last: now.addingTimeInterval(-86_400), now: now))
        #expect(AlertKind.trash.canRepeat(last: now.addingTimeInterval(-4 * 86_400), now: now))
        #expect(AlertKind.threat.canRepeat(last: now, now: now))
    }

    @Test func watcherReportsNewFiles() async throws {
        let dir = Sandbox.temporaryRoot.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let (stream, continuation) = AsyncStream<[String]>.makeStream()
        let watcher = try #require(FolderWatcher([dir.path], latency: 0.1) { continuation.yield($0) })
        try await Task.sleep(for: .milliseconds(300))
        try Data("x".utf8).write(to: dir.appendingPathComponent("outil.pkg"))
        let timeout = Task { try await Task.sleep(for: .seconds(10)); continuation.finish() }
        var seen = false
        for await paths in stream where paths.contains(where: { $0.hasSuffix("outil.pkg") }) { seen = true; break }
        timeout.cancel()
        withExtendedLifetime(watcher) {}
        #expect(seen)
    }

    @Test func unfinishedDownloadsAreNotScanned() throws {
        let dir = Sandbox.temporaryRoot.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let paths = ["a.dmg", "b.crdownload", ".cache"].map { dir.appendingPathComponent($0).path }
        for p in paths { try Data("x".utf8).write(to: URL(fileURLWithPath: p)) }
        #expect(Antivirus.worthScanning(paths + [dir.path, dir.path + "/absent.zip", paths[0]]) == [paths[0]])
    }

    @Test func cloudFindsAccountsAndLocalFiles() throws {
        let home = Sandbox.temporaryRoot.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let drive = home.appendingPathComponent("Library/CloudStorage/OneDrive-Perso")
        try FileManager.default.createDirectory(at: drive.appendingPathComponent("Dossier"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        try Data(count: 10_000).write(to: drive.appendingPathComponent("petit.bin"))
        try Data(repeating: 1, count: 900_000).write(to: drive.appendingPathComponent("Dossier/gros.bin"))
        try FileManager.default.createSymbolicLink(at: drive.appendingPathComponent("lien"), withDestinationURL: home)
        let accounts = CloudAccount.detect(home: home.path)
        #expect(accounts.map(\.provider) == [.oneDrive])
        let scan = CloudStorage.scan(accounts[0].path)
        #expect(scan.local.map(\.name) == ["gros.bin", "petit.bin"])
        // Un fichier hors iCloud n'est jamais évincé.
        #expect(!CloudStorage.evict(scan.local[0]))
        #expect(FileManager.default.fileExists(atPath: scan.local[0].path))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["MT_REAL_SCAN"] != nil)) func realMonitor() {
        print("batterie", BatteryInfo.now() as Any, "réseau", NetworkCounters.now(), "wifi", WiFi.security() as Any, "SMART", DiskHealth.isHealthy() as Any)
        print("bluetooth", ConnectedDevice.bluetooth().count, "mémoire", MemoryUsage.now(), "constats", HealthIssue.current())
    }

    /// Aller-retour iCloud réel sur un fichier témoin créé exprès : MT_ICLOUD_FILE=<chemin>. Aucun autre fichier n'est touché.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MT_ICLOUD_FILE"] != nil)) func realEvictionRoundTrip() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["MT_ICLOUD_FILE"])
        try #require((path as NSString).lastPathComponent.hasPrefix("mactendly-temoin"))
        let folder = (path as NSString).deletingLastPathComponent
        func entry() -> FileEntry? { CloudStorage.scan(folder).local.first { $0.path == path } }
        let before = MyFilesScanner.hash(path, limit: nil)
        var evicted = false
        // L'envoi vers iCloud prend un moment : tant qu'il n'est pas confirmé, le retrait doit être refusé.
        for i in 0..<60 {
            if let f = entry(), CloudStorage.evict(f) { evicted = true; print("retiré après", i * 2, "s"); break }
            try await Task.sleep(for: .seconds(2))
        }
        #expect(evicted)
        for _ in 0..<15 where entry() != nil { try await Task.sleep(for: .seconds(1)) }
        #expect(entry() == nil)
        // Lire le fichier le retélécharge.
        #expect(MyFilesScanner.hash(path, limit: nil) == before)
        #expect(entry() != nil)
    }
}
