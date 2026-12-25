import Foundation
import NoopCore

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

    /// "14 – 20 déc.", with the year outside the current one.
    static func range(_ span: DaySpan) -> String {
        let keyStyle = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
        guard let start = try? Date(span.start, strategy: keyStyle), let end = try? Date(span.end, strategy: keyStyle),
              start <= end
        else { return span.end }
        var style = Date.IntervalFormatStyle(locale: AppLocale.current, timeZone: .gmt).day().month(.abbreviated)
        if span.start.prefix(4) != LocalDay.today.prefix(4) || span.end.prefix(4) != LocalDay.today.prefix(4) {
            style = style.year()
        }
        // Noon, so that both days are inside whatever the rounding.
        return (start.addingTimeInterval(43_200)..<end.addingTimeInterval(43_200)).formatted(style)
    }

    static func long(_ key: String) -> String {
        let text = inSentence(key)
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
