import AppKit
import MacTendlyKit
import SwiftUI

/// Écran d’accueil et résultats du module « Mes fichiers ».
/// Rien n'est jamais présélectionné ; tout part à la Corbeille.
struct MyFilesView: View {
    @ObservedObject var model: MyFilesModel
    @State private var confirming = false
    @State private var showPhotos = false

    var body: some View {
        ZStack(alignment: .bottom) {
            switch model.phase {
            case .start, .scanning: stage
            case .results: results
            case .done: done
            }
            if !model.showManager {
                switch model.phase {
                case .start: RoundActionButton(title: "Analyser") { model.startScan() }
                case .scanning: RoundActionButton(title: "Stop", progress: nil, prominent: false) { model.stop() }
                case .results:
                    RoundActionButton(title: "Supprimer") { confirming = true }.disabled(model.selected.isEmpty)
                case .done: EmptyView()
                }
            }
            if model.showManager { MyFilesManager(model: model) { confirming = true }}
        }
        .animation(.smooth(duration: 0.25), value: model.showManager)
        .restartBar(model.phase == .results && !model.showManager) { model.restart() }
        .sheet(isPresented: $showPhotos) { PhotoLibrarySheet() }
        .confirmationDialog("Mettre \(model.selected.count) fichiers à la Corbeille (\(Bytes.string(model.selectedBytes))) ?",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button("Mettre à la Corbeille", role: .destructive) { model.moveSelectionToTrash() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Ils resteront récupérables jusqu'à ce que vous vidiez la Corbeille.")
        }
    }

    private var stage: some View {
        ModuleStage(art: .myFiles,
                    title: model.phase == .scanning ? "Recherche en cours…" : "Mes fichiers",
                    subtitle: "Passez en revue vos fichiers et faites du tri en quelques clics.",
                    capabilities: MyFilesCategory.allCases.map { Capability(symbol: $0.symbol, title: $0.title) }) {
            if model.phase == .scanning {
                Text(model.step).font(Theme.Typo.caption).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    Button { model.chooseFolder() } label: {
                        LocationLabel(name: model.folderName, symbol: "folder")
                    }
                    .buttonStyle(.plain)
                    Button("Photothèque Photos", systemImage: "photo.on.rectangle") { showPhotos = true }
                        .secondaryAction()
                }
            }
        }
    }

    private var results: some View {
        VStack(spacing: Theme.Spacing.l) {
            VStack(spacing: Theme.Spacing.xs) {
                Text("Voici ce que nous avons trouvé").font(.system(size: 26, weight: .semibold))
                Text("Dans « \(model.folderName) ». Rien n'est sélectionné : vous choisissez ce qui part.")
                    .font(Theme.Typo.body).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.m), count: 2), spacing: Theme.Spacing.m) {
                ForEach(model.scope) { c in
                    let n = model.count(c)
                    ResultTile(title: c.title,
                               value: n == 0 ? String(localized: "Rien trouvé") : Bytes.string(model.bytes(c)),
                               caption: n == 0 ? "" : (c == .duplicates ? "récupérables en gardant une copie" : "\(n) fichiers"),
                               isOn: .constant(false), enabled: n > 0, showsToggle: false) {
                        model.managerCategory = c
                        model.showManager = true
                    }
                }
            }
            if model.fullDiskAccess != .granted { FullDiskAccessBanner() }
            Text("La date de modification n'indique pas la dernière utilisation ; la date de dernière ouverture est approximative.")
                .font(Theme.Typo.caption).foregroundStyle(.tertiary)
            Spacer()
        }
        .frame(maxWidth: Theme.Layout.contentWidth)
        .padding(.horizontal, Theme.Spacing.xl).padding(.top, Theme.Spacing.l)
        .frame(maxWidth: .infinity)
    }

    private var done: some View {
        let r = model.report ?? OperationReport()
        return ScrollingPage(title: "Terminé") {

            Text(Bytes.string(r.trashedBytes)).font(Theme.Typo.figure).foregroundStyle(Theme.accent)
            Text("dans la Corbeille, libérés quand vous la viderez").font(Theme.Typo.caption).foregroundStyle(.secondary)
            if !r.failures.isEmpty {
                Label("\(r.failures.count) fichiers n'ont pas pu être déplacés (modifiés depuis l'analyse ou protégés).",
                      systemImage: "exclamationmark.triangle").font(Theme.Typo.caption)
            }
            HStack {
                Button("Examiner le reste") { model.phase = .results }
                Spacer()
                Button("Terminé") { model.restart() }.primaryAction()
            }
        }
    }
}

