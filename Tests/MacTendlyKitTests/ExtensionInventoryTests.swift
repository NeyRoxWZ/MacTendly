import Foundation
import Testing
@testable import MacTendlyKit

@Suite("Extensions et modules")
struct ExtensionInventoryTests {
    private func inventory(_ sandbox: Sandbox,
                           isAppleCode: @escaping @Sendable (URL) -> Bool = { _ in false }) -> ExtensionInventory {
        ExtensionInventory(userLibrary: URL(fileURLWithPath: sandbox.root + "/home/Library"),
                           sharedLibrary: URL(fileURLWithPath: sandbox.root + "/shared/Library"),
                           isAppleCode: isAppleCode)
    }

    @discardableResult
    private func bundle(_ path: String, _ sandbox: Sandbox, identifier: String = "org.example.module",
                        extra: [String: Any] = [:]) throws -> String {
        let contents = try sandbox.dir(path + "/Contents")
        var metadata = extra
        metadata["CFBundleIdentifier"] = identifier
        try write(metadata, to: contents + "/Info.plist")
        return (contents as NSString).deletingLastPathComponent
    }

    private func write(_ value: [String: Any], to path: String) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0)
        try data.write(to: URL(fileURLWithPath: path))
    }

    @Test func findsSixFamiliesAndOnlyAllowsStandalonePersonalModules() throws {
        let sandbox = try Sandbox()
        try bundle("home/Library/PreferencePanes/Pane.prefPane", sandbox)
        try bundle("home/Library/Audio/Plug-Ins/VST3/Editeur Pro/Echo.vst3", sandbox)
        try bundle("home/Library/QuickLook/Text.qlgenerator", sandbox)
        try bundle("shared/Library/Spotlight/Index.mdimporter", sandbox)
        try bundle("shared/Library/Screen Savers/Night.saver", sandbox)
        try bundle("shared/Library/Services/Send.service", sandbox, extra: ["NSServices": []])
        let workflow = try sandbox.dir("home/Library/Services/My Action.workflow/Contents")
        try write(["actions": []], to: workflow + "/document.wflow")

        let items = inventory(sandbox).scan(applications: [])
        #expect(Set(items.map(\.kind)) == Set(InstalledExtension.Kind.allCases))
        #expect(Set(items.filter(\.canTrash).map(\.name)) == ["Pane", "Echo", "Text", "My Action"])
        #expect(Set(items.filter { $0.location == .shared }.map(\.name)) == ["Index", "Night", "Send"])
    }

    @Test func ignoresAppleUnknownFilesAndSymbolicLinks() throws {
        let sandbox = try Sandbox()
        try bundle("home/Library/QuickLook/Apple.qlgenerator", sandbox, identifier: "COM.APPLE.Example")
        try bundle("shared/Library/QuickLook/AppleSigned.qlgenerator", sandbox)
        try sandbox.dir("home/Library/QuickLook/Empty.qlgenerator")
        let outside = try bundle("other/External.qlgenerator", sandbox)
        try FileManager.default.createSymbolicLink(atPath: sandbox.root + "/home/Library/QuickLook/Link.qlgenerator",
                                                  withDestinationPath: outside)
        let metadataLink = try sandbox.dir("home/Library/QuickLook/LinkedInfo.qlgenerator/Contents") + "/Info.plist"
        try FileManager.default.createSymbolicLink(atPath: metadataLink, withDestinationPath: outside + "/Contents/Info.plist")
        let resolved = try sandbox.dir("other/Screen Savers")
        try bundle("other/Screen Savers/FromElsewhere.saver", sandbox)
        try FileManager.default.createSymbolicLink(atPath: sandbox.root + "/home/Library/Screen Savers", withDestinationPath: resolved)

        let scanner = inventory(sandbox, isAppleCode: { $0.lastPathComponent == "AppleSigned.qlgenerator" })
        #expect(scanner.scan(applications: []).isEmpty)
    }

    @Test func recognizesBundledExtensionsWithoutOfferingRemoval() throws {
        let sandbox = try Sandbox()
        let app = try bundle("Apps/Fixture.app", sandbox, extra: ["CFBundleName": "Fixture"])
        let application = try #require(AppInventory.read(app))
        try bundle("Apps/Fixture.app/Contents/Library/Spotlight/Index.mdimporter", sandbox)
        for (name, point) in [("Preview", "com.apple.quicklook.preview"), ("Thumbnail", "com.apple.quicklook.thumbnail"),
                              ("Audio", "com.apple.AudioUnit-UI"), ("Other", "com.apple.FinderSync")] {
            try bundle("Apps/Fixture.app/Contents/PlugIns/\(name).appex", sandbox,
                       extra: ["NSExtension": ["NSExtensionPointIdentifier": point]])
        }
        let items = inventory(sandbox).scan(applications: [application])
        #expect(Set(items.map(\.name)) == ["Index", "Preview", "Thumbnail", "Audio"])
        #expect(items.allSatisfy { $0.location == .application && !$0.canTrash })
    }

    @Test func movesOnlyTheSelectedPersonalBundleToTheFakeTrash() throws {
        let sandbox = try Sandbox()
        let chosen = try bundle("home/Library/QuickLook/Chosen.qlgenerator", sandbox)
        let kept = try bundle("home/Library/QuickLook/Kept.qlgenerator", sandbox)
        let shared = try bundle("shared/Library/QuickLook/Shared.qlgenerator", sandbox)
        let bin = try sandbox.dir("fake-trash")
        let scanner = inventory(sandbox)
        let items = scanner.scan(applications: [])
        let selection = items.filter { $0.id == chosen || $0.id == shared }
        let safety = FileSafety(trasher: { url in
            try FileManager.default.moveItem(at: url, to: URL(fileURLWithPath: bin).appendingPathComponent(url.lastPathComponent))
        })
        let report = scanner.trash(selection, safety: safety)
        #expect(report.trashed.map(\.path) == [chosen])
        #expect(report.deleted.isEmpty)
        #expect(report.failures.map { $0.url.path } == [shared])
        #expect(sandbox.exists(bin + "/Chosen.qlgenerator/Contents/Info.plist"))
        #expect(!sandbox.exists(chosen))
        #expect(sandbox.exists(kept))
        #expect(sandbox.exists(shared))
    }

    @Test func refusesAReplacedBundleChangedMetadataAndUserExclusions() throws {
        let sandbox = try Sandbox()
        let swapped = try bundle("home/Library/QuickLook/Swapped.qlgenerator", sandbox)
        let changed = try bundle("home/Library/QuickLook/Changed.qlgenerator", sandbox)
        let excluded = try bundle("home/Library/QuickLook/Excluded.qlgenerator", sandbox)
        let scanner = inventory(sandbox)
        let original = scanner.scan(applications: [])
        try FileManager.default.moveItem(atPath: swapped, toPath: sandbox.root + "/original-bundle")
        try bundle("home/Library/QuickLook/Swapped.qlgenerator", sandbox)
        try write(["CFBundleIdentifier": "com.apple.protected"], to: changed + "/Contents/Info.plist")
        let recorder = TrashRecorder()
        let report = scanner.trash(original, safety: FileSafety(exclusions: [excluded], trasher: recorder.record))
        #expect(report.trashed.isEmpty)
        #expect(recorder.urls.isEmpty)
        #expect(Dictionary(uniqueKeysWithValues: report.failures.map { ($0.url.path, $0.reason) }) ==
                [swapped: .changedSinceScan, changed: .changedSinceScan, excluded: .excludedByUser])
    }
}
