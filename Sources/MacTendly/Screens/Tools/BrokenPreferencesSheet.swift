import AppKit
import MacTendlyKit
import SwiftUI

struct BrokenPreferencesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var exclusions: ExclusionStore
    @State private var results: [Finding]?
    @State private var selection: Set<String> = []
    @State private var confirming = false
    @State private var moving = false
    @State private var report: OperationReport?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            ScreenHeader(title: "Réglages cassés", subtitle: "Chaque fichier signalé est relu avant d’être proposé à la Corbeille.")
            if let results {
                if results.isEmpty { Text("Aucun fichier de réglages cassé détecté.").foregroundStyle(.secondary) }
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        ForEach(results) { file in
                            HStack {
                                Toggle(file.url.lastPathComponent, isOn: Binding(get: { selection.contains(file.id) }, set: {
                                    if $0 { selection.insert(file.id) } else { selection.remove(file.id) }
                                })).toggleStyle(Checkbox())
                                Spacer()
                                Button("Afficher dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
                                    .buttonStyle(PillStyle())
                            }
                            .filePreview(file.url)
                        }
                    }
                }
                .disabled(moving)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let report {
                if !report.trashed.isEmpty { Text("\(report.trashed.count) à la Corbeille") }
                if !report.failures.isEmpty { Text("\(report.failures.count) non déplacés") }
            }
            HStack {
                Button("Fermer") { dismiss() }.secondaryAction().keyboardShortcut(.cancelAction).disabled(moving)
                Spacer()
                if moving { ProgressView().controlSize(.small) }
                Button("Mettre à la Corbeille") { confirming = true }
                    .primaryAction().disabled(selection.isEmpty || moving)
            }
        }
        .padding(Theme.Spacing.xl)
        .frame(width: 590, height: 360)
        .task {
            results = await Task.detached(priority: .userInitiated) { BrokenPreferences().scan() }.value
            CompletionSound.play(.scan, completed: !Task.isCancelled)
        }
        .confirmationDialog("Mettre les réglages sélectionnés à la Corbeille ?", isPresented: $confirming) {
            Button("Mettre à la Corbeille", role: .destructive) { Task { await trash() } }
        } message: {
            Text("Les apps concernées peuvent retrouver leurs réglages par défaut.")
        }
    }

    private func trash() async {
        guard !moving, let results else { return }
        moving = true
        defer { moving = false }
        let chosen = results.filter { selection.contains($0.id) }
        let paths = exclusions.paths
        let outcome = await Task.detached(priority: .userInitiated) {
            BrokenPreferences().trash(chosen, safety: FileSafety(exclusions: paths))
        }.value
        let gone = Set(outcome.trashed.map(\.path))
        self.results = results.filter { !gone.contains($0.id) }
        selection = []
        report = outcome
        if !gone.isEmpty { try? ActivityLog().append(ActivityEntry(module: AppSection.tools.rawValue, report: outcome)) }
        CompletionSound.play(.cleanup, completed: !gone.isEmpty)
    }
}
