import AppKit
import MacTendlyKit
import SwiftUI

struct ProtectionView: View {
    @ObservedObject var model: ProtectionModel
    @EnvironmentObject private var exclusions: ExclusionStore

    var body: some View {
        ZStack(alignment: .bottom) {
            switch model.phase {
            case .start, .scanning: stage
            case .results: results
            }
            switch model.phase {
            case .start: RoundActionButton(title: "Analyser") { model.startScan(exclusions: exclusions.paths) }.disabled(model.isInstalling)
            case .scanning: RoundActionButton(title: "Stop", progress: model.progress, prominent: false) { model.stop() }
            case .results: EmptyView()
            }
            if model.showManager { ProtectionManager(model: model)}
        }
        .animation(.smooth(duration: 0.25), value: model.showManager)
        .onAppear { model.refreshEngine() }
        .restartBar(model.phase == .results && !model.showManager) { model.restart() }
    }

    private var stage: some View {
        ModuleStage(art: .protection, title: model.phase == .scanning ? "Recherche de menaces…" : "Protection",
                    subtitle: "Recherchez les logiciels malveillants et gardez la main sur vos traces et vos autorisations.",
                    capabilities: ProtectionModel.Section.allCases.map { Capability(symbol: $0.symbol, title: $0.title) }) {
            if model.phase == .scanning {
                Text(model.step).font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                if let prediction = model.timePrediction {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        if let seconds = prediction.displaySeconds(at: ProcessInfo.processInfo.systemUptime) {
                            let duration = Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
                            Text("Temps restant estimé : \(duration)")
                                .font(Theme.Typo.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } else if model.isInstalled {
                HStack {
                    Picker("Analyse", selection: $model.target) {
                        Text("Rapide").tag(ProtectionModel.Target.quick)
                        Text("Intermédiaire").tag(ProtectionModel.Target.intermediate)
                        Text("Complète").tag(ProtectionModel.Target.full)
                        if case .folder(let path) = model.target { Text((path as NSString).lastPathComponent).tag(model.target) }
                    }
                    .menuSurface()
                    Button("Dossier…") { model.chooseFolder() }.secondaryAction()
                }
                Toggle("Rechercher les apps potentiellement indésirables", isOn: $model.detectUnwantedApps)
                    .toggleStyle(Checkbox())
                if model.target == .intermediate {
                    Text("Davantage d’endroits et de types de fichiers : dossier personnel, apps, bibliothèques et éléments de démarrage.")
                        .font(Theme.Typo.caption).foregroundStyle(.secondary)
                }
            } else {
                AntivirusSetup(model: model)
            }
        }
    }

    private var results: some View {
        VStack(spacing: Theme.Spacing.l) {
            Text("Voici l'état de votre protection").font(.system(size: 26, weight: .semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.m), count: 3), spacing: Theme.Spacing.m) {
                tile(.threats, threatValue, threatCaption)
                tile(.privacy, "\(model.traces.count)", "types de traces de navigation")
                tile(.permissions, "\(ProtectionModel.permissionPanes.count)", "réglages sensibles à vérifier")
                tile(.startup, "\(model.startup.count)", "lancés par macOS pour des apps")
                tile(.system, "\(model.system.filter { $0.1 == true }.count)/\(model.system.count)", "protections actives")
                tile(.passwords, String(localized: "Nouveau"), "créé sur votre Mac, jamais enregistré")
            }
            if model.fullDiskAccess != .granted { FullDiskAccessBanner() }
            Spacer()
        }
        .frame(maxWidth: Theme.Layout.contentWidth)
        .padding(.horizontal, Theme.Spacing.xl).padding(.top, Theme.Spacing.l)
        .frame(maxWidth: .infinity)
    }

    private var threatValue: String {
        guard let s = model.scan else { return String(localized: "Non analysé") }
        if !s.threats.isEmpty { return "\(s.threats.count)" }
        return s.failed ? String(localized: "Échec") : s.cancelled ? String(localized: "Interrompu") : String(localized: "Rien trouvé")
    }

    private var threatCaption: LocalizedStringKey {
        guard let s = model.scan else { return model.isInstalled ? "analyse antivirus non lancée" : "antivirus non activé" }
        return "\(s.scanned) fichiers analysés"
    }

    private func tile(_ s: ProtectionModel.Section, _ value: String, _ caption: LocalizedStringKey) -> some View {
        ResultTile(title: s.title, value: value, caption: caption, isOn: .constant(false), showsToggle: false) {
            model.section = s
            model.showManager = true
        }
    }
}

/// Activation facultative : rien n'est téléchargé sans ce clic.
struct AntivirusSetup: View {
    @ObservedObject var model: ProtectionModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if !Antivirus.isSupported {
                Text("L'antivirus demande macOS 14.8 ou plus récent. Le reste fonctionne.").font(Theme.Typo.caption).foregroundStyle(.secondary)
            } else if model.isInstalling {
                HStack { ProgressView().controlSize(.small); Text("Téléchargement et vérification, environ une minute…").font(Theme.Typo.caption) }
            } else {
                Button("Activer l'antivirus") { Task { await model.install() } }
                Text("Gratuit et facultatif : 245 Mo à télécharger chez ClamAV. Utilise jusqu'à 1,5 Go de mémoire pendant une analyse, rien ensuite.")
                    .font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
            if let m = model.message { Text(m).font(Theme.Typo.caption) }
        }
    }
}

private struct ProtectionManager: View {
    private enum Confirmation: Identifiable {
        case traces, restore(QuarantinedItem), delete(QuarantinedItem), permissions(URL), uninstall
        var id: String { "\(self)" }
    }

