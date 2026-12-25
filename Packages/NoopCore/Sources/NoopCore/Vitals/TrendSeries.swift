import Foundation

public struct TrendPoint: Codable, Equatable, Sendable, Identifiable {
    public var id: String { date }
    public let date: String // YYYY-MM-DD
    public let value: Double?

    public init(date: String, value: Double?) {
        self.date = date
        self.value = value
    }
}

public enum TrendSeries {
    /// `count` consecutive calendar days ending at `ending`. A day without data keeps its place with a `nil` value.
    public static func points(ending: String, count: Int, value: (String) -> Double?) -> [TrendPoint] {
        guard count > 0, let end = date(from: ending) else { return [] }
        return (0..<count).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: end) else { return nil }
            let key = string(from: day)
            return TrendPoint(date: key, value: value(key))
        }
    }

    /// The selected day, or the last one when the period no longer holds it.
    public static func selection(_ day: String, in points: [TrendPoint]) -> String {
        points.contains { $0.date == day } ? day : points.last?.date ?? day
    }

    /// The day `days` after `key`, before it when negative. `key` itself when it is not a date.
    public static func day(_ key: String, adding days: Int) -> String {
        guard let from = date(from: key), let moved = calendar.date(byAdding: .day, value: days, to: from) else { return key }
        return string(from: moved)
    }

    /// The first day of the month `months` after the month of `key`.
    static func firstOfMonth(_ key: String, adding months: Int = 0) -> String {
        guard let from = date(from: key) else { return key }
        let parts = calendar.dateComponents([.year, .month], from: from)
        let first = DateComponents(year: parts.year, month: (parts.month ?? 1) + months, day: 1)
        return calendar.date(from: first).map(string(from:)) ?? key
    }

    static func lastOfMonth(_ key: String) -> String {
        day(firstOfMonth(key, adding: 1), adding: -1)
    }

    /// A real day written `yyyy-MM-dd`.
    static func isDayKey(_ key: String) -> Bool {
        date(from: key).map(string(from:)) == key
    }

    /// Calendar days between two keys, 0 when one is not a date.
    static func days(from start: String, to end: String) -> Int {
        guard let start = date(from: start), let end = date(from: end) else { return 0 }
        return calendar.dateComponents([.day], from: start, to: end).day ?? 0
    }

    // Day keys are plain calendar dates, so UTC arithmetic avoids daylight-saving shifts.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func date(from key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard key.count == 10, parts.count == 3 else { return nil }
        let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard components.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: components)
    }

    private static func string(from date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
