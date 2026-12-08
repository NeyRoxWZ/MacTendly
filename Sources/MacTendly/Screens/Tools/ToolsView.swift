import AppKit
import MacTendlyKit
import SwiftUI

/// Un outil = un raccourci vers un moteur existant, sans analyse globale.
struct MacTool: Identifiable {
    /// Stable : les favoris en dépendent.
    let id: String
    let symbol: String
    let title: String
    let detail: String
    var opens = false
    let run: @MainActor () -> Void

    @MainActor static func all(adBlock: @escaping @MainActor () -> Void,
                               brokenPreferences: @escaping @MainActor () -> Void,
                               deletedAccounts: @escaping @MainActor () -> Void) -> [MacTool] {
        let app = AppState.shared, m = app.modules, excluded = { app.exclusions.paths }
        // Une opération en cours dans un module n'est jamais interrompue : on l'affiche simplement.
        func cleanup(_ c: CleanupCategory) -> @MainActor () -> Void {
            { if ![.scanning, .executing].contains(m.cleanup.phase) { m.cleanup.startScan(exclusions: excluded(), focus: c) }; app.section = .cleanup }
        }
        func files(_ c: MyFilesCategory) -> @MainActor () -> Void { { if m.myFiles.phase != .scanning { m.myFiles.startScan(focus: c) }; app.section = .myFiles } }
        func apps(_ s: ApplicationsModel.Section) -> @MainActor () -> Void { { if m.applications.phase != .scanning { m.applications.startScan(focus: s) }; app.section = .applications } }
        func speed(_ s: PerformanceModel.Section) -> @MainActor () -> Void {
            { if m.performance.phase != .scanning && !m.performance.isWorking { m.performance.startScan(focus: s) }; app.section = .performance }
        }
        func protection(_ s: ProtectionModel.Section) -> @MainActor () -> Void {
            { if m.protection.phase != .scanning { m.protection.startScan(exclusions: excluded(), focus: s) }; app.section = .protection }
        }
        let first = [
            MacTool(id: "screenCleaning", symbol: "sparkles.tv", title: String(localized: "Nettoyage de l'écran"),
                    detail: String(localized: "Écran noir et clavier en pause pendant une minute, le temps de tout essuyer."), opens: true) { ScreenCleaning.shared.start() },
            MacTool(id: "adBlock", symbol: "hand.raised.slash", title: String(localized: "Bloqueur de publicités"),
                    detail: String(localized: "Ouvre la page officielle de l'extension gratuite adaptée à votre navigateur."), opens: true, run: adBlock),
        ]
        let rest = [
            MacTool(id: "brokenPreferences", symbol: "doc.badge.gearshape", title: String(localized: "Réglages cassés"),
                    detail: String(localized: "Repérez les fichiers de réglages d’apps dont le format est illisible."), run: brokenPreferences),
            MacTool(id: "deletedAccounts", symbol: "person.crop.circle.badge.minus", title: String(localized: "Comptes supprimés"),
                    detail: String(localized: "Retrouvez les archives conservées par macOS et l’espace qu’elles occupent."), opens: true, run: deletedAccounts),
            MacTool(id: "passwords", symbol: "key", title: String(localized: "Générateur de mots de passe"), detail: String(localized: "Mots de passe ou phrases solides, créés sur votre Mac."), opens: true, run: protection(.passwords)),
            MacTool(id: "aiJunk", symbol: "cpu", title: String(localized: "Fichiers IA inutiles"), detail: String(localized: "Caches et modèles laissés par les outils d'IA."), run: cleanup(.aiJunk)),
            MacTool(id: "permissions", symbol: "lock.app.dashed", title: String(localized: "Autorisations des applications"), detail: String(localized: "Caméra, micro, fichiers : vérifiez qui a accès à quoi."), opens: true, run: protection(.permissions)),
            MacTool(id: "trash", symbol: "trash", title: String(localized: "Corbeilles"), detail: String(localized: "Corbeille du Mac et des disques connectés."), run: cleanup(.trashBins)),
            MacTool(id: "uninstaller", symbol: "trash.square", title: String(localized: "Désinstallateur"), detail: String(localized: "Retirez une app avec tous ses fichiers."), run: apps(.uninstaller)),
            MacTool(id: "duplicates", symbol: "square.on.square", title: String(localized: "Doublons"), detail: String(localized: "Fichiers identiques, vérifiés octet par octet."), run: files(.duplicates)),
            MacTool(id: "malware", symbol: "ladybug", title: String(localized: "Logiciels malveillants"), detail: String(localized: "Analyse antivirus rapide, si vous l'avez activé."), run: protection(.threats)),
            MacTool(id: "background", symbol: "gearshape.2", title: String(localized: "Éléments d'arrière-plan"), detail: String(localized: "Agents et services lancés sans vous le dire."), run: speed(.background)),
            MacTool(id: "login", symbol: "power", title: String(localized: "Éléments d'ouverture"), detail: String(localized: "Ce qui démarre avec votre session."), run: speed(.login)),
            MacTool(id: "privacy", symbol: "hand.raised", title: String(localized: "Confidentialité"), detail: String(localized: "Historique, cookies et éléments récents."), run: protection(.privacy)),
            MacTool(id: "similar", symbol: "photo.on.rectangle", title: String(localized: "Images similaires"), detail: String(localized: "Photos presque identiques, à comparer avant de trier."), run: files(.similar)),
            MacTool(id: "updates", symbol: "arrow.triangle.2.circlepath", title: String(localized: "Mises à jour"), detail: String(localized: "Nouvelles versions de vos apps."), run: apps(.updates)),
            MacTool(id: "mail", symbol: "paperclip", title: String(localized: "Pièces jointes Mail"), detail: String(localized: "Copies locales des pièces jointes déjà ouvertes."), run: cleanup(.mailAttachments)),
            MacTool(id: "leftovers", symbol: "puzzlepiece.extension", title: String(localized: "Résidus d'applications"), detail: String(localized: "Fichiers d'apps déjà supprimées."), run: apps(.leftovers)),
            MacTool(id: "systemJunk", symbol: "internaldrive", title: String(localized: "Fichiers système inutiles"), detail: String(localized: "Caches et journaux que le Mac recrée."), run: cleanup(.systemJunk)),
            MacTool(id: "devJunk", symbol: "hammer", title: String(localized: "Outils de développement"), detail: String(localized: "Restes de Xcode, Homebrew, npm, Docker, etc."), run: cleanup(.devJunk)),
            MacTool(id: "maintenance", symbol: "wrench.adjustable", title: String(localized: "Tâches d'entretien"), detail: String(localized: "DNS, Spotlight, permissions, instantanés Time Machine."), run: speed(.maintenance)),
            MacTool(id: "diagnosis", symbol: "waveform.path.ecg", title: String(localized: "Diagnostic des ralentissements"), detail: String(localized: "30 secondes de mesures pour trouver la cause."), run: speed(.diagnosis)),
            MacTool(id: "crashes", symbol: "exclamationmark.triangle", title: String(localized: "Apps qui plantent"), detail: String(localized: "D'après les rapports de macOS des 30 derniers jours."), run: speed(.crashes)),
            MacTool(id: "downloads", symbol: "arrow.down.circle", title: String(localized: "Téléchargements"), detail: String(localized: "Triés par app d'origine."), run: files(.downloads)),
            MacTool(id: "large", symbol: "doc.badge.ellipsis", title: String(localized: "Fichiers volumineux et anciens"), detail: String(localized: "Tout ce qui dépasse 50 Mo."), run: files(.large)),
            MacTool(id: "systemProtection", symbol: "lock.shield", title: String(localized: "Protections de macOS"), detail: String(localized: "FileVault, pare-feu, Gatekeeper : sont-ils actifs ?"), opens: true, run: protection(.system)),
            MacTool(id: "storageMap", symbol: "circle.circle", title: String(localized: "Carte du stockage"), detail: String(localized: "Ce qui occupe votre disque, dossier par dossier."), opens: true) { app.section = .storageMap },
        ]
        return first + rest.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

struct ToolsView: View {
    @AppStorage(Pref.favorites) private var favoriteList = ""
    @State private var query = ""
    @State private var showAdBlock = false
    @State private var showBrokenPreferences = false
    @State private var showDeletedAccounts = false

    private var favorites: Set<String> { Set(favoriteList.split(separator: ",").map(String.init)) }

    private var tools: [MacTool] {
        let all = MacTool.all(adBlock: { showAdBlock = true }, brokenPreferences: { showBrokenPreferences = true },
                              deletedAccounts: { showDeletedAccounts = true })
            .filter { query.isEmpty || $0.title.localizedStandardContains(query) || $0.detail.localizedStandardContains(query) }
        return all.filter { favorites.contains($0.id) } + all.filter { !favorites.contains($0.id) }
    }

    var body: some View {
        ScrollingPage(title: "Mes outils", subtitle: "Chaque outil, directement, sans analyse globale.") {
            TextField("Rechercher", text: $query).searchSurface().frame(width: 200)
        } content: {
            if tools.isEmpty { ContentUnavailableView.search(text: query) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.m), count: 3), spacing: Theme.Spacing.m) {
                ForEach(tools) { tool in
                    ToolCard(tool: tool, isFavorite: favorites.contains(tool.id)) {
                        favoriteList = favorites.symmetricDifference([tool.id]).sorted().joined(separator: ",")
                    }
                }
            }
        }
        .sheet(isPresented: $showAdBlock) { AdBlockSheet() }
        .sheet(isPresented: $showBrokenPreferences) { BrokenPreferencesSheet() }
        .sheet(isPresented: $showDeletedAccounts) { DeletedAccountsSheet() }
    }
}

