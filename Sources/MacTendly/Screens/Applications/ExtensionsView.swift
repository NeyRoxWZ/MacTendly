import AppKit
import MacTendlyKit
import SwiftUI

struct ExtensionsView: View {
    @ObservedObject var model: ApplicationsModel
    @EnvironmentObject private var exclusions: ExclusionStore
    @State private var confirmTrash = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    Text("Les modules partagés et ceux intégrés à une application peuvent être affichés dans le Finder.")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                    if model.extensions.isEmpty {
                        Text("Aucun module tiers détecté.").foregroundStyle(.secondary)
                    }
                    ForEach(InstalledExtension.Location.allCases, id: \.self) { location in
                        let items = model.extensions.filter { $0.location == location }
                        if !items.isEmpty {
                            Text(title(location)).font(Theme.Typo.body.weight(.semibold))
                                .accessibilityAddTraits(.isHeader)
                            ForEach(items) { item in row(item) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Spacing.l)
            }
            Divider()
            HStack(spacing: Theme.Spacing.m) {
                if let report = model.extensionReport {
                    if !report.trashed.isEmpty {
                        Text("\(report.trashed.count) à la Corbeille").foregroundStyle(.secondary)
                    }
                    if !report.failures.isEmpty {
                        Label("\(report.failures.count) non déplacés", systemImage: "exclamationmark.triangle")
                            .help("Le module a changé, est exclu ou est protégé. Relancez une analyse pour actualiser la liste.")
                    }
                }
                Spacer()
                if model.movingExtensions { ProgressView().controlSize(.small) }
                Button("Mettre à la Corbeille") { confirmTrash = true }
                    .primaryAction()
                    .disabled(model.selectedExtensions.isEmpty || model.movingExtensions)
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.s)
        }
        .confirmationDialog("Mettre les modules sélectionnés à la Corbeille ?", isPresented: $confirmTrash,
                            titleVisibility: .visible) {
            Button("Mettre à la Corbeille", role: .destructive) {
                Task { await model.trashExtensions(exclusions: exclusions.paths) }
            }
        } message: {
            Text("Les applications qui utilisent ces modules peuvent perdre certaines fonctions. Vous pourrez restaurer les modules depuis la Corbeille.")
        }
    }

    private func row(_ item: InstalledExtension) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            if item.canTrash {
                Toggle(isOn: Binding(get: { model.selectedExtensions.contains(item.id) }, set: { selected in
                    if selected { model.selectedExtensions.insert(item.id) }
                    else { model.selectedExtensions.remove(item.id) }
                })) {
                    Text(item.name)
                }
                .toggleStyle(Checkbox(showsLabel: false))
                .disabled(model.movingExtensions)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(Theme.Typo.body)
                Text(title(item.kind)).font(Theme.Typo.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Afficher dans le Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }
            .buttonStyle(PillStyle())
        }
        .filePreview(item.url)
    }

    private func title(_ location: InstalledExtension.Location) -> LocalizedStringKey {
        switch location {
        case .user: "Bibliothèque personnelle"
        case .shared: "Bibliothèque partagée"
        case .application: "Intégrés aux applications"
        }
    }

    private func title(_ kind: InstalledExtension.Kind) -> LocalizedStringKey {
        switch kind {
        case .preferencePane: "Panneau de préférences"
        case .audio: "Module audio"
        case .quickLook: "Coup d’œil"
        case .spotlight: "Module Spotlight"
        case .screenSaver: "Économiseur d’écran"
        case .service: "Service macOS"
        }
    }
}
