import AppKit
import MacTendlyKit
import SwiftUI

@MainActor
final class CloudModel: ObservableObject {
    enum Phase { case start, scanning, results }
    static let largeThreshold: Int64 = 50 * 1_048_576

    @Published private(set) var phase: Phase = .start
    @Published private(set) var accounts: [CloudAccount] = []
    @Published private(set) var account: CloudAccount?
    @Published private(set) var scan = CloudScan()
    @Published var largeOnly = false
    @Published var selected: Set<String> = []
    @Published private(set) var isWorking = false
    @Published private(set) var message: String?
    @Published private(set) var fullDiskAccess = PermissionProbe.fullDiskAccess()
    private var task: Task<Void, Never>?

    /// Sans accès complet au disque, lire ces dossiers ouvrirait une fenêtre d'autorisation.
    func detect() {
        fullDiskAccess = PermissionProbe.fullDiskAccess()
        accounts = fullDiskAccess == .granted ? CloudAccount.detect() : []
    }

    func startScan(_ account: CloudAccount, exclusions: [String]) {
        self.account = account
        phase = .scanning
        selected = []
        message = nil
        load(account, exclusions, playSound: true)
    }

    private func load(_ account: CloudAccount, _ exclusions: [String], playSound: Bool = false) {
        let model = self
        task = Task.detached(priority: .userInitiated) {
            var found = CloudStorage.scan(account.path)
            found.local.removeAll { f in exclusions.contains { f.path == $0 || f.path.hasPrefix($0 + "/") } }
            let final = found
            await MainActor.run {
                model.scan = final
                model.selected.formIntersection(final.local.map(\.path))
                model.phase = .results
                CompletionSound.play(.scan, completed: !Task.isCancelled && !final.cancelled, requested: playSound)
            }
        }
    }

    func stop() { task?.cancel() }
    func restart() { phase = .start }

    var files: [FileEntry] { largeOnly ? scan.local.filter { $0.size >= Self.largeThreshold } : scan.local }
    var selectedBytes: Int64 { scan.local.reduce(0) { $0 + (selected.contains($1.path) ? $1.size : 0) } }

    /// iCloud seulement : macOS réserve cette action aux apps des autres services.
    func evictSelection(exclusions: [String]) async {
        guard let account, account.provider == .iCloud else { return }
        let files = scan.local.filter { selected.contains($0.path) }
        isWorking = true
        let done = await Task.detached { files.filter { CloudStorage.evict($0) } }.value
        isWorking = false
        selected = []
        if !done.isEmpty { try? ActivityLog().append(ActivityEntry(module: AppSection.cloud.rawValue, report: OperationReport(), tasks: done.count)) }
        CompletionSound.play(.cleanup, completed: !done.isEmpty)
        message = done.count == files.count ? String(localized: "\(done.count) fichiers retirés de ce Mac (\(Bytes.string(done.reduce(0) { $0 + $1.size }))). Ils restent dans iCloud.")
            : String(localized: "\(done.count) fichiers retirés sur \(files.count). Les autres sont gardés : leur envoi vers iCloud n'est pas confirmé, ou macOS a refusé.")
        load(account, exclusions)
    }
}

/// Nettoyage cloud : choisir un service, voir ce qu'il occupe ici, retirer les copies locales.
struct CloudView: View {
    @ObservedObject var model: CloudModel
    @EnvironmentObject private var exclusions: ExclusionStore
    @State private var confirming = false
    @State private var showsPrivacy = false

    var body: some View {
        Group {
            switch model.phase {
            case .start: start
            case .scanning:
                ZStack(alignment: .bottom) {
                    ModuleStage(art: .cloud, title: "Lecture du dossier cloud…", subtitle: "Aucun fichier n'est téléchargé.", capabilities: []) { ProgressView().controlSize(.small) }
                    RoundActionButton(title: "Stop", prominent: false) { model.stop() }
                }
            case .results: results
            }
        }
        .onAppear { model.detect() }
        .restartBar(model.phase == .results) { model.restart() }
    }

    private var start: some View {
        ModuleStage(art: .cloud, title: "Nettoyage cloud", subtitle: "Voyez la place que vos fichiers en ligne prennent sur ce Mac, sans mot de passe ni connexion.", capabilities: [], emblemFooter: AnyView(privacyNotice)) {
            if model.fullDiskAccess != .granted {
                FullDiskAccessBanner()
            } else if model.accounts.isEmpty {
                Text("Aucun service cloud détecté sur ce Mac.").font(Theme.Typo.body).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    ForEach(model.accounts) { account in
                        Button { model.startScan(account, exclusions: exclusions.paths) } label: {
                            let name = model.accounts.filter { $0.provider == account.provider }.count > 1
                                ? URL(fileURLWithPath: account.path).lastPathComponent
                                : account.provider.name
                            Label("Analyser \(name)", systemImage: symbol(account.provider))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(WindowButtonStyle(width: 320, height: 44))
                    }
                }
            }
        }
    }

