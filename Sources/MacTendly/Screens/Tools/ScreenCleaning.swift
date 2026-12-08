import AppKit
import SwiftUI

/// Écran noir et clavier neutralisé, le temps d'un coup de chiffon.
/// Les touches réservées à macOS (alimentation, forcer à quitter) restent actives : c'est voulu.
@MainActor
final class ScreenCleaning {
    static let shared = ScreenCleaning()
    static let duration = 60
    private var windows: [NSWindow] = []
    private var monitor: Any?
    private var timer: Task<Void, Never>?
    private var options: NSApplication.PresentationOptions = []

    func start() {
        guard windows.isEmpty else { return }
        let end = Date().addingTimeInterval(TimeInterval(Self.duration))
        windows = NSScreen.screens.map { screen in
            let w = CleaningWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .screenSaver
            w.backgroundColor = .black
            w.isReleasedWhenClosed = false
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            w.contentView = NSHostingView(rootView: CleaningNotice(end: end))
            w.setFrame(screen.frame, display: true)
            return w
        }
        options = NSApp.presentationOptions
        NSApp.activate()
        windows.forEach { $0.orderFrontRegardless() }
        windows.first?.makeKey()
        NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching, .disableHideApplication]
        NSCursor.hide()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged, .systemDefined, .leftMouseDown, .rightMouseDown, .scrollWheel]) { event in
            // ⌘ + Retour : deux touches éloignées, peu probables sous un chiffon.
            if event.type == .keyDown, event.keyCode == 36, event.modifierFlags.contains(.command) { MainActor.assumeIsolated { ScreenCleaning.shared.stop() } }
            return nil
        }
        timer = Task {
            try? await Task.sleep(for: .seconds(Self.duration))
            if !Task.isCancelled { stop() }
        }
    }

    func stop() {
        guard !windows.isEmpty else { return }
        timer?.cancel()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        NSCursor.unhide()
        NSApp.presentationOptions = options
        windows.forEach { $0.close() }
        windows = []
    }
}

private final class CleaningWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

private struct CleaningNotice: View {
    let end: Date

    var body: some View {
        VStack(spacing: Theme.Spacing.s) {
            Text("Écran et clavier en pause").font(Theme.Typo.section)
            Text("Fin dans \(Text(timerInterval: Date()...max(end, Date()), countsDown: true)), ou avec ⌘ + Retour").font(Theme.Typo.body)
        }
        .foregroundStyle(.white.opacity(0.45))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
    }
}