private struct ToolCard: View {
    let tool: MacTool
    let isFavorite: Bool
    let toggleFavorite: () -> Void
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack {
                Image(systemName: tool.symbol).font(.system(size: 18)).foregroundStyle(Theme.accent).frame(height: 24)
                Spacer()
                Button(isFavorite ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: isFavorite ? "star.fill" : "star", action: toggleFavorite)
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                    .opacity(isFavorite || hover ? 1 : 0) // reste accessible au clavier et à VoiceOver
            }
            Text(tool.title).font(Theme.Typo.section)
            Text(tool.detail).font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(3)
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(tool.opens ? "Ouvrir" : "Analyser", action: tool.run).buttonStyle(PillStyle()).accessibilityLabel(Text(tool.title))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .card(padding: Theme.Spacing.m)
        .onHover { hover = $0 }
    }
}

/// Pas de bloqueur maison : les extensions gratuites reconnues font mieux.
private struct AdBlockSheet: View {
    private struct Browser: Identifiable {
        let id: String
        let app: URL
        let advice: LocalizedStringKey
        let link: String?
    }

    @Environment(\.dismiss) private var dismiss

    private static let store = "https://chromewebstore.google.com/detail/ddkjiahejlhfcafbddmgiahcphecmpfh"
    private static let known: [(String, LocalizedStringKey, String?)] = [
        ("com.apple.Safari", "uBlock Origin Lite, sur l'App Store", "https://apps.apple.com/app/id6745342698"),
        ("com.google.Chrome", "uBlock Origin Lite, sur le Chrome Web Store", store),
        ("company.thebrowser.Browser", "uBlock Origin Lite, sur le Chrome Web Store", store),
        ("com.vivaldi.Vivaldi", "uBlock Origin Lite, sur le Chrome Web Store", store),
        ("com.microsoft.edgemac", "uBlock Origin Lite, sur Edge Add-ons", "https://microsoftedge.microsoft.com/addons/detail/cimighlppcgcoapaliogpjjdehbnofhn"),
        ("org.mozilla.firefox", "uBlock Origin, sur Firefox Add-ons", "https://addons.mozilla.org/firefox/addon/ublock-origin/"),
        ("com.brave.Browser", "Déjà intégré : Brave bloque les publicités tout seul.", nil),
    ]

    private var browsers: [Browser] {
        Self.known.compactMap { id, advice, link in NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { Browser(id: id, app: $0, advice: advice, link: link) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            ScreenHeader(title: "Bloqueur de publicités", subtitle: "Extensions gratuites et open source. Vous gardez la main sur l'installation.")
            ForEach(browsers) { b in
                HStack(spacing: Theme.Spacing.m) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: b.app.path)).resizable().frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(FileManager.default.displayName(atPath: b.app.path)).font(Theme.Typo.body.weight(.medium))
                        Text(b.advice).font(Theme.Typo.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let link = b.link.flatMap(URL.init(string:)) {
                        Button("Ouvrir la page") { NSWorkspace.shared.open([link], withApplicationAt: b.app, configuration: NSWorkspace.OpenConfiguration()) }
                    }
                }
            }
            HStack { Spacer(); Button("Fermer") { dismiss() }.secondaryAction().keyboardShortcut(.cancelAction) }
        }
        .padding(Theme.Spacing.xl)
        .frame(width: 520)
    }
}
