import Darwin
import Foundation

/// Seule porte de sortie vers le disque. Chaque élément est revalidé juste avant
/// d'agir : chemin canonique, liste de refus, exclusions, racine autorisée,
/// identité physique inchangée, même volume. En cas de doute : refus.
public struct FileSafety: Sendable {
    public typealias Trasher = @Sendable (URL) throws -> Void

    public let denyList: DenyList
    /// Chemins canoniques exclus par l'utilisateur (et tout ce qu'ils contiennent).
    public let exclusions: [String]
    private let trasher: Trasher

    public init(denyList: DenyList = DenyList(), exclusions: [String] = [],
                trasher: @escaping Trasher = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) {
        self.denyList = denyList
        self.exclusions = exclusions
        self.trasher = trasher
    }

    /// Vérifie qu'un élément peut être retiré maintenant. Ne modifie rien.
    public func validate(_ finding: Finding, policy: RemovalPolicy) throws {
        let path = finding.url.path
        // 1. Chemin absolu, sans « . » ni « .. », identique à sa forme canonique.
        // (Pas de standardizedFileURL : Foundation y réécrit /private/var en /var.)
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        guard path.hasPrefix("/"), path.count > 1, !path.hasSuffix("/"),
              !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
            throw FileSafetyError.notCanonical
        }
        let parent = finding.url.deletingLastPathComponent().path
        guard let realParent = FileInspector.realPath(parent) else { throw FileSafetyError.notFound }
        guard realParent == parent else { throw FileSafetyError.parentIsSymlink }

        // 2. Filets indépendants des règles.
        if let reason = denyList.refusal(forCanonicalPath: path, policy: policy) {
            throw FileSafetyError.protectedPath(reason)
        }
        if exclusions.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
            throw FileSafetyError.excludedByUser
        }
        let root = finding.allowedRoot.path
        guard path.hasPrefix(root == "/" ? "/" : root + "/") else { throw FileSafetyError.outsideAllowedRoot }

        // 3. Même objet qu'à l'analyse.
        let now = try FileInspector.identity(atPath: path)
        guard now.matches(finding.identity) else { throw FileSafetyError.changedSinceScan }
    }

    /// Exécute les éléments un par un ; un échec n'arrête pas les autres.
    public func execute(_ findings: [Finding], policy: RemovalPolicy) -> OperationReport {
        var report = OperationReport()
        for finding in findings.normalized() {
            do {
                try validate(finding, policy: policy)
                switch finding.mode {
                case .trash:
                    do { try trasher(finding.url) } catch { throw FileSafetyError.trashFailed(error.localizedDescription) }
                    report.trashed.append(finding.url)
                    report.trashedBytes += finding.allocatedBytes
                case .delete:
                    var freed: Int64 = 0
                    defer { report.freedBytes += freed }
                    try remove(finding, freed: &freed)
                    report.deleted.append(finding.url)
                }
                // Vérification après coup : l'élément ne doit plus exister (ou être vide s'il est conservé).
                if finding.keepContainer {
                    if let left = try? FileManager.default.contentsOfDirectory(atPath: finding.url.path), !left.isEmpty {
                        throw FileSafetyError.system(operation: "verify", errno: ENOTEMPTY)
                    }
                } else if (try? FileInspector.identity(atPath: finding.url.path))?.inode == finding.identity.inode {
                    throw FileSafetyError.system(operation: "verify", errno: EEXIST)
                }
            } catch let error as FileSafetyError {
                report.failures.append(.init(url: finding.url, reason: error))
            } catch {
                report.failures.append(.init(url: finding.url, reason: .system(operation: "unknown", errno: 0)))
            }
        }
        return report
    }

    // MARK: - Suppression par descripteurs (sans suivre les liens, sans changer de volume)

    private func remove(_ finding: Finding, freed: inout Int64) throws {
        let parent = finding.url.deletingLastPathComponent().path
        let parentFD = open(parent, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parentFD >= 0 else { throw FileSafetyError.system(operation: "open", errno: errno) }
        defer { close(parentFD) }
        try removeEntry(parentFD: parentFD, name: finding.url.lastPathComponent,
                        expected: finding.identity, device: finding.identity.device,
                        keepSelf: finding.keepContainer, freed: &freed)
    }

    private func removeEntry(parentFD: Int32, name: String, expected: FileIdentity?, device: Int32,
                             keepSelf: Bool = false, freed: inout Int64) throws {
        var st = stat()
        guard fstatat(parentFD, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else {
            throw FileSafetyError.system(operation: "fstatat", errno: errno)
        }
        guard st.st_dev == device else { throw FileSafetyError.crossesVolume }
        if let expected, !FileInspector.identity(of: st).matches(expected) { throw FileSafetyError.changedSinceScan }

        if (st.st_mode & S_IFMT) == S_IFDIR {
            let fd = openat(parentFD, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw FileSafetyError.system(operation: "openat", errno: errno) }
            var opened = stat()
            // Le dossier ouvert doit être celui qu'on vient de vérifier (pas de substitution).
            guard fstat(fd, &opened) == 0, opened.st_ino == st.st_ino, opened.st_dev == st.st_dev else {
                close(fd)
                throw FileSafetyError.changedSinceScan
            }
            guard let dir = fdopendir(fd) else { close(fd); throw FileSafetyError.system(operation: "fdopendir", errno: errno) }
            var names: [String] = []
            while let entry = readdir(dir) {
                let n = FileInspector.entryName(entry)
                if n != "." && n != ".." { names.append(n) }
            }
            do {
                for child in names {
                    try removeEntry(parentFD: dirfd(dir), name: child, expected: nil, device: device, freed: &freed)
                }
            } catch {
                closedir(dir)
                throw error
            }
            closedir(dir)
            if keepSelf { return }
            guard unlinkat(parentFD, name, AT_REMOVEDIR) == 0 else {
                throw FileSafetyError.system(operation: "rmdir", errno: errno)
            }
            freed += Int64(st.st_blocks) * 512
        } else {
            guard unlinkat(parentFD, name, 0) == 0 else { throw FileSafetyError.system(operation: "unlink", errno: errno) }
            // Un fichier encore lié ailleurs (lien physique) ne libère rien.
            if st.st_nlink <= 1 { freed += Int64(st.st_blocks) * 512 }
        }
    }
}
