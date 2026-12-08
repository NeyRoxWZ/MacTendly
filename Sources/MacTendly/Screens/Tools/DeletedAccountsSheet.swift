import AppKit
import MacTendlyKit
import SwiftUI

struct DeletedAccountsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var archives: [DeletedUserArchives.Archive]?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            ScreenHeader(title: "Comptes supprimés", subtitle: "Archives des dossiers personnels conservées par macOS.")
            if failed {
                Label("Le dossier des archives est inaccessible.", systemImage: "exclamationmark.triangle")
            } else if let archives {
                if archives.isEmpty { Text("Aucune archive de compte supprimé trouvée.").foregroundStyle(.secondary) }
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        ForEach(archives) { archive in
                            HStack {
                                Text(archive.url.lastPathComponent).lineLimit(1)
                                Spacer()
                                Text(Bytes.string(archive.allocatedBytes)).font(Theme.Typo.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Button("Afficher dans le Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([archive.url])
                                }.buttonStyle(PillStyle())
                            }
                            .filePreview(archive.url)
                        }
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Spacer(minLength: 0)
            HStack { Spacer(); Button("Fermer") { dismiss() }.secondaryAction().keyboardShortcut(.cancelAction) }
        }
        .padding(Theme.Spacing.xl)
        .frame(width: 540, height: 310)
        .task {
            do { archives = try await Task.detached(priority: .utility) { try DeletedUserArchives().scan() }.value }
            catch { failed = true }
        }
    }
}