// MARK: - Gestionnaire

private struct MyFilesManager: View {
    @ObservedObject var model: MyFilesModel
    let onDelete: () -> Void
    @State private var group: String?

    private var groups: [MyFilesGroup] { model.groups[model.managerCategory] ?? [] }
    private var current: MyFilesGroup? { groups.first { $0.id == group } ?? groups.first }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Retour", systemImage: "chevron.left") { model.showManager = false }.buttonStyle(.borderless)
                Spacer()
                Text("Gestionnaire Mes fichiers").font(Theme.Typo.section)
                Spacer()
            }
            .padding(Theme.Spacing.m)
            Divider()
            HStack(spacing: 0) {
                column(width: 240) {
                    ForEach(model.scope) { c in
                        rowButton(selected: model.managerCategory == c) { model.managerCategory = c; group = nil } label: {
                            Text(c.title).font(Theme.Typo.body)
                            Spacer()
                            Text(Bytes.string(model.bytes(c))).font(Theme.Typo.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }
                Divider()
                column(width: 300) {
                    if model.managerCategory == .duplicates && !groups.isEmpty {
                        Button("Garder la plus récente de chaque groupe") { model.keepNewest(in: groups) }.buttonStyle(.plain).foregroundStyle(Theme.link)
                            .padding(.horizontal, Theme.Spacing.s)
                    }
                    ForEach(groups) { g in
                        rowButton(selected: current?.id == g.id) { group = g.id } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(g.title).font(Theme.Typo.body).lineLimit(1)
                                Text(Bytes.string(g.reclaimable ?? g.size)).font(Theme.Typo.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                }
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        if let g = current {
                            Text(g.title).font(Theme.Typo.section)
                            if model.managerCategory == .duplicates {
                                Text("Contenu identique, vérifié octet par octet. Gardez au moins une copie.")
                                    .font(Theme.Typo.caption).foregroundStyle(.secondary)
                            }
                            if model.managerCategory == .similar {
                                Text("Images visuellement proches, pas forcément identiques : comparez-les avant de choisir.")
                                    .font(Theme.Typo.caption).foregroundStyle(.secondary)
                            }
                            ForEach(g.items) { f in fileRow(f, recommended: g.recommended == f.path) }
                        }
                    }
                    .padding(Theme.Spacing.l)
                }
            }
            Divider()
            HStack {
                Spacer()
                Text("\(model.selected.count) fichiers sélectionnés | \(Bytes.string(model.selectedBytes))").font(Theme.Typo.body)
                Spacer()
                Button("Supprimer", action: onDelete).primaryAction().disabled(model.selected.isEmpty)
            }
            .padding(.horizontal, Theme.Spacing.l).padding(.vertical, Theme.Spacing.s)
        }
        .managerPanel()
    }

    private func fileRow(_ f: FileEntry, recommended: Bool = false) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            Toggle("", isOn: Binding(get: { model.selected[f.path] != nil }, set: { _ in model.toggle(f) }))
                .toggleStyle(Checkbox(showsLabel: false))
            if model.managerCategory == .similar, let img = NSImage(contentsOf: f.url) {
                Image(nsImage: img).resizable().scaledToFill().frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: f.path)).resizable().frame(width: 24, height: 24)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(f.name).font(Theme.Typo.body).lineLimit(1)
                    if recommended {
                        Label("Conseillée", systemImage: "star.fill").font(Theme.Typo.caption).foregroundStyle(Theme.accent)
                    }
                }
                Text(f.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(Bytes.string(f.size)).font(Theme.Typo.body.monospacedDigit()).foregroundStyle(.secondary)
                Text(f.lastUsed.map { String(localized: "ouvert ≈ \($0.formatted(date: .abbreviated, time: .omitted))") }
                     ?? String(localized: "modifié le \(f.modified.formatted(date: .abbreviated, time: .omitted))"))
                    .font(Theme.Typo.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
        .filePreview(f.url) {
            Button("Ouvrir") { NSWorkspace.shared.open(f.url) }
        }
    }

    private func column<C: View>(width: CGFloat, @ViewBuilder _ content: () -> C) -> some View {
        ScrollView { VStack(alignment: .leading, spacing: 2) { content() }.padding(Theme.Spacing.s) }.frame(width: width)
    }

    private func rowButton<L: View>(selected: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.s) { label() }
                .padding(.horizontal, Theme.Spacing.s).padding(.vertical, 7)
                .background(selected ? Theme.action.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
