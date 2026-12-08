import AppKit
import MacTendlyKit
import ServiceManagement
import SwiftUI

/// Module Performances, avec outils d’entretien et diagnostic mesuré.
struct PerformanceView: View {
    @ObservedObject var model: PerformanceModel

    var body: some View {
        ZStack(alignment: .bottom) {
            switch model.phase {
            case .start, .scanning: stage
            case .results: results
            }
            switch model.phase {
            case .start: RoundActionButton(title: "Analyser") { model.startScan() }
            case .scanning: RoundActionButton(title: "Stop", progress: model.progress, prominent: false) { model.stop() }
            case .results: EmptyView()
            }
            if model.showManager { PerformanceManager(model: model)}
        }
        .animation(.smooth(duration: 0.25), value: model.showManager)
        .restartBar(model.phase == .results && !model.showManager) { model.restart() }
    }

    private var stage: some View {
        ModuleStage(art: .performance,
                    title: model.phase == .scanning ? "Mesure en cours…" : "Performances",
                    subtitle: "Trouvez ce qui ralentit vraiment votre Mac et entretenez-le.",
                    capabilities: PerformanceModel.Section.allCases.map { Capability(symbol: $0.symbol, title: $0.title) }) {
            if model.phase == .scanning {
                Text("30 secondes de mesures, pour ne pas conclure sur un simple pic.").font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var results: some View {
        VStack(spacing: Theme.Spacing.l) {
            Text("Voici l'état de votre Mac").font(.system(size: 26, weight: .semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.m), count: 3), spacing: Theme.Spacing.m) {
                tile(.maintenance, "\(model.tasks.count)", "tâches, à lancer en cas de besoin")
                tile(.login, "\(model.items(.login).count)", "lancés à l'ouverture de session")
                tile(.background, "\(model.items(.background).count)", "agents et services")
                tile(.diagnosis, diagnosisValue, "sur 30 secondes de mesures")
                tile(.crashes, "\(model.crashes.count)", "apps ces 30 derniers jours")
            }
            Spacer()
        }
        .frame(maxWidth: Theme.Layout.contentWidth)
        .padding(.horizontal, Theme.Spacing.xl).padding(.top, Theme.Spacing.l)
        .frame(maxWidth: .infinity)
    }

    private var diagnosisValue: String {
        guard let d = model.diagnoses else { return model.measured ? String(localized: "Interrompu") : String(localized: "Non mesuré") }
        return d.isEmpty ? String(localized: "Rien à signaler") : String(localized: "\(d.count) à examiner")
    }

    private func tile(_ s: PerformanceModel.Section, _ value: String, _ caption: LocalizedStringKey) -> some View {
        ResultTile(title: s.title, value: value, caption: caption, isOn: .constant(false), showsToggle: false) {
            model.section = s
            model.showManager = true
        }
    }
}

private struct PerformanceManager: View {
    @ObservedObject var model: PerformanceModel
    @State private var confirming = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Retour", systemImage: "chevron.left") { model.showManager = false }.buttonStyle(.borderless)
                Spacer()
                Text("Gestionnaire Performances").font(Theme.Typo.section)
                Spacer()
            }
            .padding(Theme.Spacing.m)
            Divider()
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(PerformanceModel.Section.allCases) { s in
                        SelectableRow(isSelected: model.section == s) { model.section = s } label: {
                            Text(s.title).font(Theme.Typo.body)
                            Spacer()
                        }
                    }
                    Spacer()
                }
                .padding(Theme.Spacing.s).frame(width: 240)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.m) { content }
                        .padding(Theme.Spacing.l)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(Theme.Typo.caption).padding(Theme.Spacing.s)
            }
            if model.section == .maintenance {
                Divider()
                HStack {
                    Spacer()
                    if model.isWorking { ProgressView().controlSize(.small) }
                    Text("\(model.selected.count) tâches sélectionnées").font(Theme.Typo.body)
                    Spacer()
                    Button("Exécuter") { confirming = true }.primaryAction().disabled(model.selected.isEmpty || model.isWorking)
                }
                .padding(.horizontal, Theme.Spacing.l).padding(.vertical, Theme.Spacing.s)
            }
        }
        .managerPanel()
        .confirmationDialog("Exécuter \(model.selected.count) tâches ?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Exécuter") { Task { await model.runTasks() } }
        } message: {
            Text(model.selected.contains(.deleteSnapshots) ? "Les instantanés locaux seront supprimés définitivement. macOS va demander votre mot de passe."
                 : "macOS va demander votre mot de passe. MacTendly ne le voit jamais.")
        }
    }

    @ViewBuilder private var content: some View {
        switch model.section {
        case .maintenance:
            ForEach(model.tasks) { t in
                let text = PerformanceModel.text(t)
                DetailRow(text.symbol, Text(text.title), Text(text.detail)) {
                    if let ok = model.results[t] {
                        Label(ok ? "Fait" : "Refusé par macOS", systemImage: ok ? "checkmark.circle" : "xmark.circle")
                            .font(Theme.Typo.caption).foregroundStyle(.secondary)
                    }
                    Toggle(text.title, isOn: Binding(get: { model.selected.contains(t) },
                                                     set: { if $0 { model.selected.insert(t) } else { model.selected.remove(t) } }))
                        .toggleStyle(Checkbox(showsLabel: false))
                }
            }
        case .login, .background:
            if model.section == .login {
                DetailRow("gearshape", Text("Apps ouvertes automatiquement"), Text("macOS réserve leur gestion aux Réglages Système.")) {
                    Button("Ouvrir les Réglages") { SMAppService.openSystemSettingsLoginItems() }.buttonStyle(PillStyle())
                }
            }
            Text("Désactiver est réversible. Certaines apps ont besoin de ces éléments, par exemple pour se mettre à jour.")
                .font(Theme.Typo.caption).foregroundStyle(.secondary)
            ForEach(model.items(model.section)) { startupRow($0) }
        case .diagnosis:
            if let diagnoses = model.diagnoses {
                if diagnoses.isEmpty {
                    DetailRow("checkmark.circle", Text("Aucun ralentissement mesuré"),
                        Text("Un nettoyage du disque n'accélérerait pas votre Mac en ce moment.")) { EmptyView() }
                }
                ForEach(diagnoses, id: \.self) { d in
                    let text = PerformanceModel.text(d)
                    DetailRow(text.symbol, Text(text.title), Text(text.detail)) { EmptyView() }
                }
                Text("Causes probables, d'après 11 mesures en 30 secondes. Refaites l'analyse au moment où le Mac rame.")
                    .font(Theme.Typo.caption).foregroundStyle(.tertiary)
            } else {
                Text(model.measured ? "Mesure interrompue : pas assez de données pour conclure." : "Pas encore mesuré.").foregroundStyle(.secondary)
                Button("Mesurer (30 secondes)") { model.startScan(focus: .diagnosis) }
            }
            Button("Ouvrir le Moniteur d'activité") {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
        case .crashes:
            if model.crashes.isEmpty { Text("Aucun plantage enregistré par macOS ces 30 derniers jours.").foregroundStyle(.secondary) }
            ForEach(model.crashes) { c in
                DetailRow("exclamationmark.triangle", Text(c.name), Text("Plantages : \(c.count) · dernier le \(c.last.formatted(date: .abbreviated, time: .shortened))")) {
                    if c.count >= 3 { RiskTag(level: .manual) }
                }
            }
            Text("Si une app plante souvent, mettez-la à jour ou réinitialisez-la depuis Applications.").font(Theme.Typo.caption).foregroundStyle(.tertiary)
        }
    }

    private func startupRow(_ item: StartupItem) -> some View {
        let app = item.appPath.map { FileManager.default.displayName(atPath: $0) }
        return DetailRow("gearshape.2", Text(app ?? item.label), Text(item.program)) {
            if item.isOrphan {
                Text("Programme introuvable").font(Theme.Typo.caption).foregroundStyle(.secondary)
                if item.scope == .user { Button("Retirer") { Task { await model.remove(item) } }.buttonStyle(PillStyle()) }
            }
            if item.scope == .daemon { Image(systemName: "lock").foregroundStyle(.secondary).help("Mot de passe administrateur requis") }
            Toggle(item.label, isOn: Binding(get: { item.isEnabled }, set: { on in Task { await model.set(item, enabled: on) } })).toggleStyle(.switch).windowControlSurface()
                .toggleStyle(.switch).controlSize(.small).labelsHidden().disabled(model.isWorking)
        }
        .help(item.label)
        .filePreview(URL(fileURLWithPath: item.plist))
    }
}
