import AppKit
import MacTendlyKit
import QuickLook
import SwiftUI

extension View {
    func filePreview(_ url: URL) -> some View {
        filePreview(url) { EmptyView() }
    }

    func filePreview<Menu: View>(_ url: URL, @ViewBuilder menu: () -> Menu) -> some View {
        modifier(FilePreviewRow(urls: [url], menu: menu()))
    }

    func filePreviews(_ urls: [URL]) -> some View { modifier(FilePreviewRow(urls: urls, menu: EmptyView())) }
}

private struct FilePreviewRow<Menu: View>: ViewModifier {
    let urls: [URL]
    let menu: Menu
    @State private var preview: URL?
    @State private var available: [URL] = []
    @State private var unavailable = false
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .focusable()
            .focused($focused)
            .simultaneousGesture(TapGesture().onEnded { focused = true })
            .onKeyPress(.space) {
                if preview != nil { preview = nil } else { showPreview() }
                return .handled
            }
            .contextMenu {
                Button("Coup d’œil", systemImage: "eye") { showPreview() }
                Button("Afficher dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting(urls) }
                menu
            }
            .quickLookPreview($preview, in: available)
            .alert("Aperçu indisponible", isPresented: $unavailable) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Le fichier a changé ou son contenu n’est pas disponible sur ce Mac.")
            }
    }

    private func showPreview() {
        available = urls.compactMap(FilePreview.localURL)
        if let first = available.first { preview = first } else { unavailable = true }
    }
}
