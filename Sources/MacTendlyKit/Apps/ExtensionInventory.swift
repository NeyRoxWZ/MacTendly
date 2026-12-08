import Darwin
import Foundation
import Security

public struct InstalledExtension: Identifiable, Sendable {
    public enum Kind: CaseIterable, Sendable {
        case preferencePane, audio, quickLook, spotlight, screenSaver, service
    }

    public enum Location: CaseIterable, Sendable {
        case user, shared, application
    }

    public var id: String { url.path }
    public let url: URL
    public let name: String
    public let kind: Kind
    public let location: Location
    public var canTrash: Bool { snapshot != nil }
    fileprivate let snapshot: Snapshot?

    fileprivate struct Snapshot: Sendable {
        let root: URL
        let bundle: FileIdentity
        let metadata: FileIdentity
    }
}

/// Inventorie les paquets tiers à leur emplacement documenté, sans charger leur code.
public struct ExtensionInventory: Sendable {
    private struct Directory: Sendable {
        let path: String
        let suffix: String
        let kind: InstalledExtension.Kind
        var vendorFolders = false
    }

    private static let standalone: [Directory] = [
        .init(path: "PreferencePanes", suffix: "prefpane", kind: .preferencePane),
        .init(path: "QuickLook", suffix: "qlgenerator", kind: .quickLook),
        .init(path: "Spotlight", suffix: "mdimporter", kind: .spotlight),
        .init(path: "Screen Savers", suffix: "saver", kind: .screenSaver),
        .init(path: "Services", suffix: "service", kind: .service),
        .init(path: "Services", suffix: "workflow", kind: .service),
        .init(path: "Application Support/Avid/Audio/Plug-Ins", suffix: "aaxplugin", kind: .audio, vendorFolders: true)
    ] + [("Components", "component"), ("VST", "vst"), ("VST3", "vst3"), ("CLAP", "clap"),
         ("HAL", "driver")].map {
        Directory(path: "Audio/Plug-Ins/" + $0.0, suffix: $0.1, kind: .audio, vendorFolders: true)
    }

    private static let embedded: [Directory] = [
        .init(path: "Contents/Library/QuickLook", suffix: "qlgenerator", kind: .quickLook),
        .init(path: "Contents/Library/Spotlight", suffix: "mdimporter", kind: .spotlight),
        .init(path: "Contents/PlugIns", suffix: "appex", kind: .quickLook)
    ]

    private static let extensionPoints: [String: InstalledExtension.Kind] = [
        "com.apple.quicklook.preview": .quickLook,
        "com.apple.quicklook.thumbnail": .quickLook,
        "com.apple.AudioUnit": .audio,
        "com.apple.AudioUnit-UI": .audio
    ]

    private let userLibrary: URL
    private let sharedLibrary: URL
    private let isAppleCode: @Sendable (URL) -> Bool

    public init() {
        self.init(userLibrary: URL(fileURLWithPath: NSHomeDirectory() + "/Library", isDirectory: true),
                  sharedLibrary: URL(fileURLWithPath: "/Library", isDirectory: true))
    }

    init(userLibrary: URL, sharedLibrary: URL, isAppleCode: @escaping @Sendable (URL) -> Bool = { ExtensionInventory.appleCode($0) }) {
        self.userLibrary = userLibrary
        self.sharedLibrary = sharedLibrary
        self.isAppleCode = isAppleCode
    }

    public func scan(applications: [InstalledApp]) -> [InstalledExtension] {
        var results = scan(Self.standalone, under: userLibrary, location: .user)
        results += scan(Self.standalone, under: sharedLibrary, location: .shared)
        for app in applications where !Self.appleIdentifier(app.bundleID) {
            if Task.isCancelled { return [] }
            let bundle = URL(fileURLWithPath: app.path, isDirectory: true)
            guard FileInspector.realPath(bundle.path) == bundle.path, !isAppleCode(bundle) else { continue }
            results += scan(Self.embedded, under: bundle, location: .application)
        }
        return results.sorted {
            let names = $0.name.localizedStandardCompare($1.name)
            return names == .orderedSame ? $0.id < $1.id : names == .orderedAscending
        }
    }

