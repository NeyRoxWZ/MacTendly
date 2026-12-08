import CryptoKit
import Foundation
import Testing
@testable import MacTendlyKit

@Suite("UpdateInstaller")
struct UpdateInstallerTests {
    /// Fausse app signée ad hoc (donc sans Team ID).
    private func fakeApp(_ dir: String, id: String, version: String) throws -> String {
        let app = dir + "/Fake.app"
        try FileManager.default.createDirectory(atPath: app + "/Contents/MacOS", withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: app + "/Contents/MacOS/Fake")
        let info = ["CFBundleIdentifier": id, "CFBundleExecutable": "Fake", "CFBundleShortVersionString": version,
                    "CFBundleVersion": version, "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: URL(fileURLWithPath: app + "/Contents/Info.plist"))
        #expect(UpdateInstaller.run("/usr/bin/codesign", ["--force", "--sign", "-", app]) == 0)
        return app
    }

    private func update(_ app: String) throws -> AppUpdate {
        AppUpdate(app: try #require(AppInventory.read(app)), latest: "9.0", source: .sparkle, link: nil,
                  download: URL(string: "https://example.invalid/Fake.zip"))
    }

    @Test func eddsaSignatureVerification() throws {
        let s = try Sandbox()
        let file = try s.file("archive.zip", bytes: 50_000)
        let key = Curve25519.Signing.PrivateKey()
        let sig = try key.signature(for: Data(contentsOf: URL(fileURLWithPath: file))).base64EncodedString()
        let pub = key.publicKey.rawRepresentation.base64EncodedString()
        #expect(UpdateInstaller.verifyEdDSA(file: URL(fileURLWithPath: file), signature: sig, publicKey: pub))
        #expect(!UpdateInstaller.verifyEdDSA(file: URL(fileURLWithPath: file), signature: sig,
                                             publicKey: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()))
        try Data(repeating: 9, count: 50_000).write(to: URL(fileURLWithPath: file)) // fichier modifié
        #expect(!UpdateInstaller.verifyEdDSA(file: URL(fileURLWithPath: file), signature: sig, publicKey: pub))
    }

    @Test func refusesUpdateWithoutPublisherTeamID() throws {
        let s = try Sandbox()
        let installed = try fakeApp(s.root + "/installed", id: "com.acme.fake", version: "1.0")
        let newer = try fakeApp(s.root + "/newer", id: "com.acme.fake", version: "2.0")
        let zip = s.root + "/Fake.zip"
        #expect(UpdateInstaller.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", newer, zip]) == 0)
        let installer = UpdateInstaller(workRoot: URL(fileURLWithPath: s.root + "/work"))
        let work = URL(fileURLWithPath: s.root + "/work/1")
        #expect(throws: UpdateInstaller.Failure.self) {
            try installer.prepare(archive: URL(fileURLWithPath: zip), update: update(installed), in: work)
        }
        #expect(FileManager.default.fileExists(atPath: installed), "l'app installée n'est jamais touchée en cas de refus")
    }

    @Test func requiresEdSignatureWhenAppDeclaresKey() throws {
        let s = try Sandbox()
        let installed = try fakeApp(s.root + "/installed", id: "com.acme.fake", version: "1.0")
        let plist = URL(fileURLWithPath: installed + "/Contents/Info.plist")
        var info = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil) as? [String: String])
        info["SUPublicEDKey"] = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
        let zip = try s.file("Fake.zip", bytes: 1000)
        let installer = UpdateInstaller(workRoot: URL(fileURLWithPath: s.root + "/work"))
        #expect(throws: UpdateInstaller.Failure.badSignature) {
            try installer.prepare(archive: URL(fileURLWithPath: zip), update: update(installed),
                                  in: URL(fileURLWithPath: s.root + "/work/1"))
        }
    }

    @Test func homebrewChecksumDoesNotReplacePublisherVerification() throws {
        let s = try Sandbox()
        let installed = try fakeApp(s.root + "/installed", id: "org.example.fake", version: "1.0")
        let candidate = try fakeApp(s.root + "/candidate", id: "org.example.fake", version: "2.0")
        let archive = URL(fileURLWithPath: s.root + "/Fake.zip")
        try #require(UpdateInstaller.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", candidate, archive.path]) == 0)
        let digest = SHA256.hash(data: try Data(contentsOf: archive)).map { String(format: "%02x", $0) }.joined()
        let app = try #require(AppInventory.read(installed))
        let update = AppUpdate(app: app, latest: "2.0", source: .homebrew, link: nil,
                               download: URL(string: "https://example.invalid/Fake.zip"), sha256: digest)
        let work = URL(fileURLWithPath: s.root + "/work")
        #expect(throws: UpdateInstaller.Failure.teamMismatch(expected: nil, found: nil)) {
            try UpdateInstaller(workRoot: work).prepare(archive: archive, update: update, in: work)
        }
        #expect(AppInventory.read(installed)?.version == "1.0")
    }

    @Test func replaceMovesOldToTrashAndInstallsNew() throws {
        let s = try Sandbox()
        let installed = try fakeApp(s.root + "/Applications", id: "com.acme.fake", version: "1.0")
        let candidate = try fakeApp(s.root + "/candidate", id: "com.acme.fake", version: "2.0")
        let unrelated = try s.file("Applications/.Fake.app.mactendly-new")
        let trashDir = s.root + "/trash"
        try FileManager.default.createDirectory(atPath: trashDir, withIntermediateDirectories: true)
        // Corbeille simulée : le test ne touche pas à la vraie Corbeille.
        let installer = UpdateInstaller(workRoot: URL(fileURLWithPath: s.root + "/work")) { url in
            let dest = URL(fileURLWithPath: trashDir).appendingPathComponent(url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: dest)
            return dest
        }
        try installer.replace(installed: URL(fileURLWithPath: installed), with: URL(fileURLWithPath: candidate))
        #expect(AppInventory.read(installed)?.version == "2.0")
        #expect(AppInventory.read(trashDir + "/Fake.app")?.version == "1.0", "l'ancienne version est restaurable")
        #expect(s.exists(unrelated))
    }
}

/// MT_REAL_SCAN=1 swift test --filter realUpdateDryRun — télécharge et vérifie, ne remplace rien.
@Suite("RealUpdate", .enabled(if: ProcessInfo.processInfo.environment["MT_REAL_SCAN"] == "1"))
struct RealUpdateTests {
    @Test func realUpdateDryRun() async {
        let updates = await UpdateChecker().check(AppInventory().scan()).filter(\.isInstallable)
        print("MAJ installables: \(updates.map { "\($0.app.name) \($0.app.version)→\($0.latest)" })")
        for u in updates {
            do {
                let v = try await UpdateInstaller().dryRun(u)
                print("MAJ \(u.app.name) : vérifiée \(v), signature EdDSA=\(u.edSignature != nil)")
            } catch {
                print("MAJ \(u.app.name) : refusée \(error)")
            }
            #expect(AppInventory.read(u.app.path)?.version == u.app.version, "app installée inchangée")
        }
    }
}
