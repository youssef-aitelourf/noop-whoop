import NoopCore
import SwiftUI

extension LanguagePreference {
    private static var domain: String { Bundle.main.bundleIdentifier ?? "" }

    static var stored: LanguagePreference { stored(in: .standard, domain: domain) }

    /// The choice the running app was started with.
    static let atLaunch = stored

    static func rememberLaunch() { _ = atLaunch }

    /// Each language is named in itself, so it can be found from the other one.
    var title: String {
        switch self {
        case .system: String(localized: "Système")
        case .french: "Français"
        case .english: "English"
        }
    }

    var detail: String {
        switch self {
        case .system: String(localized: "Suit la langue de ton iPhone.")
        case .french: String(localized: "L'app en français.")
        case .english: String(localized: "L'app en anglais.")
        }
    }
}

struct LanguageSettingsView: View {
    @State private var selection = LanguagePreference.stored

    var body: some View {
        SettingsPage("Langue") {
            ForEach(LanguagePreference.allCases) { preference in
                SettingsChoiceCard(
                    title: preference.title,
                    detail: preference.detail,
                    isSelected: selection == preference
                ) {
                    preference.store(in: .standard)
                    selection = preference
                }
            }
            SettingsNote("Le coach répond dans la langue de ton message.")
            if selection != LanguagePreference.atLaunch {
                SettingsNote("Ferme puis rouvre Vigie pour changer de langue.")
            }
        }
    }
}
