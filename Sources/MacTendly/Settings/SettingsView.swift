import AppKit
import MacTendlyKit
import SwiftUI

/// Exclusions choisies par l'utilisateur : jamais analysées ni supprimées.
/// Transmises telles quelles à `FileSafety` (chemins canoniques).
@MainActor
final class ExclusionStore: ObservableObject {
    private static let key = "exclusions.v1"
    @Published private(set) var paths: [String]

    init() { paths = UserDefaults.standard.stringArray(forKey: Self.key) ?? [] }

    func add(_ url: URL) {
        guard let canonical = FileInspector.realPath(url.path), !paths.contains(canonical) else { return }
        paths.append(canonical)
        paths.sort()
        save()
    }

    func remove(_ path: String) {
        paths.removeAll { $0 == path }
        save()
    }

    private func save() { UserDefaults.standard.set(paths, forKey: Self.key) }
}

/// Onglets des réglages dans leur ordre d’affichage.
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("Général", systemImage: "gearshape") }
            ScanSettings().tabItem { Label("Analyse", systemImage: "sparkle") }
            NotificationSettings().tabItem { Label("Notifications", systemImage: "bell") }
            MenuSettings().tabItem { Label("Menu", systemImage: "menubar.rectangle") }
            ProtectionSettings().tabItem { Label("Protection", systemImage: "checkmark.shield") }
            ExclusionSettings().tabItem { Label("Liste d'exclusion", systemImage: "eye.slash") }
            AboutSettings().tabItem { Label("À propos", systemImage: "info.circle") }
        }
        .frame(width: 640, height: 460)
    }
}

private struct GeneralSettings: View {
    @AppStorage(Pref.onboarded) private var onboarded = true
    @AppStorage(Pref.completionSounds) private var completionSounds = false
    @State private var fda = PermissionProbe.fullDiskAccess()

    var body: some View {
        Form {
            Section { AppLanguagePicker() }
            Section("Ce Mac") {
                LabeledContent("macOS", value: SystemInfo.osNumber)
                LabeledContent("Architecture", value: SystemInfo.architecture)
            }
            Section("Sons") {
                Toggle("Jouer un son à la fin d’une analyse ou d’un nettoyage", isOn: $completionSounds)
            }
            Section("Autorisations") {
                LabeledContent("Accès complet au disque") {
                    HStack {
                        Text(fdaText).foregroundStyle(.secondary)
                        Button("Ouvrir les Réglages") {
                            if fda == .granted {
                                ProtectionModel.openPane("com.apple.preference.security?Privacy_AllFiles")
                            } else {
                                DiskAccessGuide.shared.show()
                            }
                        }
                    }
                }
                Text("Sans cet accès, MacTendly fonctionne mais ne voit pas tout (Safari, Mail, certains caches).")
                    .font(Theme.Typo.caption).foregroundStyle(.secondary)
                Button("Vérifier à nouveau") { fda = PermissionProbe.fullDiskAccess() }
            }
            Section { Button("Revoir l'accueil") { onboarded = false; AppState.shared.show() } }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            fda = PermissionProbe.fullDiskAccess()
            if fda == .granted { DiskAccessGuide.shared.close() }
        }
        .onDisappear { DiskAccessGuide.shared.close() }
    }

    private var fdaText: LocalizedStringKey {
        switch fda {
        case .granted: "Accordé"
        case .denied: "Non accordé"
        case .unknown: "Indéterminé"
        }
    }
}

private struct ExclusionSettings: View {
    @EnvironmentObject private var store: ExclusionStore
    @State private var selection: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Ces dossiers et fichiers ne seront jamais analysés ni supprimés.")
                .font(Theme.Typo.body).foregroundStyle(.secondary)
            List(store.paths, id: \.self, selection: $selection) { path in
                Label(path, systemImage: "folder")
                    .filePreview(URL(fileURLWithPath: path))
            }
            .overlay {
                if store.paths.isEmpty {
                    Text("Aucune exclusion").foregroundStyle(.tertiary)
                }
            }
            HStack {
                Button("Ajouter…", systemImage: "plus") { pick() }
                Button("Retirer", systemImage: "minus") {
                    if let selection { store.remove(selection) }
                }
                .disabled(selection == nil)
            }
        }
        .padding(Theme.Spacing.l)
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Exclure")
        guard panel.runModal() == .OK else { return }
        panel.urls.forEach(store.add)
    }
}

private struct AboutSettings: View {
    @ObservedObject private var updates = MacTendlyUpdates.shared

    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: MacTendlyUpdates.version ?? "dev")
                LabeledContent("Licence", value: "GPL-3.0")
                Text("Gratuit, sans compte, sans publicité, sans télémétrie.")
                    .font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
            Section("Mise à jour de MacTendly") {
                Button("Rechercher les mises à jour de MacTendly") {
                    Task { await updates.check() }
                }
                .disabled(updates.isChecking || updates.isInstalling || MacTendlyUpdates.version == nil)
                if updates.isInstalling {
                    ProgressView("Installation de MacTendly…")
                } else if updates.isChecking {
                    ProgressView("Recherche d’une mise à jour…")
                } else {
                    switch updates.result {
                    case .current:
                        Text("MacTendly est à jour.")
                    case .available(let release):
                        Text("MacTendly \(release.version) est disponible.")
                        Button("Installer") { Task { await updates.install(release) } }
                    case .unavailable:
                        Text("Impossible de vérifier les mises à jour. Réessayez plus tard.")
                    case nil:
                        EmptyView()
                    }
                }
            }
            Section("Composants tiers") {
                Text("Règles de nettoyage de Mole (GPL-3.0). Règles antimalware de BinaryAlert, Airbnb (Apache-2.0). Liste de mots de l'EFF (CC BY). Antivirus ClamAV, Cisco (GPL-2.0), téléchargé seulement si vous l'activez.")
                    .font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
