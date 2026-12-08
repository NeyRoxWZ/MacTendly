import AppKit
import MacTendlyKit
import SwiftUI

/// Panneau de la barre des menus. Un clic sur une tuile ouvre le détail.
struct MenuView: View {
    let close: () -> Void
    @ObservedObject private var model = MenuModel.shared
    @ObservedObject private var watch = BackgroundMonitor.shared

    private static let link = MenuPanelSurface.link

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header.reveal(0)
            protection.reveal(1)
            // Deux colonnes indépendantes : le Wi-Fi est plus haut que les appareils.
            HStack(alignment: .top, spacing: 10) {
                VStack(spacing: 10) { storage.reveal(2); if model.battery != nil { battery.reveal(4) }; network.reveal(6) }
                VStack(spacing: 10) { memory.reveal(3); processor.reveal(5); devices.reveal(7) }
            }
            VStack(alignment: .leading, spacing: 10) { recommendation }.reveal(8)
            footer.reveal(9)
        }
        .modifier(MenuPanelSurface())
        .task { await model.run() }
    }

    /// Un second clic sur la même tuile referme son détail.
    private func open(_ t: MenuTile) { model.detail = model.detail == t ? nil : t }

    private func go(_ section: AppSection?) {
        close()
        AppState.shared.show(section)
    }

    // MARK: En-tête et pied

    /// Même règle que Mon activité : les réglages de protection sont des conseils, pas des pannes.
    private var problems: [HealthIssue]? {
        model.issues?.filter { if case .protection = $0 { false } else { true } }
    }

    private var header: some View {
        Button { open(.health) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text("État du Mac :")
                        if let problems {
                            Text(problems.isEmpty ? "Excellent" : "À examiner").foregroundStyle(problems.isEmpty ? Self.link : Theme.caution)
                        } else { Text(verbatim: "…") }
                    }
                    .font(.system(size: 17, weight: .semibold))
                    if let name = model.macName { Text(verbatim: name).font(Theme.Typo.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                AppSection.smartScan.art.resizable().scaledToFit().frame(width: 58, height: 58).accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Spacing.m).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        VStack(spacing: 10) {
            Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
            ZStack {
                Button("Ouvrir MacTendly") { go(nil) }.buttonStyle(.plain).font(Theme.Typo.body.weight(.medium)).foregroundStyle(.secondary)
                HStack(spacing: Theme.Spacing.xs) {
                    Button { go(.smartScan) } label: { GlyphIcon(section: .smartScan, selected: false, hovered: false) }
                        .buttonStyle(MenuSquareStyle()).help("Analyse intelligente").accessibilityLabel("Analyse intelligente")
                    Spacer()
                    Button { close(); ScreenCleaning.shared.start() } label: { Image(systemName: "sparkles.tv") }
                        .buttonStyle(MenuSquareStyle()).help("Nettoyage de l'écran").accessibilityLabel("Nettoyage de l'écran")
                    Menu {
                        Button("Réglages") { MenuPanel.shared.openSettings() }
                        Button("Quitter MacTendly et son menu") { NSApp.terminate(nil) }
                    } label: { Image(systemName: "gearshape.fill") }
                        .menuStyle(.button).buttonStyle(MenuSquareStyle()).menuIndicator(.hidden).fixedSize()
                        .help("Réglages").accessibilityLabel("Réglages")
                }
            }
        }
    }

    // MARK: Tuiles

    private func tile(_ t: MenuTile, _ icon: String, _ title: Text, detail: Text, trailing: String? = nil, action: LocalizedStringKey? = nil, perform: @escaping () -> Void = {}) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(alignment: .top, spacing: 10) {
                symbol(icon)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        title.font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 0)
                        if let trailing { Text(verbatim: trailing).font(Theme.Typo.caption.monospacedDigit()) }
                    }
                    detail.font(Theme.Typo.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if let action { linkButton(action, perform) }
        }
        .modifier(MenuCard(selected: model.detail == t) { open(t) })
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 17)).frame(width: 22, height: 26)
            .foregroundStyle(LinearGradient(colors: [.white, Color(hex: 0xBBB2D1)], startPoint: .top, endPoint: .bottom)).accessibilityHidden(true)
    }

    private func linkButton(_ title: LocalizedStringKey, _ action: @escaping () -> Void) -> some View { MenuLink(title: title, action: action) }

    private var protection: some View {
        let installed = Antivirus().isInstalled, active = watch.isRealtime && watch.threat == nil
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: 10) {
                Image(systemName: watch.threat != nil ? "exclamationmark.shield.fill" : active ? "checkmark.shield.fill" : "shield.fill")
                    .font(.system(size: 19)).foregroundStyle(watch.threat != nil ? Theme.danger : active ? Theme.ok : .white.opacity(0.7)).accessibilityHidden(true)
                Text("Protection").font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(watch.threat != nil ? "Menace trouvée" : active ? "Surveillance active" : installed ? "À la demande" : "antivirus non activé").font(Theme.Typo.caption)
            }
            VStack(alignment: .leading, spacing: 3) {
                if let threat = watch.threat { Text(verbatim: threat).font(Theme.Typo.body) }
                else { Text(active ? "Les nouveaux téléchargements sont vérifiés" : "Les nouveaux téléchargements ne sont pas vérifiés").font(Theme.Typo.body) }
                Text(installed ? MenuModel.antivirusLabel : String(localized: "Activez l’antivirus gratuit depuis Protection.")).font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
        }
        .modifier(MenuCard(strong: true, selected: model.detail == .protection) { open(.protection) })
    }

    private var storage: some View {
        let disk = model.volumes.first { $0.path == "/" }
        return tile(.storage, "internaldrive", disk.map { Text(verbatim: $0.name) } ?? Text("Stockage"),
                    detail: disk.map { Text("Disponible : \(Bytes.string($0.available))") } ?? Text(verbatim: "…"), action: "Libérer") { go(.cleanup) }
    }

    private var memory: some View {
        tile(.memory, "memorychip", Text("Mémoire"),
             detail: model.memory.pressurePercent.map { Text("Pression : \($0) %") } ?? Text(verbatim: Bytes.memory(model.memory.used)), action: "Libérer") {
            go(.performance)
            AppState.shared.modules.performance.startScan(focus: .maintenance)
        }
    }

    private var battery: some View {
        let b = model.battery
        return tile(.battery, "battery.100percent", Text("Batterie"), detail: Text(b?.isCharging == true ? "En charge" : b?.isPluggedIn == true ? "Branché" : "Sur batterie"),
                    trailing: b.map { "\($0.level) %" })
    }

    private var processor: some View {
        // macOS ne publie pas les degrés : seulement s'il chauffe au point de ralentir.
        tile(.cpu, "cpu", Text("Processeur"), detail: Text("Charge : \(Int((model.cpu * 100).rounded())) %"),
             trailing: ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue ? String(localized: "Chaud") : nil)
    }

    private var network: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: 10) { symbol(model.wifi == nil ? "network" : "wifi"); Text(model.wifi == nil ? "Réseau" : "Wi-Fi").font(.system(size: 13, weight: .semibold)) }
            Group {
                Label { Text(verbatim: rate(model.up)) } icon: { Image(systemName: "arrow.up") }.accessibilityLabel("Envoi")
                Label { Text(verbatim: rate(model.down)) } icon: { Image(systemName: "arrow.down") }.accessibilityLabel("Réception")
            }
            .font(Theme.Typo.caption.weight(.medium).monospacedDigit()).padding(.leading, 3)
            linkButton("Tester la vitesse") { model.detail = .network; Task { await model.testSpeed() } }.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .modifier(MenuCard(selected: model.detail == .network) { open(.network) })
    }

    private var devices: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Appareils connectés").font(.system(size: 13, weight: .semibold))
            if let list = model.devices {
                if list.isEmpty { Text("Aucun appareil connecté").font(Theme.Typo.caption).foregroundStyle(.secondary) }
                ForEach(list.prefix(3)) { d in
                    HStack {
                        Text(verbatim: d.name).lineLimit(1)
                        Spacer(minLength: 0)
                        if let b = d.battery { Text(verbatim: "\(b) %").monospacedDigit() }
                    }
                    .font(Theme.Typo.caption).foregroundStyle(.secondary)
                }
            } else { Text(verbatim: "…").font(Theme.Typo.caption) }
        }
        .modifier(MenuCard(selected: model.detail == .devices) { open(.devices) })
    }

    // MARK: Recommandation du jour

    /// Un vrai problème passe avant le conseil du jour.
    @ViewBuilder private var recommendation: some View {
        Text("Recommandation du jour").font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary).padding(.top, Theme.Spacing.s).padding(.leading, Theme.Spacing.s)
        if let issue = problems?.first {
            let text = MenuModel.text(issue)
            advice("exclamationmark", text.section, text.title, text.detail, "Examiner") { go(text.section) }
        } else {
            let m = AppState.shared.modules
            switch DailyTip.pick(antivirusInstalled: Antivirus().isInstalled, lastScan: SmartScanModel.lastScan) {
            case .antivirus: advice("shield", .protection, "Votre antivirus n’est pas activé", "Il est gratuit et ne tourne que pendant une analyse.", "Ouvrir Protection") { go(.protection) }
            case .smartScan: advice("sparkles", .smartScan, "Faites le point sur votre Mac", "Une seule analyse passe en revue fichiers, sécurité et vitesse.", "Ouvrir Analyse intelligente") { go(.smartScan) }
            case .screenCleaning: advice("sparkles.tv", .tools, "Un coup de chiffon sur l’écran ?", "L’écran devient noir et le clavier se met en pause, le temps d’essuyer.", "Nettoyage de l'écran") { close(); ScreenCleaning.shared.start() }
            case .duplicates: advice("square.on.square", .myFiles, "Des fichiers en double ?", "Repérez les copies identiques et gardez celle que vous voulez.", "Chercher les doublons") { go(.myFiles); m.myFiles.startScan(focus: .duplicates) }
            case .updates: advice("arrow.triangle.2.circlepath", .applications, "Vos apps sont-elles à jour ?", "Les nouvelles versions corrigent souvent des failles de sécurité.", "Vérifier les mises à jour") { go(.applications); m.applications.startScan(focus: .updates) }
            case .loginItems: advice("power", .performance, "Qui démarre avec votre Mac ?", "Désactivez ce qui se lance à l’ouverture sans vous servir.", "Voir la liste") { go(.performance); m.performance.startScan(focus: .login) }
            case .storageMap: advice("circle.circle", .storageMap, "Où est passé votre espace disque ?", "La carte montre les dossiers les plus lourds en un coup d’œil.", "Ouvrir la carte") { go(.storageMap) }
            case .privacy: advice("hand.raised", .protection, "Vos traces de navigation", "Voyez l’historique et les cookies gardés par vos navigateurs.", "Voir les traces") { go(.protection); m.protection.startScan(exclusions: AppState.shared.exclusions.paths, focus: .privacy) }
            }
        }
    }

    private func advice(_ symbol: String, _ section: AppSection, _ title: LocalizedStringKey, _ detail: LocalizedStringKey, _ action: LocalizedStringKey, _ perform: @escaping () -> Void) -> some View {
        let p = section.palette
        return HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).frame(width: 34, height: 34)
                .background(LinearGradient(colors: [p.button.mix(.white, 0.3), p.button], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(3)
                Button(action: perform) { Text(action) }.buttonStyle(PillStyle()).frame(maxWidth: .infinity, alignment: .trailing).padding(.top, Theme.Spacing.s)
            }
        }
        .modifier(MenuCard())
    }

    private func rate(_ bytes: Double) -> String { Bytes.string(Int64(bytes)) + "/s" }
}

