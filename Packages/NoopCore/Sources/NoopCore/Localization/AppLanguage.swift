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

    /// The compiled `.lproj` bundle of NoopCore for this language, when Xcode or SwiftPM built it.
    var compiledBundle: Bundle? {
        Bundle.module.path(forResource: rawValue, ofType: "lproj").flatMap(Bundle.init(path:))
    }

    /// The texts of NoopCore in this language.
    var bundle: Bundle {
        compiledBundle ?? .module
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

/// A localized string inside NoopCore. Carries both `String.LocalizationValue` (for compiled `.lproj`
/// tables) and the raw catalog key + arguments (fallback when SwiftPM copies `.xcstrings` uncompiled).
struct CoreLocalizedString: ExpressibleByStringInterpolation {
    let localizationValue: String.LocalizationValue
    let catalogKey: String
    let arguments: [CVarArg]
    let hasInterpolation: Bool

    init(stringLiteral value: String) {
        self.localizationValue = String.LocalizationValue(stringLiteral: value)
        self.catalogKey = value
        self.arguments = []
        self.hasInterpolation = false
    }

    init(stringInterpolation: StringInterpolation) {
        self.localizationValue = String.LocalizationValue(stringInterpolation: stringInterpolation.localizationValue)
        self.catalogKey = stringInterpolation.catalogKey
        self.arguments = stringInterpolation.arguments
        self.hasInterpolation = true
    }

    struct StringInterpolation: StringInterpolationProtocol {
        var localizationValue: String.LocalizationValue.StringInterpolation
        var catalogKey = ""
        var arguments: [CVarArg] = []

        init(literalCapacity: Int, interpolationCount: Int) {
            self.localizationValue = String.LocalizationValue.StringInterpolation(
                literalCapacity: literalCapacity,
                interpolationCount: interpolationCount
            )
            self.catalogKey.reserveCapacity(literalCapacity + interpolationCount * 4)
            self.arguments.reserveCapacity(interpolationCount)
        }

        mutating func appendLiteral(_ literal: String) {
            localizationValue.appendLiteral(literal)
            catalogKey += literal.replacingOccurrences(of: "%", with: "%%")
        }

        mutating func appendInterpolation(_ value: String) {
            localizationValue.appendInterpolation(value)
            catalogKey += "%@"
            arguments.append(value)
        }

        mutating func appendInterpolation<S: StringProtocol>(_ value: S) {
            let text = String(value)
            localizationValue.appendInterpolation(text)
            catalogKey += "%@"
            arguments.append(text)
        }

        mutating func appendInterpolation(_ value: Int) {
            localizationValue.appendInterpolation(value)
            catalogKey += "%lld"
            arguments.append(Int64(value))
        }

        mutating func appendInterpolation(_ value: Int32) {
            localizationValue.appendInterpolation(value)
            catalogKey += "%d"
            arguments.append(value)
        }

        mutating func appendInterpolation(_ value: Double) {
            localizationValue.appendInterpolation(value)
            catalogKey += "%lf"
            arguments.append(value)
        }
    }
}

/// Fallback reader for an uncompiled `Localizable.xcstrings` bundled by SwiftPM (e.g. Xcode 26.x).
struct CoreStringCatalog: Sendable {
    let tables: [String: [String: String]]

    static let bundled: CoreStringCatalog? = {
        guard let url = Bundle.module.url(forResource: "Localizable", withExtension: "xcstrings"),
              let data = try? Data(contentsOf: url) else { return nil }
        return CoreStringCatalog(data: data)
    }()

    init?(data: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let strings = root["strings"] as? [String: [String: Any]] else { return nil }
        var parsed: [String: [String: String]] = [:]
        for (key, entry) in strings {
            guard let localizations = entry["localizations"] as? [String: [String: Any]] else { continue }
            for (lang, loc) in localizations {
                if let unit = loc["stringUnit"] as? [String: Any], let value = unit["value"] as? String {
                    parsed[lang, default: [:]][key] = value
                }
            }
        }
        self.tables = parsed
    }

    func translate(_ value: CoreLocalizedString, language: AppLanguage) -> String {
        let template = tables[language.rawValue]?[value.catalogKey] ?? value.catalogKey
        guard value.hasInterpolation else { return template }
        return String(format: template, locale: language.locale, arguments: value.arguments)
    }
}

/// A text of NoopCore in the app's language.
func coreText(_ value: CoreLocalizedString) -> String {
    let language = AppLanguage.current
    if let lproj = language.compiledBundle {
        return String(localized: value.localizationValue, bundle: lproj, locale: language.locale)
    }
    if language != .french, let catalog = CoreStringCatalog.bundled {
        return catalog.translate(value, language: language)
    }
    return String(localized: value.localizationValue, bundle: .module, locale: language.locale)
}
