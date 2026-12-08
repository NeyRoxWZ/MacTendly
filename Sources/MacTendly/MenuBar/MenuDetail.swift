import AppKit
import MacTendlyKit
import SwiftUI

enum MenuTile: String, Identifiable {
    case health, protection, storage, memory, battery, cpu, network, devices
    var id: String { rawValue }
}

/// Second panneau, à gauche du premier : le détail de la tuile choisie.
struct MenuDetail: View {
    let tile: MenuTile
    let go: (AppSection?) -> Void
    @ObservedObject var model = MenuModel.shared
    @ObservedObject var watch = BackgroundMonitor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            title.font(.system(size: 17, weight: .semibold)).lineLimit(1).padding(.horizontal, Theme.Spacing.s).padding(.vertical, Theme.Spacing.s)
                .accessibilityAddTraits(.isHeader)
            switch tile {
            case .health: health
            case .protection: protection
            case .storage: storage
            case .memory: memory
            case .battery: battery
            case .cpu: cpu
            case .network: network
            case .devices: devices
            }
        }
        .modifier(MenuPanelSurface())
    }

    private var title: Text {
        switch tile {
        case .health: Text("État du Mac")
        case .protection: Text("Protection")
        case .storage: Text(verbatim: model.disk?.name ?? "Macintosh HD")
        case .memory: Text("Mémoire")
        case .battery: Text("Batterie")
        case .cpu: Text(verbatim: model.chip)
        case .network: Text("Réseau")
        case .devices: Text("Appareils connectés")
        }
    }

    // MARK: Briques

    private func section(_ t: LocalizedStringKey) -> some View {
        Text(t).font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary).padding(.top, Theme.Spacing.m).padding(.leading, Theme.Spacing.s)
            .accessibilityAddTraits(.isHeader)
    }

    private func legend(_ t: LocalizedStringKey, _ value: String, _ tint: Color) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s) {
            Circle().fill(tint).frame(width: 10, height: 10).padding(.top, 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(t).font(Theme.Typo.caption).foregroundStyle(.secondary)
                Text(verbatim: value).font(.system(size: 12, weight: .semibold)).monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func big(_ value: String, _ note: Text) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: value).font(.system(size: 25, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            note.font(Theme.Typo.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(width: 136)
    }

    private func fact(_ symbol: String?, _ t: LocalizedStringKey, _ value: String, _ text: LocalizedStringKey, action: LocalizedStringKey? = nil, perform: @escaping () -> Void = {}) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: Theme.Spacing.s) {
                if let symbol { Image(systemName: symbol).font(.system(size: 15)).accessibilityHidden(true) }
                Text(t).lineLimit(1)
                Spacer(minLength: 0)
                Text(verbatim: value).monospacedDigit().lineLimit(1)
            }
            .font(.system(size: 13, weight: .semibold))
            Text(text).font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(4).frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            if let action { MenuLink(title: action, action: perform).frame(maxWidth: .infinity, alignment: .trailing) }
        }
        .frame(maxHeight: .infinity)
        .modifier(MenuCard())
    }

    private func pair<A: View, B: View>(_ a: A, _ b: B, height: CGFloat = 124) -> some View {
        HStack(spacing: 10) { a; b }.frame(height: height)
    }

    /// Apps ouvertes les plus gourmandes. « Quitter » le demande à l'app, qui peut proposer d'enregistrer.
    private func apps(_ header: LocalizedStringKey, _ list: [MenuModel.RunningApp], value: @escaping (MenuModel.RunningApp) -> String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            section("Apps gourmandes")
            HStack {
                Text("Nom de l’app")
                Spacer()
                Text(header).frame(width: 90)
                Color.clear.frame(width: 54, height: 1)
            }
            .font(Theme.Typo.caption).foregroundStyle(.secondary).padding(.horizontal, Theme.Spacing.s)
            if list.isEmpty { ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding() }
            ForEach(list) { app in
                HStack {
                    Image(nsImage: app.icon).resizable().frame(width: 22, height: 22).accessibilityHidden(true)
                    Text(verbatim: app.name).lineLimit(1).padding(.leading, Theme.Spacing.s)
                    Spacer()
                    Text(verbatim: value(app)).monospacedDigit().foregroundStyle(.secondary).frame(width: 90)
                    MenuLink(title: "Quitter") { model.quit(app) }.frame(width: 54, alignment: .trailing)
                        .accessibilityLabel("Quitter \(app.name)")
                }
                .font(.system(size: 12, weight: .medium)).padding(.horizontal, Theme.Spacing.s).frame(height: 25)
            }
        }
        .padding(.bottom, Theme.Spacing.s)
    }

    // MARK: Pages

    @ViewBuilder private var health: some View {
        if let issues = model.issues {
            if issues.isEmpty { Text("Disque, mémoire, température, batterie et protections de macOS : rien à signaler.").font(Theme.Typo.body).modifier(MenuCard()) }
            ForEach(issues, id: \.self) { i in
                let text = MenuModel.text(i)
                VStack(alignment: .leading, spacing: 3) {
                    Text(text.title).font(.system(size: 13, weight: .semibold))
                    Text(text.detail).font(Theme.Typo.caption).foregroundStyle(.secondary)
                    MenuLink(title: "Examiner") { go(text.section) }.frame(maxWidth: .infinity, alignment: .trailing)
                }
                .modifier(MenuCard())
            }
        } else { ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding() }
    }

    private var protection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if let threat = watch.threat { line("Dernière menace", threat) }
            line("Antivirus", MenuModel.antivirusLabel)
            line("Nouveaux téléchargements", watch.isRealtime ? String(localized: "Surveillés") : String(localized: "Non surveillés"))
            if let d = watch.lastScan { line("Dernière analyse automatique", d.formatted(date: .abbreviated, time: .shortened)) }
            MenuLink(title: "Ouvrir Protection") {
                if watch.threat == nil { go(.protection) } else { MenuPanel.shared.close(); watch.opened(kind: AlertKind.threat.rawValue, section: AppSection.protection.rawValue) }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .modifier(MenuCard())
    }

    private func line(_ t: LocalizedStringKey, _ value: String) -> some View {
        HStack { Text(t).lineLimit(1); Spacer(); Text(verbatim: value).foregroundStyle(.secondary) }.font(Theme.Typo.body)
    }

    @ViewBuilder private var storage: some View {
        let total = Double(max(1, model.disk?.total ?? 1)), free = model.disk?.available ?? 0
        let used = max(0, (model.disk?.total ?? 0) - free), folders = model.folders
        let known = folders.map { [$0.desktop, $0.downloads, $0.applications, $0.documents] } ?? []
        let others = max(0, used - known.reduce(0, +))
        let tints = [ChartTint.mint, ChartTint.pink, ChartTint.coral, ChartTint.lavender]
        HStack(spacing: Theme.Spacing.l) {
            DonutChart(parts: zip(known, tints).map { (Double($0) / total, $1) } + [(Double(others) / total, ChartTint.white)]) {
                big(Bytes.string(free), Text("disponibles sur \(Bytes.string(model.disk?.total ?? 0))"))
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                if let f = folders {
                    legend("Bureau", Bytes.string(f.desktop), tints[0])
                    legend("Téléchargements", Bytes.string(f.downloads), tints[1])
                    legend("Applications", Bytes.string(f.applications), tints[2])
                    legend("Documents", Bytes.string(f.documents), tints[3])
                    legend("Autres", Bytes.string(others), ChartTint.white)
                } else {
                    legend("Utilisé", Bytes.string(used), ChartTint.white)
                    if model.isMeasuringFolders { HStack { ProgressView().controlSize(.mini); Text("Mesure des dossiers…").font(Theme.Typo.caption).foregroundStyle(.secondary) } }
                }
            }
        }
        .padding(.leading, Theme.Spacing.s).padding(.bottom, Theme.Spacing.l)
        .task { await model.measureFolders() }
        pair(fact("heart.fill", "Santé", model.diskHealthy.map { $0 ? String(localized: "Sain") : String(localized: "Panne signalée") } ?? "—",
                  model.diskHealthy == false ? "Sauvegardez vos fichiers dès maintenant, puis faites vérifier le Mac." : model.diskHealthy == true ? "Le disque ne signale aucune panne." : "Ce disque ne communique pas son état."),
             fact("trash.fill", "Corbeille", model.trash.map(Bytes.string) ?? "—", "Vider la Corbeille rend cette place au disque.", action: "Libérer") {
                 go(.cleanup)
                 AppState.shared.modules.cleanup.startScan(exclusions: AppState.shared.exclusions.paths, focus: .trashBins)
             })
    }

    @ViewBuilder private var memory: some View {
        let m = model.memory, total = Double(max(1, m.total))
        HStack(spacing: Theme.Spacing.l) {
            DonutChart(parts: [(Double(m.app) / total, ChartTint.sky), (Double(m.wired) / total, ChartTint.blue), (Double(m.compressed) / total, ChartTint.violet)]) {
                big(Bytes.memory(max(0, m.total - m.used)), Text("disponibles sur \(Bytes.memory(m.total))"))
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                legend("Apps", Bytes.memory(m.app), ChartTint.sky)
                legend("Réservée à macOS", Bytes.memory(m.wired), ChartTint.blue)
                legend("Compressée", Bytes.memory(m.compressed), ChartTint.violet)
            }
        }
        .padding(.leading, Theme.Spacing.s).padding(.bottom, Theme.Spacing.l)
        pair(fact(nil, "Pression", m.pressurePercent.map { "\($0) %" } ?? "—",
                  m.pressure >= 4 ? "La mémoire est saturée : fermez des apps." : m.pressure >= 2 ? "La mémoire commence à manquer." : "Il reste de la marge pour d’autres apps."),
             fact(nil, "Sur le disque", Bytes.memory(m.swap), "Place empruntée au disque quand la mémoire ne suffit plus."))
        apps("Utilisation", model.byMemory) { Bytes.memory($0.memory) }
    }

    @ViewBuilder private var battery: some View {
        if let b = model.battery {
            let time = b.minutes.map { Duration.seconds($0 * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow)) }
            HStack(spacing: Theme.Spacing.l) {
                SegmentRing(level: Double(b.level) / 100, tint: b.level <= 15 && !b.isPluggedIn ? ChartTint.coral : ChartTint.mint)
                    .frame(width: 206, height: 206)
                    .overlay { (Text(verbatim: "\(b.level)").font(.system(size: 40, weight: .bold)) + Text(verbatim: " %").font(.system(size: 18, weight: .semibold))).monospacedDigit() }
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.isCharging ? "En charge" : b.isPluggedIn ? "Branché" : "Sur batterie").font(.system(size: 15, weight: .semibold))
                        Text(b.isPluggedIn ? "Le Mac est alimenté par le secteur." : "Le Mac puise dans sa batterie.").font(Theme.Typo.caption).foregroundStyle(.secondary)
                    }
                    if let c = b.cycles {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: b.designCycles.map { "\(c) / \($0)" } ?? "\(c)").font(.system(size: 15, weight: .semibold)).monospacedDigit()
                            Text("cycles de charge").font(Theme.Typo.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(.leading, Theme.Spacing.s).padding(.bottom, Theme.Spacing.l)
            pair(fact("heart.fill", "Santé", b.health.map { "\($0) %" } ?? "—",
                      (b.health ?? 100) < 80 ? "Elle a perdu une part notable de sa capacité d’origine." : "Capacité restante par rapport à l’origine."),
                 fact("clock.fill", b.isCharging ? "Pleine dans" : "Autonomie", time ?? "—",
                      time == nil ? (b.isPluggedIn ? "Affichée une fois le Mac débranché." : "macOS calcule encore cette estimation.") : "Estimation de macOS, selon l’usage actuel."))
        }
        apps("Processeur, %", model.byCPU) { $0.cpu.formatted(.number.precision(.fractionLength(1))) }
    }

    @ViewBuilder private var cpu: some View {
        let user = model.userLoad.last ?? 0, system = model.systemLoad.last ?? 0
        HStack(alignment: .top, spacing: Theme.Spacing.l) {
            ZStack {
                ChartGrid()
                Sparkline(values: model.userLoad, tint: ChartTint.lavender, top: 1)
                Sparkline(values: model.systemLoad, tint: ChartTint.coral, top: 1)
            }
            .frame(width: 260, height: 140)
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                load("Disponible", max(0, 1 - user - system), .white.opacity(0.25))
                load("Vos apps", user, ChartTint.lavender)
                load("macOS", system, ChartTint.coral)
            }
        }
        .padding(.horizontal, Theme.Spacing.s).padding(.bottom, Theme.Spacing.l)
        let uptime = Duration.seconds(Int(ProcessInfo.processInfo.systemUptime)).formatted(.units(allowed: [.days, .hours, .minutes], width: .narrow, maximumUnitCount: 2))
        let hot = ProcessInfo.processInfo.thermalState.rawValue
        pair(fact("clock.fill", "Allumé", uptime, "Temps d’activité depuis le dernier démarrage, hors veille."),
             fact("thermometer.medium", "Chaleur", hot >= 2 ? String(localized: "Élevée") : hot == 1 ? String(localized: "Modérée") : String(localized: "Normale"),
                  hot >= 2 ? "macOS ralentit le Mac pour le refroidir." : hot == 1 ? "Le Mac chauffe un peu, sans conséquence." : "Le Mac tourne à sa vitesse normale."))
        apps("Utilisation, %", model.byCPU) { $0.cpu.formatted(.number.precision(.fractionLength(1))) }
    }

    private func load(_ t: LocalizedStringKey, _ value: Double, _ tint: Color) -> some View {
        HStack(spacing: 10) {
            Capsule().fill(tint).frame(width: 4, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: (value * 100).formatted(.number.precision(.fractionLength(1))) + " %").font(.system(size: 15, weight: .semibold)).monospacedDigit()
                Text(t).font(Theme.Typo.body).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var network: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: model.wifi == nil ? "network" : "wifi").font(.system(size: 20)).accessibilityHidden(true)
                Text(model.wifi == nil ? "Connexion réseau" : "Connexion Wi-Fi").font(.system(size: 13, weight: .semibold))
            }
            switch model.wifi {
            case .secure: Text("Votre Wi-Fi est bien protégé (WPA2 ou WPA3).").font(Theme.Typo.body).foregroundStyle(.secondary)
            case .weak: Text("Votre Wi-Fi utilise une protection ancienne et faible. Changez-la dans les réglages de la box.").font(Theme.Typo.body).foregroundStyle(.secondary)
            case .open: Text("Ce Wi-Fi est ouvert : évitez d’y saisir des informations sensibles.").font(Theme.Typo.body).foregroundStyle(Theme.caution)
            case nil: EmptyView()
            }
        }
        .modifier(MenuCard())
        HStack(spacing: 10) {
            traffic("Réception", rate: model.down, history: model.downHistory, tint: ChartTint.lavender)
            traffic("Envoi", rate: model.up, history: model.upHistory, tint: ChartTint.coral)
        }
        Text("Testez votre connexion").font(.system(size: 15, weight: .semibold)).padding(.top, Theme.Spacing.l).padding(.leading, Theme.Spacing.s)
            .accessibilityAddTraits(.isHeader)
        HStack(spacing: Theme.Spacing.l) {
            speedButton
            VStack(alignment: .leading, spacing: 6) {
                if let s = model.speed, !model.isTestingSpeed {
                    Text("\(Int(s.download / 1_000_000)) Mbit/s").font(.system(size: 14, weight: .semibold)).monospacedDigit()
                    Text("\(Int(s.upload / 1_000_000)) Mbit/s en envoi").font(Theme.Typo.caption).foregroundStyle(.secondary)
                    Text("Suffisant pour :").font(Theme.Typo.caption).foregroundStyle(.secondary).padding(.top, 3)
                    ForEach(s.uses, id: \.self) { u in Label(Self.name(u), systemImage: "checkmark").font(Theme.Typo.caption) }
                } else if model.isTestingSpeed {
                    Text("Mesure en cours, environ 20 secondes…").font(Theme.Typo.body)
                } else {
                    if model.speedFailed { Text("Mesure impossible. Vérifiez la connexion.").font(Theme.Typo.body) }
                    Text("Utilise les serveurs d'Apple et plusieurs centaines de Mo de données.").font(Theme.Typo.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Theme.Spacing.s)
    }

    private func traffic(_ t: LocalizedStringKey, rate: Double, history: [Double], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(.system(size: 13, weight: .semibold))
            HStack { Text(verbatim: Bytes.string(Int64(rate)) + "/s"); Spacer(); Text("Max : \(Bytes.string(Int64(history.max() ?? 0)))/s") }
                .font(Theme.Typo.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8).help("Débit le plus élevé de la dernière minute")
            Sparkline(values: history, tint: tint, top: max(history.max() ?? 0, 20_000)).frame(height: 44).padding(.top, Theme.Spacing.s)
        }
        .modifier(MenuCard())
    }

    private var speedButton: some View {
        Button { Task { await model.testSpeed() } } label: {
            ZStack {
                Circle().fill(.black.opacity(0.22)).padding(16)
                if model.isTestingSpeed {
                    TimelineView(.animation(minimumInterval: 1 / 30)) { t in
                        SegmentRing(level: 0.28, tint: ChartTint.mint, count: 72, width: 5)
                            .rotationEffect(.degrees(t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6 * 360))
                    }
                } else { SegmentRing(level: model.speed == nil ? 0 : 1, tint: ChartTint.mint.opacity(0.7), count: 72, width: 5) }
                VStack(spacing: 6) {
                    Image(systemName: model.isTestingSpeed ? "arrow.up.arrow.down" : model.speed == nil ? "play.fill" : "checkmark.circle").font(.system(size: 22)).foregroundStyle(ChartTint.mint)
                    Text(model.isTestingSpeed ? "Mesure…" : model.speed == nil ? "Mesurer" : "Terminé").font(.system(size: 12, weight: .medium))
                    if model.speed != nil && !model.isTestingSpeed { Text("Recommencer").font(Theme.Typo.caption).foregroundStyle(.secondary) }
                }
            }
            .frame(width: 156, height: 156).contentShape(Circle())
        }
        .buttonStyle(.plain).disabled(model.isTestingSpeed)
    }

    private static func name(_ u: SpeedTest.Use) -> LocalizedStringKey {
        switch u {
        case .fourKVideo: "Films en 4K"
        case .hdVideo: "Films en HD"
        case .videoCalls: "Appels vidéo"
        case .music: "Musique en ligne"
        case .audioCalls: "Appels audio"
        case .messaging: "Messages"
        }
    }

    @ViewBuilder private var devices: some View {
        if let list = model.devices, !list.isEmpty {
            ForEach(list) { d in
                HStack { Text(verbatim: d.name).lineLimit(1); Spacer(); Text(verbatim: d.battery.map { "\($0) %" } ?? "—").monospacedDigit().foregroundStyle(.secondary) }
                    .font(.system(size: 13, weight: .medium)).modifier(MenuCard())
            }
        } else { empty(model.devices == nil ? "Recherche…" : "Vos appareils Bluetooth connectés s’afficheront ici.") }
        Text("Disques externes").font(.system(size: 15, weight: .semibold)).padding(.leading, Theme.Spacing.s).padding(.top, Theme.Spacing.s).accessibilityAddTraits(.isHeader)
        let disks = model.externalDisks
        if disks.isEmpty { empty("Vos disques et clés USB branchés s’afficheront ici.") }
        ForEach(disks) { v in
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                HStack { Text(verbatim: v.name).font(.system(size: 13, weight: .semibold)); Spacer(); MenuLink(title: "Éjecter") { model.eject(v) } }
                Text("\(Bytes.string(v.available)) libres sur \(Bytes.string(v.total))").font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
            .modifier(MenuCard())
        }
    }

    private func empty(_ t: LocalizedStringKey) -> some View {
        Text(t).font(Theme.Typo.body).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 22)
    }
}
