import Foundation

/// Times of a session, as text and as dates of its start day.
enum SessionTime {
    static func text(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute().locale(AppLocale.current))
    }

    static func duration(_ minutes: Int) -> String {
        NoopTheme.formatDuration(milli: minutes * 60_000)
    }

    /// Midnight to midnight, local time, of a `yyyy-MM-dd` key.
    static func day(_ key: String) -> DateInterval {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let noon = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)),
              let day = calendar.dateInterval(of: .day, for: noon)
        else { return DateInterval(start: calendar.startOfDay(for: Date()), duration: 86_400) }
        return day
    }
}