    private var privacyNotice: some View {
        HStack(spacing: Theme.Spacing.s) {
            Label("Lecture locale", systemImage: "internaldrive")
            Button("Confidentialité du nettoyage cloud", systemImage: "info.circle") { showsPrivacy.toggle() }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .help("Rien n’est envoyé ni téléchargé pendant l’analyse.")
                .popover(isPresented: $showsPrivacy) {
                    Text("Rien n’est envoyé ni téléchargé pendant l’analyse.")
                        .padding(Theme.Spacing.m)
                        .frame(width: 240)
                }
        }
        .font(Theme.Typo.caption)
        .foregroundStyle(.secondary)
    }

    private func symbol(_ provider: CloudAccount.Provider) -> String {
        switch provider {
        case .iCloud: "icloud"
        case .googleDrive: "externaldrive.connected.to.line.below"
        case .oneDrive: "cloud"
        case .dropbox: "shippingbox"
        }
    }

    private var isICloud: Bool { model.account?.provider == .iCloud }

    private var results: some View {
        let files = model.files
        return VStack(spacing: 0) {
            ScrollingPage(title: "\(Bytes.string(model.scan.localBytes)) sur ce Mac",
                          subtitle: "\(model.account?.provider.name ?? "") : \(model.scan.local.count) fichiers présents ici, \(model.scan.onlineOnly) en ligne seulement.") {
                Picker("Afficher", selection: $model.largeOnly) {
                    Text("Tous les fichiers").tag(false)
                    Text("Plus de 50 Mo").tag(true)
                }
                .menuSurface()
            } content: {
                if model.scan.cancelled { Text("Analyse interrompue : résultats partiels.").font(Theme.Typo.caption) }
                if model.scan.notListed > 0 {
                    Text("\(model.scan.notListed) dossiers restés en ligne n'ont pas été ouverts, pour ne rien télécharger.").font(Theme.Typo.caption).foregroundStyle(.secondary)
                }
                if !isICloud {
                    Text("macOS ne laisse que l'app du service retirer ses copies locales. Affichez le fichier dans le Finder, puis clic droit > Supprimer le téléchargement.")
                        .font(Theme.Typo.caption).foregroundStyle(.secondary)
                }
                if files.isEmpty {
                    ContentUnavailableView("Aucun fichier à afficher", systemImage: "icloud")
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(files) { file in
                            row(file).padding(.vertical, Theme.Spacing.s)
                            Divider()
                        }
                    }
                }
            }
            if let m = model.message { Label(m, systemImage: "info.circle").font(Theme.Typo.caption).padding(Theme.Spacing.s) }
            if isICloud {
                Divider()
                HStack {
                    Button("Tout") { model.selected.formUnion(files.map(\.path)) }.buttonStyle(.plain).foregroundStyle(Theme.link)
                    Button("Rien") { model.selected = [] }.buttonStyle(.plain).foregroundStyle(Theme.link)
                    Spacer()
                    Text("\(model.selected.count) fichiers sélectionnés | \(Bytes.string(model.selectedBytes))").font(Theme.Typo.body)
                    Spacer()
                    if model.isWorking { ProgressView().controlSize(.small) }
                    Button("Retirer de ce Mac") { confirming = true }.primaryAction().disabled(model.selected.isEmpty || model.isWorking)
                }
                .padding(.horizontal, Theme.Spacing.l).padding(.vertical, Theme.Spacing.s)
            }
        }
        .frame(maxWidth: Theme.Layout.contentWidth)
        .frame(maxWidth: .infinity)
        .confirmationDialog("Retirer \(model.selected.count) fichiers de ce Mac ?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Retirer de ce Mac") { Task { await model.evictSelection(exclusions: exclusions.paths) } }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Ils restent dans iCloud et se téléchargent à l'ouverture. Sans Internet, ils ne seront plus accessibles.")
        }
    }

    private func row(_ f: FileEntry) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            if isICloud {
                Toggle(f.name, isOn: Binding(get: { model.selected.contains(f.path) }, set: { if $0 { model.selected.insert(f.path) } else { model.selected.remove(f.path) } }))
                    .toggleStyle(Checkbox(showsLabel: false))
            }
            Image(nsImage: NSWorkspace.shared.icon(for: .init(filenameExtension: f.url.pathExtension) ?? .data)).resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(f.name).font(Theme.Typo.body).lineLimit(1)
                Text(f.path.dropFirst((model.account?.path.count ?? 0) + 1).replacingOccurrences(of: "com~apple~CloudDocs/", with: "")).font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Text(Bytes.string(f.size)).font(Theme.Typo.body.monospacedDigit()).foregroundStyle(.secondary)
            Button("Afficher dans le Finder", systemImage: "folder") { NSWorkspace.shared.activateFileViewerSelecting([f.url]) }
                .labelStyle(.iconOnly).buttonStyle(.borderless).help("Afficher dans le Finder")
        }
        .filePreview(f.url)
    }
}
