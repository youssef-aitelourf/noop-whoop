import Foundation

/// `YYYY-MM-DD` keys of the user's local calendar days.
public enum LocalDay {
    public static func key(for date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public static var today: String { key(for: Date()) }

    /// The wall-clock time `minutes` after midnight on the day `key` (`yyyy-MM-dd`), 8:00 being 8:00 on the
    /// days the clocks change too; past 24 h, the next days. Nil if the key is not a day.
    public static func date(_ key: String, minutes: Int, timeZone: TimeZone = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let days = minutes >= 0 ? minutes / 1_440 : (minutes - 1_439) / 1_440
        let rest = minutes - days * 1_440
        return calendar.date(from: DateComponents(
            year: parts[0], month: parts[1], day: parts[2] + days, hour: rest / 60, minute: rest % 60
        ))
    }
}

public enum DaySelection {
    /// Days the user can open: those with data, then today, which may only have a weight or steps.
    public static func available(dataDays: [String], today: String) -> [String] {
        guard let latest = dataDays.last else { return [today] }
        return today > latest ? dataDays + [today] : dataDays
    }

    /// The last `count` days, with or without data, and the older days that have some.
    public static func lastDays(_ count: Int, today: String, adding dataDays: [String]) -> [String] {
        let recent = TrendSeries.points(ending: today, count: count) { _ in nil }.map(\.date)
        return Set(recent).union(dataDays).sorted()
    }

    /// Selection after new data arrives. Someone on the latest day follows it; a past day stays open.
    public static func afterRefresh(
        selected: String, previousLatest: String, dataDays: [String], today: String
    ) -> String {
        let latest = dataDays.last ?? today
        if selected == previousLatest { return latest }
        return available(dataDays: dataDays, today: today).contains(selected) ? selected : latest
    }
}
