import MacTendlyKit
import SwiftUI

struct CleanupView: View {
    @ObservedObject var model: CleanupModel
    @EnvironmentObject private var exclusions: ExclusionStore
    @State private var confirming = false

    var body: some View {
        ZStack(alignment: .bottom) {
            switch model.phase {
            case .start, .scanning: stage
            case .results: results
            case .executing: stageExecuting
            case .done: DoneView(model: model)
            case .failed(let message): ContentUnavailableView(message, systemImage: "exclamationmark.triangle")
            }
            bottomButton
            if model.showManager {
                CleanupManager(model: model, onClean: { confirming = true })
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.25), value: model.phase)
        .animation(.smooth(duration: 0.25), value: model.showManager)
        .restartBar(model.phase == .results && !model.showManager) { model.restart() }
        .confirmationDialog(confirmTitle, isPresented: $confirming, titleVisibility: .visible) {
            Button("Nettoyer", role: .destructive) { model.execute(exclusions: exclusions.paths) }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
    }

    // MARK: Accueil et analyse

    private var stage: some View {
        ModuleStage(art: .cleanup,
                    title: model.phase == .scanning ? "Recherche de fichiers inutiles…" : "Suppression des fichiers inutiles",
                    subtitle: "Faites de la place en retirant ce que votre Mac et vos apps recréent d'eux-mêmes.",
                    capabilities: CleanupModel.categories.map { Capability(symbol: CleanupModel.symbol($0), title: CleanupModel.title($0)) }) {
            if model.phase == .scanning {
                Text(model.currentStep).font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(1)
            } else if let date = model.lastScanDate {
                Text("Dernière analyse : \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(Theme.Typo.caption).foregroundStyle(.tertiary)
            }
        }
    }

    private var stageExecuting: some View {
        ModuleStage(art: .cleanup, title: "Nettoyage en cours…",
                    subtitle: "Chaque élément est revérifié juste avant d'être retiré.", capabilities: []) { EmptyView() }
    }

    @ViewBuilder private var bottomButton: some View {
        if !model.showManager {
            switch model.phase {
            case .start: RoundActionButton(title: "Analyser") { model.startScan(exclusions: exclusions.paths) }
            case .scanning: RoundActionButton(title: "Stop", progress: model.progress, prominent: false) { model.stop() }
            case .results:
                RoundActionButton(title: "Nettoyer") { confirming = true }
                    .disabled(model.selected.isEmpty)
            case .executing: RoundActionButton(title: "…", progress: nil, prominent: false) {}.disabled(true)
            default: EmptyView()
            }
        }
    }

    // MARK: Résultats

    private var results: some View {
        VStack(spacing: Theme.Spacing.l) {
            VStack(spacing: Theme.Spacing.xs) {
                Text(model.scan.cancelled ? "Analyse interrompue — résultats partiels" : "Voici ce que nous avons trouvé")
                    .font(.system(size: 26, weight: .semibold))
                Text("\(Bytes.string(model.selectedBytes(model.scan.items))) sélectionnés sur \(Bytes.string(model.scan.totalBytes))")
                    .font(Theme.Typo.body).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.Spacing.m), GridItem(.flexible(), spacing: Theme.Spacing.m),
                                GridItem(.flexible(), spacing: Theme.Spacing.m)], spacing: Theme.Spacing.m) {
                ForEach(model.scope, id: \.self) { c in
                    let items = model.items(c)
                    ResultTile(title: CleanupModel.title(c),
                               value: items.isEmpty ? String(localized: "Rien à nettoyer") : Bytes.string(model.scan.bytes(in: c)),
                               caption: items.isEmpty ? "" : "\(items.count) éléments",
                               isOn: model.categoryBinding(c), enabled: !items.isEmpty) {
                        model.managerCategory = c
                        model.showManager = true
                    }
                }
            }
            if model.fullDiskAccess != .granted { FullDiskAccessBanner() }
            if !model.scan.inaccessible.isEmpty {
                Label("\(model.scan.inaccessible.count) emplacements n'ont pas pu être lus (accès complet au disque requis).",
                      systemImage: "lock")
                    .font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(maxWidth: Theme.Layout.contentWidth)
        .padding(.horizontal, Theme.Spacing.xl).padding(.top, Theme.Spacing.l)
        .frame(maxWidth: .infinity)
    }

    // MARK: Confirmation

    private var confirmTitle: String {
        String(localized: "Nettoyer \(Bytes.string(model.selectedBytes(model.selectedItems))) ?")
    }

    private var confirmMessage: String {
        let items = model.selectedItems
        let deleted = items.filter { $0.finding.mode == .delete }.reduce(Int64(0)) { $0 + $1.finding.allocatedBytes }
        let trashed = items.filter { $0.finding.mode == .trash }.reduce(Int64(0)) { $0 + $1.finding.allocatedBytes }
        var parts: [String] = []
        if deleted > 0 { parts.append(String(localized: "\(Bytes.string(deleted)) seront supprimés définitivement (fichiers que les apps recréent).")) }
        if trashed > 0 { parts.append(String(localized: "\(Bytes.string(trashed)) iront dans la Corbeille, restaurables jusqu'à son vidage.")) }
        if items.contains(where: \.rule.requiresAdmin) { parts.append(String(localized: "macOS demandera votre mot de passe pour les éléments système.")) }
        parts.append(String(localized: "Les éléments des apps ouvertes seront ignorés."))
        return parts.joined(separator: "\n")
    }
}

// MARK: - Écran de fin

private struct DoneView: View {
    @ObservedObject var model: CleanupModel
    @State private var showLog = false

    var body: some View {
        let r = model.report ?? OperationReport()
        ScrollingPage(title: "Nettoyage terminé") {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {

                Text(Bytes.string(r.freedBytes)).font(Theme.Typo.figure).foregroundStyle(Theme.accent)
                Text("réellement libérés").font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
            RowGroup {
                if r.trashedBytes > 0 {
                    ItemRow(symbol: "trash", title: String(localized: "\(Bytes.string(r.trashedBytes)) dans la Corbeille"),
                            detail: String(localized: "Libérés quand vous viderez la Corbeille"), chevron: false)
                }
                ItemRow(symbol: "checkmark.circle", title: String(localized: "\(r.deleted.count + r.trashed.count) éléments retirés"),
                        detail: "", chevron: false)
                if !model.skippedInUse.isEmpty {
                    ItemRow(symbol: "app.badge", title: String(localized: "\(model.skippedInUse.count) éléments ignorés"),
                            detail: String(localized: "Leur app était ouverte"), chevron: false)
                }
                if model.skippedAdmin > 0 {
                    ItemRow(symbol: "lock", title: String(localized: "\(model.skippedAdmin) éléments système laissés en place"),
                            detail: String(localized: "Le mot de passe administrateur n'a pas été donné"), chevron: false)
                }
                if !r.failures.isEmpty {
                    ItemRow(symbol: "exclamationmark.triangle", title: String(localized: "\(r.failures.count) éléments non retirés"),
                            detail: String(localized: "Refusés par la vérification de sécurité ou inaccessibles"), chevron: false)
                }
            }
            HStack {
                if !r.failures.isEmpty { Button(showLog ? "Masquer le journal" : "Voir le journal") { showLog.toggle() } }
                Spacer()
                Button("Terminé") { model.restart() }.primaryAction()
            }
            if showLog {
                RowGroup(title: String(localized: "NON RETIRÉS")) {
                    ForEach(r.failures.indices, id: \.self) { i in
                        ItemRow(symbol: "xmark.circle", title: r.failures[i].url.lastPathComponent,
                                detail: r.failures[i].url.path + " — " + String(describing: r.failures[i].reason), chevron: false)
                            .filePreview(r.failures[i].url)
                    }
                }
            }
        }
    }
}
