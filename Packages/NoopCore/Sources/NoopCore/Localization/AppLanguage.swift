import Foundation

/// The language the app is shown in. French is the source language.
public enum AppLanguage: String, Sendable, CaseIterable {
    case french = "fr"
    case english = "en"

    /// Lets a test read the texts of one language whatever the machine is set to.
    @TaskLocal public static var override: AppLanguage?

    public static var current: AppLanguage { override ?? launched }

    /// iOS picks the localization once, at launch. A host without the app's catalogs, such as a test
    /// runner, stays on the source language.
    private static let launched: AppLanguage = Bundle.main.localizations.contains("fr")
        && Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true ? .english : .french

    public var locale: Locale { Locale(identifier: rawValue) }

    /// The texts of NoopCore in this language.
    var bundle: Bundle {
        Bundle.module.path(forResource: rawValue, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .module
    }
}

/// The language chosen in the settings. It is kept where iOS reads it, so that it also applies to the
/// system dialogs and agrees with the language set for Noop in the iPhone's settings.
public enum LanguagePreference: String, Sendable, CaseIterable, Identifiable {
    case system, french = "fr", english = "en"

    private static let key = "AppleLanguages"

    public var id: String { rawValue }

    /// `domain` is the app's own defaults: without a choice, the iPhone's list is not in it.
    public static func stored(in defaults: UserDefaults, domain: String) -> LanguagePreference {
        guard let first = (defaults.persistentDomain(forName: domain)?[key] as? [String])?.first else { return .system }
        if first.hasPrefix("en") { return .english }
        if first.hasPrefix("fr") { return .french }
        return .system
    }

    /// Takes effect the next time the app is launched.
    public func store(in defaults: UserDefaults) {
        if self == .system {
            defaults.removeObject(forKey: Self.key)
        } else {
            defaults.set([rawValue], forKey: Self.key)
        }
    }
}

/// A text of NoopCore in the app's language.
func coreText(_ value: String.LocalizationValue) -> String {
    let language = AppLanguage.current
    return String(localized: value, bundle: language.bundle, locale: language.locale)
}