    @ObservedObject var model: ProtectionModel
    @State private var confirmation: Confirmation?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Retour", systemImage: "chevron.left") { model.showManager = false }.buttonStyle(.borderless)
                Spacer()
                Text("Gestionnaire Protection").font(Theme.Typo.section)
                Spacer()
            }
            .padding(Theme.Spacing.m)
            Divider()
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(ProtectionModel.Section.allCases) { s in
                        SelectableRow(isSelected: model.section == s) { model.section = s; model.message = nil } label: {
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
            if let m = model.message { Label(m, systemImage: "info.circle").font(Theme.Typo.caption).padding(Theme.Spacing.s) }
            bottomBar
        }
        .managerPanel()
        .alert(alertTitle, isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }), presenting: confirmation) { c in
            switch c {
            case .traces: Button("Supprimer", role: .destructive) { model.removeTraces() }
            case .restore(let item): Button("Restaurer quand même", role: .destructive) { model.restore(item) }
            case .delete(let item): Button("Supprimer", role: .destructive) { model.delete(item) }
            case .permissions(let url): Button("Retirer", role: .destructive) { model.resetPermissions(url) }
            case .uninstall: Button("Désactiver", role: .destructive) { model.uninstall() }
            }
            Button("Annuler", role: .cancel) {}
        } message: { c in
            switch c {
            case .traces: Text("Ces données sont supprimées définitivement, sans passer par la Corbeille. Vos mots de passe et favoris ne sont pas touchés.")
            case .restore(let item): Text("Ce fichier a été reconnu comme « \(item.threat) ». Restaurez-le seulement si vous êtes certain qu'il s'agit d'une erreur.")
            case .delete: Text("Suppression définitive : impossible de le récupérer ensuite.")
            case .permissions(let url): Text("\(FileManager.default.displayName(atPath: url.path)) perdra l'accès à la caméra, au micro, aux fichiers, etc. macOS redemandera votre accord au besoin.")
            case .uninstall: Text("Le moteur et les signatures sont retirés. La quarantaine est conservée.")
            }
        }
    }

    private var alertTitle: LocalizedStringKey {
        switch confirmation {
        case .traces: "Supprimer ces traces ?"
        case .restore: "Restaurer un fichier dangereux ?"
        case .delete: "Supprimer ce fichier ?"
        case .permissions: "Retirer toutes les autorisations ?"
        case .uninstall, nil: "Désactiver l'antivirus ?"
        }
    }

    @ViewBuilder private var content: some View {
        switch model.section {
        case .threats: threats
        case .privacy:
            Text("Rien n'est coché d'office. Fermez le navigateur avant. L'historique de Firefox n'est pas proposé : il partage son fichier avec vos favoris.")
                .font(Theme.Typo.caption).foregroundStyle(.secondary)
            if model.fullDiskAccess != .granted { FullDiskAccessBanner() }
            ForEach(model.traces) { t in
                let name = [t.browser, t.profile].filter { !$0.isEmpty }.joined(separator: " · ")
                DetailRow("hand.raised", Text(ProtectionModel.title(t.kind)) + Text(verbatim: " — " + name), Text(ProtectionModel.detail(t))) {
                    Text(Bytes.string(t.size)).font(Theme.Typo.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Toggle(isOn: binding($model.selectedTraces, t.id)) { Text(ProtectionModel.title(t.kind)) + Text(verbatim: " — " + name) }.toggleStyle(Checkbox(showsLabel: false))
                }
                .filePreviews(t.paths.map { URL(fileURLWithPath: $0) })
            }
        case .permissions:
            Text("macOS ne laisse aucune app lire les autorisations des autres. Vérifiez-les ici, dans les Réglages Système.")
                .font(Theme.Typo.caption).foregroundStyle(.secondary)
            ForEach(ProtectionModel.permissionPanes, id: \.2) { p in
                DetailRow(p.1, Text(p.0), Text("Voir quelles apps y ont accès")) {
                    Button("Ouvrir") { ProtectionModel.openPane("com.apple.preference.security?" + p.2) }.buttonStyle(PillStyle())
                }
            }
            Button("Retirer toutes les autorisations d'une app…") {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.application]
                panel.directoryURL = URL(fileURLWithPath: "/Applications")
                if panel.runModal() == .OK, let url = panel.url { confirmation = .permissions(url) }
            }
        case .startup:
            Text("Un éditeur non identifié n'est pas forcément dangereux, mais mérite un coup d'œil. Pour désactiver un élément : Performances.")
                .font(Theme.Typo.caption).foregroundStyle(.secondary)
            ForEach(model.startup, id: \.item.id) { entry in
                DetailRow("power", Text(entry.item.label), Text(entry.item.program)) {
                    switch entry.signature {
                    case .signed(let team): Text("Éditeur vérifié (\(team))").font(Theme.Typo.caption).foregroundStyle(.secondary)
                    case .unidentified: RiskTag(level: .manual)
                    case .missing: Text("Programme introuvable").font(Theme.Typo.caption).foregroundStyle(.secondary)
                    }
                }
                .filePreview(URL(fileURLWithPath: entry.item.plist))
            }
        case .system:
            ForEach(model.system, id: \.0) { p, on in
                let text = ProtectionModel.text(p)
                DetailRow("lock.shield", Text(text.title), Text(text.detail)) {
                    Circle().fill(on == true ? Theme.ok : Theme.caution).frame(width: 6, height: 6).accessibilityHidden(true)
                    Text(on.map { $0 ? "Activé" : "Désactivé" } ?? "Non vérifiable").font(Theme.Typo.caption).foregroundStyle(.secondary)
                    if on != true { Button("Ouvrir les Réglages") { ProtectionModel.openPane(text.pane) }.buttonStyle(PillStyle()) }
                }
            }
        case .passwords: PasswordPanel()
        }
    }

    @ViewBuilder private var threats: some View {
        if !model.isInstalled {
            AntivirusSetup(model: model)
        } else {
            DetailRow("checkmark.shield", Text(verbatim: Antivirus.engineName),
                      Text("Signatures du \(model.signaturesDate?.formatted(date: .abbreviated, time: .shortened) ?? "—")")) {
                Button("Désactiver") { confirmation = .uninstall }.buttonStyle(PillStyle())
            }
        }
        if let s = model.scan {
            if model.scannedTarget == .intermediate {
                if let seconds = s.elapsedSeconds {
                    let elapsed = Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))
                    Text("Durée de l’analyse : \(elapsed)").font(Theme.Typo.caption)
                }
                if let peak = s.peakEngineBytes {
                    Text("Pic mémoire mesuré du moteur : \(Bytes.string(peak))").font(Theme.Typo.caption)
                } else {
                    Text("Mémoire du moteur non mesurée.").font(Theme.Typo.caption).foregroundStyle(.secondary)
                }
            }
            if s.failed { Text("L'analyse a échoué : aucun résultat n'est garanti. Réessayez.") }
            if s.cancelled { Text("Analyse interrompue : résultats partiels.") }
            if s.threats.isEmpty && !s.failed && s.scanned > 0 {
                Text("Aucune menace connue dans les \(s.scanned) fichiers analysés. Ce n'est pas une garantie : aucun antivirus ne détecte tout.").font(Theme.Typo.body)
            }
            if s.reused > 0 {
                Text("Dont \(s.reused) déjà vérifiés depuis moins de 7 jours et inchangés. L’analyse complète relit tout.").font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
            if s.skipped > 0 { Text("\(s.skipped) fichiers non analysés (illisibles ou trop gros).").font(Theme.Typo.caption).foregroundStyle(.secondary) }
            ForEach(s.threats.filter { !$0.isPotentiallyUnwanted }) { threatRow($0) }
            let possible = s.threats.filter(\.isPotentiallyUnwanted)
            if !possible.isEmpty {
                Text("Apps potentiellement indésirables").font(Theme.Typo.section)
                Text("Ces détections sont à examiner. Elles peuvent concerner des apps légitimes et restent décochées.")
                    .font(Theme.Typo.caption).foregroundStyle(.secondary)
                ForEach(possible) { threatRow($0) }
            }
        }
        if !model.quarantine.isEmpty {
            Text("Quarantaine").font(Theme.Typo.section).padding(.top, Theme.Spacing.m)
            ForEach(model.quarantine) { item in
                DetailRow("archivebox", Text((item.originalPath as NSString).lastPathComponent), Text("\(item.threat) · \(item.date.formatted(date: .abbreviated, time: .shortened))")) {
                    Button("Restaurer…") { confirmation = .restore(item) }.buttonStyle(PillStyle())
                    Button("Supprimer…") { confirmation = .delete(item) }.buttonStyle(PillStyle())
                }
            }
        }
    }

    private func threatRow(_ item: Threat) -> some View {
        DetailRow(item.isPotentiallyUnwanted ? "questionmark.shield" : "ladybug", Text(item.name), Text(item.path)) {
            if item.isPotentiallyUnwanted { RiskTag(level: .manual) }
            Button("Afficher dans le Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
            }.buttonStyle(PillStyle())
            Toggle(item.name, isOn: binding($model.selectedThreats, item.id)).toggleStyle(Checkbox(showsLabel: false))
        }
        .filePreview(URL(fileURLWithPath: item.path))
    }

    @ViewBuilder private var bottomBar: some View {
        if model.section == .threats && model.scan?.threats.isEmpty == false {
            bar("\(model.selectedThreats.count) éléments sélectionnés", "Mettre en quarantaine", model.selectedThreats.isEmpty) { model.isolateSelection() }
        } else if model.section == .privacy {
            bar("\(model.selectedTraces.count) éléments sélectionnés", "Supprimer", model.selectedTraces.isEmpty) { confirmation = .traces }
        }
    }

    private func bar(_ text: LocalizedStringKey, _ action: LocalizedStringKey, _ disabled: Bool, run: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Spacer()
                Text(text).font(Theme.Typo.body)
                Spacer()
                Button(action, action: run).primaryAction().disabled(disabled)
            }
            .padding(.horizontal, Theme.Spacing.l).padding(.vertical, Theme.Spacing.s)
        }
    }

    private func binding(_ set: Binding<Set<String>>, _ id: String) -> Binding<Bool> {
        Binding(get: { set.wrappedValue.contains(id) }, set: { if $0 { set.wrappedValue.insert(id) } else { set.wrappedValue.remove(id) } })
    }
}

