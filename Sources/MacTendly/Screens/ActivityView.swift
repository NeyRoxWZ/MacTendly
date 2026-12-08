import MacTendlyKit
import SwiftUI

struct ActivityView: View {
    @State private var entries: [ActivityEntry] = []
    @State private var issues: [HealthIssue]?
    @State private var volume: VolumeInfo?
    @State private var model: String?
    @State private var showRecommendations = false
    @State private var showHistory = false
    @State private var confirmClear = false
    @State private var clearFailed = false

    var body: some View {
        GeometryReader { proxy in
            // 836 pt : largeur des cartes à l'échelle 1. Elles occupent toute la page, alignées avec l'en-tête.
            let scale = min(1.3, max(0.55, (proxy.size.width - 2 * Theme.Spacing.xl) / 836))
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    HStack {
                        Text("Mon activité").font(.system(size: 36, weight: .light))
                        Spacer()
                        Button("Historique") { showHistory = true }.secondaryAction()
                    }
                    HStack(alignment: .top, spacing: 16 * scale) {
                        VStack(alignment: .leading, spacing: 10 * scale) {
                            health(width: 324 * scale, height: 253 * scale)
                            recommendations(height: 103 * scale)
                                .frame(height: 183 * scale, alignment: .top)
                        }
                        .frame(width: 324 * scale)
                        VStack(spacing: 10 * scale) {
                            HStack(spacing: 10 * scale) {
                                metric("Espace libéré", info: "Espace réellement libéré ces 30 derniers jours.", art: .cleanup, value: Bytes.string(month.reduce(0) { $0 + $1.freedBytes }), action: "Voir l’historique") { showHistory = true }
                                metric("Entretien", info: "Date de votre dernière Analyse intelligente.", art: .smartScan, value: SmartScanModel.lastScan?.formatted(date: .abbreviated, time: .omitted), action: "Voir l’analyse") { AppState.shared.section = .smartScan }
                            }
                            .frame(height: 253 * scale)
                            HStack(spacing: 10 * scale) {
                                metric("Protection", info: "Consultez les vérifications disponibles sur ce Mac.", art: .protection, value: nil, action: "Ouvrir Protection") { AppState.shared.section = .protection }
                                metric("Cloud", info: "Fichiers retirés de ce Mac en conservant la copie dans iCloud.", art: .cloud, value: cloudCount > 0 ? "\(cloudCount)" : nil, action: "Ouvrir Nettoyage cloud") { AppState.shared.section = .cloud }
                            }
                            .frame(height: 183 * scale)
                        }
                        .frame(width: 496 * scale)
                    }
                }
                .frame(width: 836 * scale, alignment: .leading)
                .padding(Theme.Spacing.xl)
                .frame(maxWidth: .infinity)
            }
        }
        .task {
            let snapshot = await Task.detached(priority: .utility) {
                (ActivityLog().entries(), HealthIssue.current(), VolumeInfo.mounted().first { $0.path == "/" }, SystemInfo.modelName)
            }.value
            entries = snapshot.0
            issues = snapshot.1
            volume = snapshot.2
            model = snapshot.3
        }
        .sheet(isPresented: $showHistory) { history }
        .sheet(isPresented: $showRecommendations) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    HStack {
                        Text("Recommandations").font(Theme.Typo.title)
                        Spacer()
                        Button("Fermer") { showRecommendations = false }.secondaryAction()
                    }
                    ForEach(issues ?? [], id: \.self) { issue in
                        recommendation(issue) { showRecommendations = false }
                    }
                }
                .padding(Theme.Spacing.l)
            }
            .frame(width: 460, height: 300)
        }
    }

    private func health(width: CGFloat, height: CGFloat) -> some View {
        let artWidth = width * 0.36
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("État du Mac").font(Theme.Typo.caption).foregroundStyle(.secondary)
                if let issues {
                    let findings = issues.filter { issue in
                        if case .protection = issue { return false }
                        return true
                    }
                    Text(findings.isEmpty ? "Excellent" : "Votre attention est requise")
                        .font(.system(size: 27, weight: .medium))
                        .minimumScaleFactor(0.64)
                        .lineLimit(2)
                        .foregroundStyle(findings.isEmpty ? Theme.accent : Theme.caution)
                    if let first = findings.first {
                        Text(MenuModel.text(first).title).font(Theme.Typo.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Aucun problème détecté par les vérifications disponibles.")
                            .font(Theme.Typo.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Vérification de votre Mac…").font(Theme.Typo.section)
                }
                if let model { Text(verbatim: model).font(Theme.Typo.caption).foregroundStyle(.secondary) }
            }
            .lineLimit(2)
            .frame(width: max(0, width - artWidth - 3 * Theme.Spacing.m), alignment: .leading)
            Spacer(minLength: 0)
            if let volume, volume.total > 0 {
                let used = min(volume.total, max(0, volume.total - volume.available))
                Text(volume.name).font(Theme.Typo.body.weight(.semibold))
                Text("\(Bytes.string(used)) utilisés sur \(Bytes.string(volume.total))").font(Theme.Typo.caption)
                ProgressView(value: Double(used), total: Double(volume.total)).tint(Theme.accent)
            }
        }
        .padding(Theme.Spacing.m)
        .frame(width: width, height: height, alignment: .topLeading)
        .background(alignment: .topTrailing) {
            AppSection.smartScan.art.resizable().scaledToFit().frame(width: artWidth, height: artWidth)
                .padding(Theme.Spacing.m).accessibilityHidden(true)
        }
        .modifier(ActivityCardSurface())
    }

    private func recommendations(height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack {
                if let issues {
                    Text("Recommandations : \(issues.count)").font(Theme.Typo.section)
                } else {
                    Text("Recommandations").font(Theme.Typo.section)
                }
                Spacer(minLength: 0)
                if let issues, !issues.isEmpty {
                    Button("Tout afficher") { showRecommendations = true }.secondaryAction()
                }
            }
            if let top = issues?.first {
                Spacer(minLength: 0)
                let stackCount = min(3, issues?.count ?? 1)
                ZStack(alignment: .top) {
                    ForEach(Array((1..<stackCount).reversed()), id: \.self) { index in
                        RoundedRectangle(cornerRadius: Theme.Radius.card)
                            .fill(Color.white.opacity(0.13))
                            .padding(.horizontal, CGFloat(index) * 7)
                            .offset(y: CGFloat(index) * 7)
                            .accessibilityHidden(true)
                    }
                    recommendation(top) {}
                        .padding(Theme.Spacing.m)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .modifier(ActivityCardSurface())
                }
                .frame(height: max(0, height - CGFloat(stackCount - 1) * 7))
                .padding(.bottom, CGFloat(stackCount - 1) * 7)
            } else if issues != nil {
                Text("Aucune recommandation pour le moment.").font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func recommendation(_ issue: HealthIssue, beforeOpening: @escaping () -> Void) -> some View {
        let text = MenuModel.text(issue)
        return DetailRow("exclamationmark.circle", Text(text.title), Text(text.detail)) {
            Button("Examiner") {
                beforeOpening()
                AppState.shared.section = text.section
            }
            .secondaryAction()
        }
    }

    private func metric(_ title: LocalizedStringKey, info: LocalizedStringKey, art: AppSection, value: String?,
                        action: LocalizedStringKey, open: @escaping () -> Void) -> some View {
        ActivityMetric(title: title, info: info, art: art, value: value, action: action, open: open)
    }

    private var history: some View {
        Page {
            HStack {
                Text("Historique").font(Theme.Typo.title)
                Spacer()
                if !entries.isEmpty {
                    Button("Effacer l'historique") { confirmClear = true }.secondaryAction()
                }
                Button("Fermer") { showHistory = false }.secondaryAction()
            }
            if entries.isEmpty {
                ContentUnavailableView("Aucune opération pour l'instant", systemImage: "clock",
                                       description: Text("Les nettoyages apparaîtront ici avec l'espace réellement libéré."))
            } else {
                RowGroup {
                    ForEach(entries) { entry in
                        let section = AppSection(rawValue: entry.module) ?? .cleanup
                        ItemRow(symbol: section.symbol, title: section.name, detail: detail(entry),
                                value: entry.date.formatted(date: .abbreviated, time: .shortened), chevron: false)
                    }
                }
            }
        }
        .frame(width: 570, height: 430)
        .confirmationDialog("Effacer tout l'historique ?", isPresented: $confirmClear) {
            Button("Effacer", role: .destructive) {
                do {
                    try ActivityLog().clear()
                    entries = []
                } catch { clearFailed = true }
            }
        } message: {
            Text("Seul l'historique est effacé ; aucun fichier n'est touché.")
        }
        .alert("Impossible d’effacer l’historique", isPresented: $clearFailed) {}
    }

    private var month: [ActivityEntry] {
        let limit = Date().addingTimeInterval(-30 * 86_400)
        return entries.filter { $0.date > limit }
    }

    private var cloudCount: Int {
        entries.lazy.filter { $0.module == AppSection.cloud.rawValue }.compactMap(\.taskCount).reduce(0, +)
    }

    private func detail(_ e: ActivityEntry) -> String {
        if e.module == AppSection.cloud.rawValue { return String(localized: "\(e.taskCount ?? 0) fichiers retirés du Mac, gardés en ligne") }
        var parts = [e.taskCount.map { String(localized: "\($0) tâches") } ?? String(localized: "\(e.deletedCount + e.trashedCount) éléments")]
        if e.freedBytes > 0 { parts.append(String(localized: "\(Bytes.string(e.freedBytes)) libérés")) }
        if e.trashedBytes > 0 { parts.append(String(localized: "\(Bytes.string(e.trashedBytes)) dans la Corbeille")) }
        if e.skippedCount > 0 { parts.append(String(localized: "\(e.skippedCount) ignorés (app ouverte)")) }
        if e.failedCount > 0 { parts.append(String(localized: "\(e.failedCount) refusés")) }
        return parts.joined(separator: " · ")
    }

}
