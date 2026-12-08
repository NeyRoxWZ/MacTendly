import AppKit
import SwiftUI

/// La préférence est propre à MacTendly. Les bundles la lisent dès le lancement.
struct AppLanguagePicker: View {
    private static let preferenceKey = "language.override"
    private static let appleLanguagesKey = "AppleLanguages"
    private static let available = Bundle.main.localizations.filter { $0 != "Base" }.sorted()

    @AppStorage(Self.preferenceKey) private var override = ""
    @State private var restart: RestartPrompt?
    @State private var showingRestart = false

    var body: some View {
        Picker("Langue", selection: selection) {
            Text("Langue du Mac").tag("")
            ForEach(Self.available, id: \.self) { code in
                let name = Locale(identifier: code).localizedString(forIdentifier: code) ?? code
                Text(verbatim: name).tag(code)
            }
        }
        .pickerStyle(.menu)
        .alert(Text(verbatim: restart?.title ?? ""), isPresented: $showingRestart, presenting: restart) { prompt in
            if !prompt.failed {
                Button(prompt.text("Relancer maintenant")) { relaunch(prompt) }
                    .keyboardShortcut(.defaultAction)
                Button(prompt.text("Plus tard"), role: .cancel) {}
            } else {
                Button(prompt.text("OK"), role: .cancel) {}
            }
        } message: { prompt in
            Text(verbatim: prompt.message)
        }
    }

    private var selection: Binding<String> {
        Binding {
            Self.available.contains(override) ? override : ""
        } set: { language in
            let previous = Bundle.main.preferredLocalizations.first
            if language.isEmpty {
                UserDefaults.standard.removeObject(forKey: Self.appleLanguagesKey)
            } else {
                UserDefaults.standard.set([language], forKey: Self.appleLanguagesKey)
            }
            override = language

            let target = language.isEmpty ? Self.systemLanguage : language
            if target != previous {
                restart = RestartPrompt(language: target)
                showingRestart = true
            }
        }
    }

    private static var systemLanguage: String {
        let preferences = CFPreferencesCopyValue(appleLanguagesKey as CFString, kCFPreferencesAnyApplication,
                                                 kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
        return Bundle.preferredLocalizations(from: available, forPreferences: preferences).first ?? "en"
    }

    private func relaunch(_ prompt: RestartPrompt) {
        // La nouvelle instance peut démarrer avant la fin de l'écriture asynchrone.
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { application, error in
            let launched = application != nil && error == nil
            Task { @MainActor in
                if launched {
                    NSApp.terminate(nil)
                } else {
                    restart = RestartPrompt(language: prompt.language, failed: true)
                    showingRestart = true
                }
            }
        }
    }

    private struct RestartPrompt {
        let language: String
        var failed = false

        var title: String {
            text(failed ? "Relance indisponible" : "Relancer MacTendly pour changer de langue ?")
        }

        var message: String {
            text(failed ? "Si vous changez la langue, fermez puis rouvrez MacTendly."
                 : "La nouvelle langue sera utilisée à la prochaine ouverture.")
        }

        func text(_ key: String) -> String {
            if language == "fr" { return key }
            for code in [language, "en"] {
                if let path = Bundle.main.path(forResource: code, ofType: "lproj"), let bundle = Bundle(path: path) {
                    let result = bundle.localizedString(forKey: key, value: nil, table: nil)
                    if result != key { return result }
                }
            }
            return key
        }
    }
}

extension LayoutDirection {
    static var appLanguage: Self {
        guard let language = Bundle.main.preferredLocalizations.first else { return .leftToRight }
        return Locale.Language(identifier: language).characterDirection == .rightToLeft
            ? .rightToLeft : .leftToRight
    }
}
