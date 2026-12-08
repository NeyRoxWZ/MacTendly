import Darwin
import Foundation

/// Repère les préférences tierces dont la syntaxe est illisible. Un échec de lecture
/// ou un fichier en cours d'écriture ne constitue pas un diagnostic.
public struct BrokenPreferences: Sendable {
    private let directory: URL

    public init() {
        directory = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Preferences", isDirectory: true)
    }

    init(directory: URL) { self.directory = directory }

    public func scan() -> [Finding] {
        guard FileInspector.realPath(directory.path) == directory.path,
              let urls = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                                      options: [.skipsHiddenFiles]) else { return [] }
        return urls.compactMap(finding).sorted {
            $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending
        }
    }

    public func trash(_ selection: [Finding], safety: FileSafety) -> OperationReport {
        var report = OperationReport()
        var reviewed: [Finding] = []
        for selected in selection {
            guard let fresh = finding(selected.url), fresh.identity == selected.identity else {
                report.failures.append(.init(url: selected.url, reason: .changedSinceScan))
                continue
            }
            reviewed.append(fresh)
        }
        report.merge(safety.execute(reviewed, policy: .userExplicit))
        return report
    }

    private func finding(_ url: URL) -> Finding? {
        let domain = url.deletingPathExtension().lastPathComponent.lowercased()
        guard url.pathExtension.lowercased() == "plist", url.deletingLastPathComponent().path == directory.path,
              domain.split(separator: ".").count >= 3, !domain.hasPrefix("com.apple."),
              !domain.hasPrefix("group.com.apple."), !domain.hasPrefix("apple."),
              FileInspector.realPath(url.path) == url.path,
              let first = invalidIdentity(url), let second = invalidIdentity(url), first == second else { return nil }
        return Finding(url: url, ruleID: "broken-preferences", identity: second,
                       allocatedBytes: FileInspector.allocatedSize(ofSingle: url.path), risk: .manual,
                       regenerable: false, mode: .trash, preselected: false, allowedRoot: directory)
    }

    private func invalidIdentity(_ url: URL) -> FileIdentity? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var before = stat(), after = stat()
        guard fstat(fd, &before) == 0, FileInspector.kind(of: before) == .file,
              before.st_uid == geteuid(), before.st_nlink == 1, (0...16 * 1_048_576).contains(before.st_size),
              let data = try? handle.read(upToCount: Int(before.st_size) + 1) ?? Data(), data.count == before.st_size,
              fstat(fd, &after) == 0, FileInspector.identity(of: before) == FileInspector.identity(of: after),
              (try? PropertyListSerialization.propertyList(from: data, format: nil)) == nil else { return nil }
        return FileInspector.identity(of: after)
    }
}
