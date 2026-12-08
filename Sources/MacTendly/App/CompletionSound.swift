import AppKit
import MacTendlyKit

@MainActor
enum CompletionSound {
    private static var sound: NSSound?

    static func play(_ cue: CompletionCue, completed: Bool = true, requested: Bool = true) {
        guard requested, let source = cue.soundURL(enabled: UserDefaults.standard.bool(forKey: Pref.completionSounds),
                                                  completed: completed),
              let next = NSSound(contentsOf: source, byReference: true) else { return }
        next.volume = 0.25
        sound?.stop()
        sound = next
        next.play()
    }
}
