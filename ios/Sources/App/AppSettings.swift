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

    private init() {
        if let raw = UserDefaults.standard.string(forKey: "language"), let saved = AppLanguage(rawValue: raw) {
            language = saved
        } else {
            let preferred = Locale.preferredLanguages.first ?? "en"
            language = preferred.hasPrefix("ne") ? .nepali : .english
        }
    }
}

/// The text in the language the person chose. Every word on screen goes through this:
/// `Text(T("Save video", "भिडियो सेभ गर्नुहोस्"))`.
func T(_ english: String, _ nepali: String) -> String {
    AppSettings.shared.language == .nepali ? nepali : english
}
