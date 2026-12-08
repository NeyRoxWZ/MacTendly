import MacTendlyKit
import SwiftUI

/// Analyse intelligente : accueil → 5 tuiles qui se remplissent → examen → exécution → rapport.
struct SmartScanView: View {
    @ObservedObject var model: SmartScanModel
    @EnvironmentObject private var exclusions: ExclusionStore
    @State private var confirming = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
            switch model.phase {
            case .start: stage
            case .scanning, .results: tiles
            case .executing:
                ModuleStage(art: .smartScan, title: "Exécution en cours…", subtitle: "Chaque élément est revérifié juste avant d'être retiré.", capabilities: []) { ProgressView().controlSize(.small) }
            case .done: done
            }
            }
            .opacity(model.reviewing == nil ? 1 : 0)
            if model.reviewing == nil {
            switch model.phase {
            case .start: RoundActionButton(title: "Analyser") { AppState.shared.compact = true; model.startScan(exclusions: exclusions.paths) }
            case .scanning: RoundActionButton(title: "Stop", progress: model.progress, prominent: false) { model.stop() }.disabled(model.stopped)
            case .results: RoundActionButton(title: "Exécuter") { confirming = true }.disabled(!model.canRun)
            case .executing, .done: EmptyView()
            }
            }
            if let s = model.reviewing {
                ModuleScreen(section: s, modules: model.modules).transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            }
        }
        .animation(.smooth(duration: 0.25), value: model.phase)
        .animation(.smooth(duration: 0.25), value: model.reviewing)
        .restartBar(model.phase == .results && model.reviewing == nil) { model.restart() }
        .confirmationDialog("Exécuter la sélection ?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Exécuter", role: .destructive) { model.run(exclusions: exclusions.paths) }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(model.summary)
        }
    }

    private var stage: some View {
        ModuleStage(art: .smartScan, title: "Analyse intelligente",
                    subtitle: "Un passage pour faire le point. Rien n'est supprimé sans votre accord.",
                    capabilities: [Capability(symbol: "bubbles.and.sparkles", title: "Fichiers inutiles et doublons"),
                                   Capability(symbol: "gauge.with.dots.needle.33percent", title: "Ralentissements et mises à jour"),
                                   Capability(symbol: "checkmark.shield", title: "Contrôle de sécurité")]) {
            if let date = SmartScanModel.lastScan {
                Text("Dernière analyse : \(date.formatted(date: .abbreviated, time: .shortened))").font(Theme.Typo.caption).foregroundStyle(.tertiary)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Link(destination: URL(string: "https://github.com/NeyRoxWZ")!) { Text(verbatim: "By NeyRoxWZ").font(Theme.Typo.body.weight(.semibold)).foregroundStyle(.secondary) }
                .buttonStyle(.plain).help("Ouvrir le profil GitHub de NeyRoxWZ").padding(Theme.Spacing.l)
        }
    }

    private var featured: AppSection? {
        guard model.phase == .scanning, !model.stopped else { return nil }
        return model.sections.first(where: model.running.contains)
    }

    private var tiles: some View {
        VStack(spacing: Theme.Spacing.l) {
            if model.phase == .results {
                Text(model.stopped ? "Analyse interrompue — résultats partiels" : "Voici ce que nous avons trouvé")
                    .font(.system(size: 28, weight: .medium)).cascade(0)
            }
            GeometryReader { g in
                let gap = Theme.Spacing.m, top = Array(model.sections.prefix(3)), bottom = Array(model.sections.dropFirst(3))
                // Pendant l'analyse, la rangée qui travaille prend plus de hauteur.
                let wTop = weight(top), wBottom = bottom.isEmpty ? 0 : weight(bottom), room = g.size.height - (bottom.isEmpty ? 0 : gap)
                VStack(spacing: gap) {
                    row(top, width: g.size.width).frame(height: max(0, room * wTop / (wTop + wBottom)))
                    if !bottom.isEmpty { row(bottom, width: g.size.width).frame(height: max(0, room * wBottom / (wTop + wBottom))) }
                }
            }
            .frame(maxHeight: model.phase == .results ? 500 : .infinity)
            if model.phase == .results && PermissionProbe.fullDiskAccess() != .granted { FullDiskAccessBanner() }
            if model.phase == .results { Spacer(minLength: 0) }
        }
        .animation(.spring(duration: 0.7, bounce: 0.12), value: model.running)
        .animation(.spring(duration: 0.7, bounce: 0.12), value: model.phase)
        .frame(maxWidth: 1000)
        .padding(.horizontal, Theme.Spacing.xl).padding(.top, Theme.Spacing.m).padding(.bottom, 84)
        .frame(maxWidth: .infinity)
    }

    private func weight(_ list: [AppSection]) -> CGFloat { featured.map(list.contains) == true ? 1.7 : 1 }

    private func row(_ list: [AppSection], width: CGFloat) -> some View {
        let weights = list.map { $0 == featured ? 2.45 : 1.0 }
        let unit = (width - Theme.Spacing.m * CGFloat(list.count - 1)) / max(1, weights.reduce(0, +))
        return HStack(spacing: Theme.Spacing.m) {
            ForEach(Array(list.enumerated()), id: \.element) { i, s in
                SmartTile(section: s, model: model, isFeatured: s == featured)
                    .frame(width: max(0, unit * weights[i]))
                    .cascade(i + (s == .applications || s == .myFiles ? 3 : 0))
            }
        }
    }

    private var done: some View {
        ScrollingPage(title: "Terminé") {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {

                Text(Bytes.string(model.freed)).font(Theme.Typo.figure).foregroundStyle(Theme.accent)
                Text("réellement libérés").font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
            RowGroup {
                ForEach(model.outcomes) { o in
                    ItemRow(symbol: o.ok ? "checkmark.circle" : "exclamationmark.triangle", title: o.section.name, detail: o.text, chevron: false)
                }
                if model.trashed > 0 {
                    ItemRow(symbol: "trash", title: String(localized: "\(Bytes.string(model.trashed)) dans la Corbeille"),
                            detail: String(localized: "Libérés quand vous viderez la Corbeille"), chevron: false)
                }
            }
            HStack {
                Spacer()
                Button("Terminé") { model.restart() }.primaryAction()
            }
        }
    }
}

/// Seule la tuile mise en avant centre son illustration. Les autres gardent le coin supérieur droit.
private struct SmartTile: View {
    let section: AppSection
    @ObservedObject var model: SmartScanModel
    let isFeatured: Bool

    private var isRunning: Bool { model.phase == .scanning && model.running.contains(section) }
    private var isDone: Bool { model.finished.contains(section) || model.phase == .results }

    private var searching: LocalizedStringKey {
        switch section {
        case .cleanup: "Recherche de fichiers inutiles…"
        case .protection: "Recherche de menaces…"
        case .performance: "Mesure en cours…"
        case .applications: "Analyse des applications…"
        default: "Comparaison des fichiers identiques…"
        }
    }

    var body: some View {
        let p = section.palette, shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let inset = Theme.Spacing.xs
            let size = isFeatured
                ? max(0, min(Theme.Layout.activeScanEmblem, w * 0.69, h - 88))
                : min(Theme.Layout.smartTileEmblem, w * 0.54, h * 0.62)
            let emblemX = isFeatured ? w / 2 : max(size / 2, w - inset - size / 2)
            let emblemY = isFeatured ? h * 0.51 : min(h / 2, inset + size / 2)
            ZStack(alignment: .topLeading) {
                // Verre, puis la couleur du module : elle monte du bas en recherche, elle rayonne de l'objet ensuite.
                Color.white.opacity(0.07)
                LinearGradient(colors: [p.button.mix(.white, 0.12), p.button.opacity(0.75), p.top.opacity(0.35)], startPoint: .bottom, endPoint: .top).opacity(isFeatured ? 1 : 0)
                RadialGradient(colors: [p.button.opacity(0.85), p.button.opacity(0)], center: UnitPoint(x: 1, y: 0.3), startRadius: 0, endRadius: max(w, h) * 0.62).opacity(isDone && !isRunning ? 1 : 0)
                ModuleEmblem(section: section, size: size)
                    .position(x: emblemX, y: emblemY)
                    .opacity(isFeatured || isDone ? 1 : 0.4)
                    .allowsHitTesting(false)
                if isFeatured {
                    VStack {
                        Text(searching).font(.system(size: 22, weight: .semibold)).multilineTextAlignment(.center).minimumScaleFactor(0.6).lineLimit(2)
                        Spacer(minLength: 0)
                        let step = model.scanStep(section)
                        Group {
                            if step.isEmpty { Text("Préparation de l'analyse…") }
                            else { Text(verbatim: step) }
                        }
                        .font(Theme.Typo.body)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .contentTransition(.identity)
                    }
                    .frame(maxWidth: .infinity).padding(Theme.Spacing.l)
                    .transition(.opacity.combined(with: .offset(y: 10)))
                } else {
                    content.padding(Theme.Spacing.l).transition(.opacity)
                }
            }
        }
        .clipShape(shape)
        .overlay(LightRim(radius: 22, strength: isFeatured ? 1.3 : 0.8))
        .shadow(color: isFeatured ? p.button.opacity(0.45) : .clear, radius: 26, y: 6)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.phase == .results && model.hasWork(section) {
                Toggle(isOn: model.binding(section)) { Text(section.title).font(Theme.Typo.body.weight(.medium)).foregroundStyle(.secondary) }.toggleStyle(Checkbox())
            } else {
                Text(section.title).font(Theme.Typo.body.weight(.medium)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if isRunning {
                Text(searching).font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(2)
            } else if isDone {
                Text(model.value(section)).font(.system(size: 26, weight: .semibold).monospacedDigit()).lineLimit(2).minimumScaleFactor(0.7).shadow(color: .black.opacity(0.25), radius: 4)
                HStack(alignment: .bottom) {
                    Text(model.caption(section)).font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(2)
                    Spacer()
                    if model.phase == .results && model.isReady(section) { Button("Examiner") { model.review(section) }.buttonStyle(PillStyle()) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Écran d'un module, sur les modèles fournis (ceux de la session ou ceux de l'Analyse intelligente).
struct ModuleScreen: View {
    let section: AppSection
    let modules: Modules

    var body: some View {
        switch section {
        case .smartScan: SmartScanView(model: AppState.shared.smart)
        case .cleanup: CleanupView(model: modules.cleanup)
        case .protection: ProtectionView(model: modules.protection)
        case .performance: PerformanceView(model: modules.performance)
        case .applications: ApplicationsView(model: modules.applications)
        case .myFiles: MyFilesView(model: modules.myFiles)
        case .storageMap: StorageMapView(model: modules.storage)
        case .cloud: CloudView(model: modules.cloud)
        case .tools: ToolsView()
        case .activity: ActivityView()
        }
    }
}
