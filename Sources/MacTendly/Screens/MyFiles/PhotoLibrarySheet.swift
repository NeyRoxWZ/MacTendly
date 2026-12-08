import MacTendlyKit
import SwiftUI

struct PhotoLibrarySheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var result: PhotoLibrarySimilarImages.Result?
    @State private var denied = false
    @State private var scanID: UUID?
    @State private var count = 0
    @State private var total = 0
    @State private var selected: PhotoLibrarySimilarImages.Photo?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            ScreenHeader(title: "Images similaires dans Photos",
                         subtitle: "MacTendly compare les photos disponibles sur ce Mac et laisse votre photothèque intacte.")
            if denied {
                Label("L’accès à Photos est indisponible. Vérifiez l’autorisation dans les Réglages Système.", systemImage: "lock")
            }
            if scanID != nil {
                ProgressView(value: Double(count), total: Double(max(1, total)))
                if total > 0 { Text("\(count) images sur \(total)").font(Theme.Typo.caption) }
            } else if let result {
                Text("\(result.scanned) photos comparées").font(Theme.Typo.caption).foregroundStyle(.secondary)
                if result.unavailable > 0 {
                    Text("\(result.unavailable) photos indisponibles sur ce Mac ou illisibles.").font(Theme.Typo.caption)
                }
                if result.total > PhotoLibrarySimilarImages.scanLimit {
                    Text("L’analyse porte sur les \(PhotoLibrarySimilarImages.scanLimit) photos les plus récentes.").font(Theme.Typo.caption)
                }
                if result.groups.isEmpty {
                    Text("Aucun groupe de photos similaires trouvé.").foregroundStyle(.secondary)
                } else {
                    HStack(alignment: .top, spacing: Theme.Spacing.m) {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: Theme.Spacing.m) {
                                ForEach(result.groups) { group in
                                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                                        Text("\(group.photos.count) photos similaires").font(Theme.Typo.body.weight(.semibold))
                                        ForEach(group.photos) { photo in
                                            SelectableRow(isSelected: selected?.id == photo.id) { selected = photo } label: {
                                                VStack(alignment: .leading) {
                                                    Text(photo.date?.formatted(date: .abbreviated, time: .shortened)
                                                         ?? String(localized: "Date inconnue"))
                                                    Text("\(photo.width) × \(photo.height)").font(Theme.Typo.caption)
                                                }
                                                Spacer()
                                                if photo.id == group.recommended {
                                                    Label("Conseillée", systemImage: "star").labelStyle(.iconOnly)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(Theme.Spacing.s)
                        }
                        .frame(width: 290)
                        if let selected { PhotoLibraryPreview(photo: selected) }
                    }
                }
            }
            Spacer(minLength: 0)
            HStack {
                Button("Fermer") { dismiss() }.secondaryAction().keyboardShortcut(.cancelAction)
                Spacer()
                if scanID != nil {
                    Button("Stop") { scanID = nil }.secondaryAction()
                } else {
                    Button("Analyser") { scanID = UUID() }.primaryAction()
                }
            }
        }
        .padding(Theme.Spacing.xl)
        .frame(width: 720, height: 460)
        .task(id: scanID) {
            guard let id = scanID else { return }
            denied = false
            result = nil
            selected = nil
            count = 0
            total = 0
            guard await PhotoLibrarySimilarImages.authorize() else {
                if scanID == id { denied = true; scanID = nil }
                return
            }
            guard scanID == id, !Task.isCancelled else { return }
            let work = Task.detached(priority: .userInitiated) {
                PhotoLibrarySimilarImages().scan { processed, limit in
                    Task { @MainActor in
                        guard scanID == id else { return }
                        count = processed
                        total = limit
                    }
                }
            }
            let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard scanID == id, !Task.isCancelled else { return }
            result = found
            selected = found?.groups.first?.photos.first
            if found == nil { denied = true }
            scanID = nil
            CompletionSound.play(.scan, completed: found != nil)
        }
    }
}

private struct PhotoLibraryPreview: View {
    let photo: PhotoLibrarySimilarImages.Photo
    @State private var image: CGImage?
    @State private var finished = false

    var body: some View {
        Group {
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
            else if finished { Text("Aperçu indisponible").foregroundStyle(.secondary) }
            else { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: photo.id) {
            finished = false
            image = nil
            let id = photo.id
            let preview = await Task.detached(priority: .userInitiated) { PhotoLibrarySimilarImages.thumbnail(id: id) }.value
            guard !Task.isCancelled else { return }
            image = preview
            finished = true
        }
    }
}
