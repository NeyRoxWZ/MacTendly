import AppKit
import MacTendlyKit
import ServiceManagement
import SwiftUI

/// Modules inclus dans l'Analyse intelligente.
struct ScanSettings: View {
    @AppStorage(Pref.smartExcluded) private var excluded = ""

    var body: some View {
        Form {
            Section("Inclure dans l'Analyse intelligente") {
                ForEach(SmartScanModel.sections) { s in
                    let list = Set(excluded.split(separator: ",").map(String.init))
                    Toggle(isOn: Binding(get: { !list.contains(s.rawValue) }, set: { on in excluded = (on ? list.subtracting([s.rawValue]) : list.union([s.rawValue])).sorted().joined(separator: ",") })) {
                        Label(s.title, systemImage: s.symbol)
                    }
                    // Au moins un module reste inclus.
                    .disabled(!list.contains(s.rawValue) && list.count == SmartScanModel.sections.count - 1)
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Interrupteur du menu : partagé par les Réglages et l'accueil.
struct MenuToggle: View {
    @AppStorage(Pref.menu) private var menu = false

    var body: some View {
        Toggle("Afficher MacTendly dans la barre des menus", isOn: $menu)
            .onChange(of: menu) { BackgroundMonitor.shared.refresh() }
    }
}

struct MenuSettings: View {
    @AppStorage(Pref.menu) private var menu = false
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var problem = false

    var body: some View {
        Form {
            Section {
                MenuToggle()
                Text("État du Mac, stockage, mémoire, batterie, processeur, réseau et appareils. Aucune mesure tant que le menu est fermé.")
                    .font(Theme.Typo.caption).foregroundStyle(.secondary)
                Toggle("Ouvrir avec la session", isOn: Binding(get: { atLogin }, set: setLogin)).disabled(!menu && !atLogin)
                if problem {
                    Text("macOS n'a pas validé ce choix. Placez MacTendly dans Applications, puis vérifiez les Réglages Système.").font(Theme.Typo.caption)
                    Button("Ouvrir les Réglages") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func setLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
        atLogin = SMAppService.mainApp.status == .enabled
        problem = atLogin != on
    }
}

struct NotificationSettings: View {
    @AppStorage(Pref.menu) private var menu = false
    @AppStorage(Pref.reminderDays) private var days = 14
    @AppStorage(Pref.trashLimit) private var trash = 5
    @AppStorage(Pref.diskLimit) private var disk = 20
    @State private var denied = false

    var body: some View {
        Form {
            if !menu {
                Section {
                    Text("Les alertes fonctionnent quand le menu est activé : sinon, MacTendly ne tourne pas en arrière-plan.").font(Theme.Typo.caption).foregroundStyle(.secondary)
                    MenuToggle()
                }
            }
            Section("Général") {
                AlertToggle(kind: .scanReminder, title: "Rappel d'Analyse intelligente", denied: $denied)
                Picker("Après", selection: $days) { ForEach([7, 14, 30], id: \.self) { Text("\($0) jours").tag($0) } }
                AlertToggle(kind: .trash, title: "Corbeille trop pleine", denied: $denied)
                Picker("Au-delà de", selection: $trash) { ForEach([2, 5, 10, 20], id: \.self) { Text("\($0) Go").tag($0) } }
                AlertToggle(kind: .deviceBattery, title: "Batterie faible d'un appareil Bluetooth", denied: $denied)
                AlertToggle(kind: .memory, title: "Mémoire saturée", denied: $denied)
            }
            Section("Espace disque") {
                AlertToggle(kind: .diskSpace, title: "Espace libre insuffisant", denied: $denied)
                AlertToggle(kind: .externalDrive, title: "Branchement d’un disque externe ou d’une clé USB", denied: $denied)
                Picker("En dessous de", selection: $disk) { ForEach([10, 20, 50], id: \.self) { Text("\($0) Go").tag($0) } }
            }
            Section("Applications") {
                AlertToggle(kind: .appTrashed, title: "Fichiers laissés par une app mise à la Corbeille", denied: $denied)
            }
            if denied { NotificationsDenied() }
        }
        .formStyle(.grouped)
    }
}

/// Alerte : l'autorisation de macOS est demandée à la première activation.
private struct AlertToggle: View {
    let title: LocalizedStringKey
    @Binding var denied: Bool
    @AppStorage private var on: Bool

    init(kind: AlertKind, title: LocalizedStringKey, denied: Binding<Bool>) {
        self.title = title
        _denied = denied
        _on = AppStorage(wrappedValue: false, Pref.alert(kind.rawValue))
    }

    var body: some View {
        Toggle(title, isOn: Binding(get: { on }, set: { value in
            on = value
            BackgroundMonitor.shared.refresh()
            if value { Task { denied = await !BackgroundMonitor.authorize() } }
        }))
    }
}

private struct NotificationsDenied: View {
    var body: some View {
        Section {
            Text("macOS bloque les notifications de MacTendly.").font(Theme.Typo.caption)
            Button("Ouvrir les Réglages") { ProtectionModel.openPane("com.apple.Notifications-Settings.extension") }
        }
    }
}

struct ProtectionSettings: View {
    @AppStorage(Pref.menu) private var menu = false
    @AppStorage(Pref.realtime) private var realtime = false
    @AppStorage(Pref.weeklyScan) private var weekly = false
    @State private var denied = false

    private var ready: Bool { Antivirus().isInstalled && PermissionProbe.fullDiskAccess() == .granted }

    var body: some View {
        Form {
            if !ready {
                Section { Text("Activez d'abord l'antivirus dans Protection et l'accès complet au disque.").font(Theme.Typo.caption).foregroundStyle(.secondary) }
            }
            if !menu { Section { MenuToggle() } }
            Section {
                Toggle("Analyser les nouveaux téléchargements", isOn: $realtime)
                Text("Chaque nouveau fichier à risque est analysé peu après son arrivée. Utilise environ 1 Go de mémoire pendant quelques secondes, à chaque fois.")
                    .font(Theme.Typo.caption).foregroundStyle(.secondary)
                Toggle("Analyse rapide chaque semaine", isOn: $weekly)
                Text("Environ deux minutes, seulement sur secteur et hors mode économie d'énergie.").font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
            .disabled(!ready || !menu)
            Text("Vous êtes prévenu si une menace est trouvée. Rien n'est retiré sans votre accord.").font(Theme.Typo.caption).foregroundStyle(.secondary)
            if denied { NotificationsDenied() }
        }
        .formStyle(.grouped)
        .onChange(of: [realtime, weekly]) { _, new in
            BackgroundMonitor.shared.refresh()
            if new.contains(true) { Task { denied = await !BackgroundMonitor.authorize() } }
        }
    }
}