/// Fond commun aux deux panneaux : le violet de la Carte du stockage, assombri.
struct MenuPanelSurface: ViewModifier {
    @MainActor static let link = AppSection.cleanup.palette.accent

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        content
            .padding(10)
            .frame(width: MenuPanelView.width, alignment: .leading)
            .foregroundStyle(.white, .white.opacity(0.78), .white.opacity(0.62))
            .background(ModuleBackground(palette: AppSection.storageMap.palette).overlay(.black.opacity(0.3)))
            .environment(\.colorScheme, .dark)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.22)).allowsHitTesting(false))
            .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
    }
}

struct MenuLink: View {
    let title: LocalizedStringKey
    let action: () -> Void
    var body: some View {
        Button(action: action) { Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(MenuPanelSurface.link).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
}

/// Carte translucide du panneau ; un clic ouvre le détail.
struct MenuCard: ViewModifier {
    var strong = false
    /// Tuile dont le détail est ouvert : cerclée de bleu.
    var selected = false
    var action: (() -> Void)?
    @State private var hover = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous), lit = hover && action != nil
        content
            .padding(Theme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity((strong ? 0.2 : 0.07) + (lit ? 0.06 : 0)), in: shape)
            .background(selected ? ChartTint.blue.opacity(0.35) : .clear, in: shape)
            .overlay(shape.strokeBorder(selected ? ChartTint.blue : .white.opacity(strong ? 0.3 : 0.1), lineWidth: selected ? 2 : 1).allowsHitTesting(false))
            .contentShape(shape)
            .gesture(TapGesture().onEnded { action?() }, including: action == nil ? .subviews : .all)
            .onHover { hover = $0 }
            .accessibilityElement(children: .contain)
            .accessibilityAction { action?() }
    }
}

private struct MenuSquareStyle: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13)).frame(width: 26, height: 26)
            .background(.white.opacity(configuration.isPressed ? 0.3 : hover ? 0.22 : 0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle()).onHover { hover = $0 }
    }
}
