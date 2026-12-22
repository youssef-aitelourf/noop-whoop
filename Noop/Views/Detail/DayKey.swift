import Foundation

/// Turns the `YYYY-MM-DD` key of a day into text in the app's language.
enum DayKey {
    static func format(_ key: String, _ style: Date.FormatStyle) -> String {
        var style = style
        style.timeZone = .gmt
        style.locale = AppLocale.current
        guard let date = try? Date(key, strategy: .iso8601.year().month().day()) else { return key }
        return date.formatted(style)
    }

    static func inSentence(_ key: String) -> String {
        format(key, .dateTime.weekday(.wide).day().month(.wide))
    }

    static func withYear(_ key: String) -> String {
        format(key, .dateTime.day().month(.wide).year())
    }

    static func long(_ key: String) -> String {
        let text = inSentence(key)
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