private struct PasswordPanel: View {
    @State private var phrase = false
    @State private var length = 20.0
    @State private var words = 6
    @State private var digits = true
    @State private var symbols = true
    @State private var avoidAmbiguous = true
    @State private var password = ""
    @State private var copied = false

    private var entropy: Int {
        phrase ? PasswordGenerator.entropy(length: words, choices: PasswordGenerator.wordCount)
            : PasswordGenerator.entropy(length: Int(length), choices: PasswordGenerator.alphabet(digits: digits, symbols: symbols, avoidAmbiguous: avoidAmbiguous).count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text(password).font(.system(size: 20, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).card(padding: Theme.Spacing.l)
            Text("Solidité : environ \(entropy) bits. Au-delà de 70, il est hors de portée en pratique.").font(Theme.Typo.caption).foregroundStyle(.secondary)
            HStack {
                Button("Copier") { copy() }.primaryAction()
                Button("Nouveau") { generate() }.secondaryAction()
                if copied { Text("Copié. Effacé du presse-papiers dans 60 secondes.").font(Theme.Typo.caption).foregroundStyle(.secondary) }
            }
            Picker("Type", selection: $phrase) {
                Text("Mot de passe").tag(false)
                Text("Phrase de mots anglais").tag(true)
            }
            .pickerStyle(.segmented).fixedSize()
            if phrase {
                Stepper("\(words) mots", value: $words, in: 4...10).fixedSize()
            } else {
                HStack { Slider(value: $length, in: 8...64, step: 1) { Text("Longueur") }.frame(width: 320).windowControlSurface(); Text("\(Int(length))").monospacedDigit() }
                Toggle("Chiffres", isOn: $digits).toggleStyle(.switch).windowControlSurface()
                Toggle("Symboles", isOn: $symbols).toggleStyle(.switch).windowControlSurface()
                Toggle("Éviter les caractères qui se ressemblent (l, 1, O, 0)", isOn: $avoidAmbiguous).toggleStyle(.switch).windowControlSurface()
            }
            Text("Créé sur votre Mac, jamais enregistré ni envoyé.").font(Theme.Typo.caption).foregroundStyle(.tertiary)
        }
        .onAppear(perform: generate)
        .onChange(of: [phrase, digits, symbols, avoidAmbiguous]) { generate() }
        .onChange(of: length) { generate() }
        .onChange(of: words) { generate() }
    }

    private func generate() {
        copied = false
        password = phrase ? PasswordGenerator.passphrase(words: words)
            : PasswordGenerator.password(length: Int(length), digits: digits, symbols: symbols, avoidAmbiguous: avoidAmbiguous)
    }

    private func copy() {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(password, forType: .string)
        // Convention suivie par les gestionnaires de presse-papiers : ne pas garder ce contenu.
        board.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        copied = true
        let change = board.changeCount
        Task {
            try? await Task.sleep(for: .seconds(60))
            if NSPasteboard.general.changeCount == change { NSPasteboard.general.clearContents() }
            copied = false
        }
    }
}
