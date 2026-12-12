import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable {
    case english = "en"
    case nepali = "ne"
    var id: String { rawValue }
}

/// App-wide choices. Only the language so far. Saved in UserDefaults under "language"
/// (a launch argument `-language en` overrides it, which the UI tests use).
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var language: AppLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "language") }
    }

    /// True until a language was chosen once (the welcome page). False whenever a language is stored
    /// or given as a launch argument, and always in the automated test.
    @Published private(set) var needsWelcome: Bool

    private init() {
        if let raw = UserDefaults.standard.string(forKey: "language"), let saved = AppLanguage(rawValue: raw) {
            language = saved
            needsWelcome = false
        } else {
            let preferred = Locale.preferredLanguages.first ?? "en"
            language = preferred.hasPrefix("ne") ? .nepali : .english
            let arguments = CommandLine.arguments
            needsWelcome = !arguments.contains("-uiTestSample") && !arguments.contains("-language")
        }
    }

    /// The answer on the welcome page. Stores the language, so the page never comes again.
    func choose(_ picked: AppLanguage) {
        // The page goes first: the language change then redraws the home page and not the welcome page.
        needsWelcome = false
        // `didSet` stores it even when it is the language the phone already showed.
        language = picked
    }
}

/// The text in the language the person chose. Every word on screen goes through this:
/// `Text(T("Save video", "सेभ गर्नुहोस्"))`.
func T(_ english: String, _ nepali: String) -> String {
    AppSettings.shared.language == .nepali ? nepali : english
}
