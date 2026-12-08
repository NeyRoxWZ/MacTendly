import AppKit
import MacTendlyKit
import SwiftUI

/// Parcours du module Applications, de l’accueil au gestionnaire.
struct ApplicationsView: View {
    @ObservedObject var model: ApplicationsModel

    var body: some View {
        ZStack(alignment: .bottom) {
            switch model.phase {
            case .start, .scanning: stage
            case .results: results
            }
            if !model.showManager {
                switch model.phase {
                case .start: RoundActionButton(title: "Analyser") { model.startScan() }
                case .scanning: RoundActionButton(title: "…", progress: nil, prominent: false) {}.disabled(true)
                case .results: EmptyView()
                }
            }
            if model.showManager { ApplicationsManager(model: model)}
        }
        .animation(.smooth(duration: 0.25), value: model.showManager)
        .restartBar(model.phase == .results && !model.showManager) { model.restart() }
    }

    private var stage: some View {
        ModuleStage(art: .applications,
                    title: model.phase == .scanning ? "Analyse des applications…" : "Applications",
                    subtitle: "Désinstallez proprement, mettez à jour et retirez les restes d'apps déjà supprimées.",
                    capabilities: [Capability(symbol: "trash.square", title: "Désinstallateur d'applications"),
                                   Capability(symbol: "arrow.triangle.2.circlepath", title: "Mise à jour des applications"),
                                   Capability(symbol: "puzzlepiece.extension", title: "Résidus d'applications"),
                                   Capability(symbol: "puzzlepiece", title: "Extensions et modules")]) { EmptyView() }
    }