    /// Confie la mise à la Corbeille à FileSafety, après relecture de l'identité et de l'origine.
    public func trash(_ modules: [InstalledExtension], safety: FileSafety) -> OperationReport {
        var report = OperationReport()
        var findings: [Finding] = []
        for item in modules {
            guard let snapshot = item.snapshot, item.location == .user,
                  snapshot.root.path.hasPrefix(userLibrary.path + "/") else {
                report.failures.append(.init(url: item.url, reason: .outsideAllowedRoot))
                continue
            }
            guard let fresh = read(item.url, as: item.kind, location: .user, root: snapshot.root)?.snapshot,
                  fresh.bundle == snapshot.bundle, fresh.metadata == snapshot.metadata else {
                report.failures.append(.init(url: item.url, reason: .changedSinceScan))
                continue
            }
            findings.append(Finding(url: item.url, ruleID: "user-extension", identity: snapshot.bundle,
                                    allocatedBytes: FileInspector.allocatedSize(atPath: item.url.path).bytes,
                                    risk: .manual, regenerable: false, mode: .trash, preselected: false,
                                    allowedRoot: snapshot.root))
        }
        report.merge(safety.execute(findings, policy: .userExplicit))
        return report
    }

    private func scan(_ directories: [Directory], under library: URL, location: InstalledExtension.Location) -> [InstalledExtension] {
        directories.flatMap { directory -> [InstalledExtension] in
            let root = library.appendingPathComponent(directory.path, isDirectory: true)
            guard let identity = try? FileInspector.identity(atPath: root.path), identity.kind == .directory else { return [] }
            return entries(in: root, root: root, spec: directory, location: location,
                           device: identity.device, depth: directory.vendorFolders ? 2 : 0)
        }
    }

    private func entries(in folder: URL, root: URL, spec: Directory, location: InstalledExtension.Location,
                         device: Int32, depth: Int) -> [InstalledExtension] {
        guard !Task.isCancelled, FileInspector.realPath(folder.path) == folder.path,
              let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                                      options: [.skipsHiddenFiles]) else { return [] }
        return urls.flatMap { url -> [InstalledExtension] in
            guard let identity = try? FileInspector.identity(atPath: url.path), identity.kind == .directory,
                  identity.device == device else { return [] }
            let suffix = url.pathExtension.lowercased()
            if suffix == spec.suffix {
                return read(url, as: spec.kind, location: location, root: root).map { [$0] } ?? []
            }
            guard depth > 0, suffix.isEmpty else { return [] }
            return entries(in: url, root: root, spec: spec, location: location, device: device, depth: depth - 1)
        }
    }

    private func read(_ url: URL, as kind: InstalledExtension.Kind, location: InstalledExtension.Location,
                      root: URL) -> InstalledExtension? {
        guard FileInspector.realPath(url.path) == url.path,
              let bundle = try? FileInspector.identity(atPath: url.path), bundle.kind == .directory else { return nil }
        let workflow = url.pathExtension.lowercased() == "workflow"
        let plist = url.appendingPathComponent(workflow ? "Contents/document.wflow" : "Contents/Info.plist")
        guard let (info, metadata) = Self.readPlist(plist), metadata.device == bundle.device else { return nil }
        let identifier = info["CFBundleIdentifier"] as? String
        guard workflow ? info["actions"] is [Any] : identifier?.isEmpty == false,
              !Self.appleIdentifier(identifier), !isAppleCode(url) else { return nil }

        var actualKind = kind
        if url.pathExtension.lowercased() == "appex" {
            let description = info["NSExtension"] as? [String: Any]
            guard let point = description?["NSExtensionPointIdentifier"] as? String,
                  let extensionKind = Self.extensionPoints[point] else { return nil }
            actualKind = extensionKind
        }

        let ownsBundle = ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.ownerAccountID] as? NSNumber)?
            .uint32Value == geteuid()
        let snapshot = location == .user && ownsBundle
            ? InstalledExtension.Snapshot(root: root, bundle: bundle, metadata: metadata) : nil
        return InstalledExtension(url: url, name: url.deletingPathExtension().lastPathComponent,
                                  kind: actualKind, location: location, snapshot: snapshot)
    }

    static func readPlist(_ url: URL) -> ([String: Any], FileIdentity)? {
        guard FileInspector.realPath(url.path) == url.path else { return nil }
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var before = stat(), after = stat()
        guard fstat(fd, &before) == 0, FileInspector.kind(of: before) == .file,
              before.st_size <= 4 * 1_048_576,
              let data = try? file.read(upToCount: Int(before.st_size) + 1), data.count == before.st_size,
              fstat(fd, &after) == 0, FileInspector.identity(of: before) == FileInspector.identity(of: after),
              let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
        else { return nil }
        return (plist, FileInspector.identity(of: before))
    }

    private static func appleIdentifier(_ identifier: String?) -> Bool {
        let name = identifier?.lowercased()
        return name == "com.apple" || name?.hasPrefix("com.apple.") == true
    }

    private static func appleCode(_ url: URL) -> Bool {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("anchor apple" as CFString, [], &requirement) == errSecSuccess,
              let requirement else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSDoNotValidateResources), requirement) == errSecSuccess
    }
}
