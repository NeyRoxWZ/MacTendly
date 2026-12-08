import AppKit
import MacTendlyKit
import SwiftUI

/// Premier lancement : 4 écrans, tous passables. Rien n'est activé sans un geste de l'utilisateur.
struct OnboardingView: View {
    /// `true` : lancer une première analyse.
    let finish: (Bool) -> Void
    @State private var step = 0
    @State private var access = PermissionProbe.fullDiskAccess()
    @StateObject private var protection = ProtectionModel()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Spacing.xl * 2) {
                ModuleEmblem(section: [.smartScan, .applications, .protection, .tools][step])
                VStack(alignment: .leading, spacing: Theme.Spacing.l) { content }.frame(width: 420, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                if step == 0 { Button("Passer") { finish(false) }.secondaryAction() } else { Button("Retour") { step -= 1 }.secondaryAction() }
                Spacer()
                Text("\(step + 1) sur 4").font(Theme.Typo.caption).foregroundStyle(.tertiary)
                Spacer()
                if step < 3 {
                    Button("Suivant") { step += 1 }.primaryAction().keyboardShortcut(.defaultAction)
                } else {
                    Button("Plus tard") { finish(false) }.secondaryAction()
                    Button("Lancer une analyse") { finish(true) }.primaryAction().keyboardShortcut(.defaultAction).disabled(protection.isInstalling)
                }
            }
            .frame(maxWidth: Theme.Layout.contentWidth)
            .padding(Theme.Spacing.xl)
        }
        // Revenir des Réglages Système met l'état à jour tout seul.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            access = PermissionProbe.fullDiskAccess()
            if access == .granted { DiskAccessGuide.shared.close() }
        }
        .onChange(of: step) { _, step in
            if step != 2 { DiskAccessGuide.shared.close() }
        }
        .onDisappear { DiskAccessGuide.shared.close() }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case 0:
            header("Bienvenue dans MacTendly", "Nettoyez, protégez et comprenez votre Mac. Gratuit et open source (GPL-3.0).")
            point("eye.slash", "Sans compte, sans publicité, sans télémétrie.")
            point("hand.raised", "Rien n'est supprimé sans votre accord.")
            point("arrow.uturn.backward", "Vos fichiers passent par la Corbeille ; seuls les fichiers que le Mac recrée sont supprimés directement.")
            AppLanguagePicker()
        case 1:
            header("Votre Mac", "Tout fonctionne en natif sur ce Mac.")
            point("desktopcomputer", "macOS \(SystemInfo.osNumber)")
            point("cpu", "\(SystemInfo.architecture)")
            if Antivirus.isSupported { point("checkmark.shield", "Antivirus facultatif disponible") } else { point("checkmark.shield", "L'antivirus demande macOS 14.8 ou plus récent. Le reste fonctionne.") }
        case 2:
            header("Accès complet au disque", "macOS protège certains dossiers. Avec cet accès, MacTendly peut les analyser sans vous interrompre.")
            if access == .granted {
                point("checkmark.circle", "Accès accordé. Rien d'autre à faire.")
            } else {
                point("1.circle", "Ouvrez les Réglages Système avec le bouton ci-dessous.")
                Button("Ouvrir les Réglages") { DiskAccessGuide.shared.show() }.secondaryAction()
                DiskAccessDragCard()
                Text("Dans Réglages Système, activez ensuite l’interrupteur de MacTendly.")
                    .font(Theme.Typo.caption).foregroundStyle(.secondary)
                Text("Facultatif : sans lui, Safari, Mail, Téléchargements et quelques caches ne sont pas analysés.").font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
        default:
            header("À votre goût", "Deux options, modifiables à tout moment dans les Réglages.")
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                MenuToggle()
                Text("Garde MacTendly ouvert dans la barre des menus, même fenêtre fermée.").font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
            if protection.isInstalled { point("checkmark.shield", "Antivirus activé") } else { AntivirusSetup(model: protection) }
        }
    }

    private func header(_ title: LocalizedStringKey, _ subtitle: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(title).font(.system(size: 34, weight: .semibold))
            Text(subtitle).font(.system(size: 15)).foregroundStyle(.secondary)
        }
    }

    private func point(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label { Text(text).font(Theme.Typo.body.weight(.medium)) } icon: { Image(systemName: symbol).foregroundStyle(Theme.accent).frame(width: 22) }
    }
}