    private var results: some View {
        VStack(spacing: Theme.Spacing.l) {
            Text("Voici vos applications").font(.system(size: 26, weight: .semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.m), count: 4), spacing: Theme.Spacing.m) {
                tile(.uninstaller, value: String(localized: "\(model.apps.count) apps"),
                     caption: "\(Bytes.string(model.apps.reduce(0) { $0 + $1.size })) au total", enabled: !model.apps.isEmpty)
                tile(.updates, value: model.updatesChecked ? "\(model.updates.count)" : String(localized: "Recherche…"),
                     caption: model.updatesChecked ? "mises à jour disponibles" : "", enabled: !model.updates.isEmpty)
                tile(.leftovers, value: model.leftovers.isEmpty ? String(localized: "Aucun") : Bytes.string(model.leftovers.reduce(0) { $0 + $1.size }),
                     caption: model.leftovers.isEmpty ? "" : "\(model.leftovers.count) éléments", enabled: !model.leftovers.isEmpty)
                tile(.extensions, value: "\(model.extensions.count)", caption: "modules détectés", enabled: true)
            }
            if let r = model.lastReport, !r.trashed.isEmpty {
                Label("\(Bytes.string(r.trashedBytes)) mis à la Corbeille", systemImage: "trash").font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(maxWidth: Theme.Layout.contentWidth)
        .padding(.horizontal, Theme.Spacing.xl).padding(.top, Theme.Spacing.l)
        .frame(maxWidth: .infinity)
    }

    private func tile(_ s: ApplicationsModel.Section, value: String, caption: LocalizedStringKey, enabled: Bool) -> some View {
        ResultTile(title: s.title, value: value, caption: caption, isOn: .constant(false), enabled: enabled, showsToggle: false) {
            model.section = s
            model.showManager = true
        }
    }
}

// MARK: - Gestionnaire d'applications

private struct ApplicationsManager: View {
    @ObservedObject var model: ApplicationsModel
    @State private var confirmUninstall = false
    @State private var confirmLeftovers = false
    @State private var resetTarget: InstalledApp?
    @State private var updateTarget: AppUpdate?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Retour", systemImage: "chevron.left") { model.showManager = false }.buttonStyle(.borderless)
                Spacer()
                Text("Gestionnaire d'applications").font(Theme.Typo.section)
                Spacer()
            }
            .padding(Theme.Spacing.m)
            Divider()
            HStack(spacing: 0) {
                sidebar.frame(width: 230)
                Divider()
                switch model.section {
                case .uninstaller: uninstaller
                case .updates: updatesList
                case .leftovers: leftoversList
                case .extensions: ExtensionsView(model: model)
                }
            }
            if model.section != .extensions, let problem = model.problem {
                Divider()
                Label(problem, systemImage: "exclamationmark.triangle").font(Theme.Typo.caption).padding(.top, Theme.Spacing.s)
            }
            bottomBar
        }
        .managerPanel()
        .confirmationDialog("Désinstaller \(model.selectedApps.count) apps (\(Bytes.string(model.uninstallBytes))) ?",
                            isPresented: $confirmUninstall, titleVisibility: .visible) {
            Button("Désinstaller", role: .destructive) { Task { await model.uninstall() } }
        } message: {
            Text(model.runningSelected.isEmpty ? "Tout ira dans la Corbeille, restaurable jusqu'à son vidage."
                 : "Les apps ouvertes seront d'abord quittées. Tout ira dans la Corbeille.")
        }
        .confirmationDialog("Mettre ces résidus à la Corbeille ?", isPresented: $confirmLeftovers) {
            Button("Mettre à la Corbeille", role: .destructive) { model.removeLeftovers() }
        }
        .confirmationDialog("Réinitialiser \(resetTarget?.name ?? "") ?", isPresented: Binding(get: { resetTarget != nil }, set: { if !$0 { resetTarget = nil } }),
                            titleVisibility: .visible) {
            Button("Réinitialiser", role: .destructive) { if let app = resetTarget { Task { await model.reset(app) } } }
        } message: {
            Text("L'app est conservée. Ses réglages, caches et données (\(Bytes.string(resetTarget.map { model.resetFiles(for: $0).reduce(0) { $0 + $1.size } } ?? 0))) vont dans la Corbeille, comme après une première installation.")
        }
        .confirmationDialog("Mettre à jour \(updateTarget?.app.name ?? "") ?", isPresented: Binding(get: { updateTarget != nil }, set: { if !$0 { updateTarget = nil } }),
                            titleVisibility: .visible) {
            Button("Mettre à jour") { if let u = updateTarget { Task { await model.install(u) } } }
        } message: {
            Text("L'app sera quittée. La nouvelle version n'est installée que si elle est signée par le même éditeur et validée par Gatekeeper ; l'ancienne va dans la Corbeille.")
        }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(ApplicationsModel.Section.allCases) { s in
                    pick(model.section == s) { model.section = s } label: { Text(s.title).font(Theme.Typo.body.weight(.medium)); Spacer() }
                    if s == .uninstaller && model.section == .uninstaller {
                        ForEach(ApplicationsModel.Filter.allCases) { f in
                            pick(model.filter == f) { model.filter = f } label: {
                                Text(f.title).font(Theme.Typo.caption).padding(.leading, Theme.Spacing.m)
                                Spacer()
                            }
                        }
                    }
                }
            }
            .padding(Theme.Spacing.s)
        }
    }

    // MARK: Désinstallateur : apps | fichiers de l'app

    private var uninstaller: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.filteredApps) { app in
                        HStack(spacing: Theme.Spacing.s) {
                            Toggle("", isOn: Binding(get: { model.selectedApps.contains(app.path) }, set: { _ in model.toggleApp(app) }))
                                .toggleStyle(Checkbox(showsLabel: false))
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 28, height: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(app.name).font(Theme.Typo.body).lineLimit(1)
                                Text("\(app.version) · \(String(localized: String.LocalizationValue(app.archLabel)))\(app.source == .appStore ? " · App Store" : "")")
                                    .font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Text(Bytes.string(app.size)).font(Theme.Typo.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6).padding(.horizontal, Theme.Spacing.s)
                        .background(model.focusedApp == app.path ? Theme.accent.opacity(0.15) : .clear,
                                    in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                        .contentShape(Rectangle())
                        .onTapGesture { model.focusedApp = app.path }
                        .filePreview(URL(fileURLWithPath: app.path))
                    }
                }
                .padding(Theme.Spacing.s)
            }
            .frame(width: 330)
            Divider()
            ScrollView {
                if let app = model.apps.first(where: { $0.path == model.focusedApp }) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        Text(app.name).font(Theme.Typo.section)
                        Text(app.lastUsed.map { String(localized: "Dernière ouverture ≈ \($0.formatted(date: .abbreviated, time: .omitted))") }
                             ?? String(localized: "Dernière ouverture inconnue"))
                            .font(Theme.Typo.caption).foregroundStyle(.secondary)
                        ForEach(model.files(for: app)) { f in fileRow(f) }
                        Button("Réinitialiser l'app…") { resetTarget = app }
                            .disabled(model.resetFiles(for: app).isEmpty)
                        Text("Seuls les éléments reliés à l'app par son identifiant exact sont cochés d'office. Les correspondances de nom sont à vérifier.")
                            .font(Theme.Typo.caption).foregroundStyle(.tertiary)
                    }
                    .padding(Theme.Spacing.l)
                } else {
                    Text("Sélectionnez une app pour voir tous ses fichiers.").font(Theme.Typo.body).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 200)
                }
            }
        }
    }

    private func fileRow(_ f: AppFile) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            Toggle("", isOn: Binding(get: { model.selectedFiles.contains(f.path) },
                                     set: { on in if on { model.selectedFiles.insert(f.path) } else { model.selectedFiles.remove(f.path) } }))
                .toggleStyle(Checkbox(showsLabel: false))
            Image(nsImage: NSWorkspace.shared.icon(forFile: f.path)).resizable().frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(f.path.hasSuffix(".app") ? "Application" : ApplicationsModel.kindTitle(f.kind)).font(Theme.Typo.body)
                Text(f.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if f.evidence == .nameOnly { RiskTag(level: .manual) }
            Text(Bytes.string(f.size)).font(Theme.Typo.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .filePreview(URL(fileURLWithPath: f.path))
    }

    // MARK: Mises à jour

    private var updatesList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Sources : App Store, Sparkle et Homebrew. MacTendly vérifie les archives avant toute installation.")
                    .font(Theme.Typo.caption).foregroundStyle(.secondary)
                ForEach(model.updates) { u in
                    HStack(spacing: Theme.Spacing.m) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: u.app.path)).resizable().frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(u.app.name).font(Theme.Typo.body.weight(.medium))
                            Text("\(u.app.version) → \(u.latest)").font(Theme.Typo.caption.monospacedDigit()).foregroundStyle(.secondary)
                            if u.source == .homebrew {
                                Text("Homebrew").font(Theme.Typo.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if let link = u.link, u.source == .homebrew {
                            Button("Page de l’éditeur") { NSWorkspace.shared.open(link) }.buttonStyle(PillStyle())
                        } else if let link = u.link, u.source == .sparkle {
                            Button("Notes") { NSWorkspace.shared.open(link) }.buttonStyle(PillStyle())
                        }
                        switch model.installStates[u.id] {
                        case .installing: ProgressView().controlSize(.small)
                        case .done: Label("Installée", systemImage: "checkmark.circle").font(Theme.Typo.caption).foregroundStyle(Theme.accent)
                        case .failed(let msg): Label(msg, systemImage: "exclamationmark.triangle").font(Theme.Typo.caption).foregroundStyle(.secondary)
                        case nil: EmptyView()
                        }
                        if u.isInstallable && model.installStates[u.id] == nil {
                            Button("Mettre à jour") { updateTarget = u }.buttonStyle(PillStyle())
                        } else if !u.isInstallable && u.source != .homebrew {
                            Button(u.source == .appStore ? "Ouvrir l'App Store" : "Ouvrir l'app") {
                                if u.source == .appStore, let link = u.link {
                                    NSWorkspace.shared.open(URL(string: link.absoluteString.replacingOccurrences(of: "https://", with: "macappstore://")) ?? link)
                                } else {
                                    NSWorkspace.shared.open(URL(fileURLWithPath: u.app.path))
                                }
                            }
                            .buttonStyle(PillStyle())
                        }
                    }
                    .padding(.vertical, 6)
                    .filePreview(URL(fileURLWithPath: u.app.path))
                }
                if model.updates.isEmpty {
                    Text(model.updatesChecked ? "Aucune mise à jour détectée." : "Recherche en cours…")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(Theme.Spacing.l)
        }
    }

    // MARK: Restes

    private var leftoversList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Fichiers nommés par l'identifiant d'une app qui n'est plus installée. Rien n'est coché d'office.")
                    .font(Theme.Typo.caption).foregroundStyle(.secondary)
                ForEach(model.leftovers) { f in
                    HStack(spacing: Theme.Spacing.s) {
                        Toggle("", isOn: Binding(get: { model.selectedLeftovers.contains(f.path) },
                                                 set: { on in if on { model.selectedLeftovers.insert(f.path) } else { model.selectedLeftovers.remove(f.path) } }))
                            .toggleStyle(Checkbox(showsLabel: false))
                        VStack(alignment: .leading, spacing: 1) {
                            Text((f.path as NSString).lastPathComponent).font(Theme.Typo.body)
                            Text(ApplicationsModel.kindTitle(f.kind)).font(Theme.Typo.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Bytes.string(f.size)).font(Theme.Typo.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 3)
                    .filePreview(URL(fileURLWithPath: f.path))
                }
            }
            .padding(Theme.Spacing.l)
        }
    }

    // MARK: Barre du bas

    @ViewBuilder private var bottomBar: some View {
        if model.section != .extensions {
            if model.problem == nil { Divider() }
            appActions
        }
    }

    private var appActions: some View {
        HStack {
            Spacer()
            switch model.section {
            case .uninstaller:
                Text("\(model.selectedApps.count) apps sélectionnées | \(Bytes.string(model.uninstallBytes))").font(Theme.Typo.body)
                Spacer()
                Button("Désinstaller") { confirmUninstall = true }.primaryAction().disabled(model.selectedApps.isEmpty)
            case .leftovers:
                Text("\(model.selectedLeftovers.count) éléments sélectionnés").font(Theme.Typo.body)
                Spacer()
                Button("Supprimer") { confirmLeftovers = true }.primaryAction().disabled(model.selectedLeftovers.isEmpty)
            case .updates:
                Text("\(model.updates.count) mises à jour disponibles").font(Theme.Typo.body)
                Spacer()
            case .extensions: EmptyView()
            }
        }
        .padding(.horizontal, Theme.Spacing.l).padding(.vertical, Theme.Spacing.s)
    }

    private func pick<L: View>(_ selected: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.s) { label() }
                .padding(.horizontal, Theme.Spacing.s).padding(.vertical, 6)
                .background(selected ? Theme.action.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
