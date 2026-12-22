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
}

public enum DaySelection {
    /// Days the user can open: those with data, then today, which may only have a weight or steps.
    public static func available(dataDays: [String], today: String) -> [String] {
        guard let latest = dataDays.last else { return [today] }
        return today > latest ? dataDays + [today] : dataDays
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
