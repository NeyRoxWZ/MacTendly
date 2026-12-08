import AppKit
import SwiftUI

/// La carte transporte le paquet .app. Seul l'utilisateur peut accorder l'accès dans macOS.
struct DiskAccessDragCard: View {
    private let appURL = Bundle.main.bundleURL

    private var icon: NSImage {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return NSWorkspace.shared.icon(forFile: appURL.path)
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            Image(nsImage: icon)
                .resizable().scaledToFit().frame(width: 42, height: 42)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(verbatim: "MacTendly").font(Theme.Typo.section)
                Text("Glissez MacTendly dans la liste des apps.")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "hand.point.up")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding(Theme.Spacing.m)
        .background(.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        .onDrag { NSItemProvider(object: appURL as NSURL) }
    }
}

@MainActor
final class DiskAccessGuide {
    static let shared = DiskAccessGuide()
    private var panel: NSPanel?

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 315, height: 132),
                            styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = String(localized: "Accès complet au disque")
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView:
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                DiskAccessDragCard()
                Text("Dans Réglages Système, activez ensuite l’interrupteur de MacTendly.")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(Theme.Spacing.m)
            .environment(\.layoutDirection, .appLanguage)
        )
        return panel
    }

    func show() {
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main
        let panel = panel ?? makePanel()
        self.panel = panel
        ProtectionModel.openPane("com.apple.preference.security?Privacy_AllFiles")
        if let frame = screen?.visibleFrame, !panel.isVisible {
            panel.setFrameOrigin(NSPoint(x: frame.maxX - panel.frame.width - Theme.Spacing.l,
                                         y: frame.midY - panel.frame.height / 2))
        }
        panel.orderFrontRegardless()
    }

    func close() { panel?.orderOut(nil) }
}
