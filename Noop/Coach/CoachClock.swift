import Foundation
import NoopCore

/// Day keys and "HH:mm" times of the coach, in the iPhone's time zone.
enum CoachClock {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    /// Nil when the day or the time cannot be read.
    static func date(_ day: String, _ time: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        let clock = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 3, clock.count == 2 else { return nil }
        return calendar.date(from: DateComponents(
            year: parts[0], month: parts[1], day: parts[2], hour: clock[0], minute: clock[1]
        ))
    }

    static func time(_ date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// The same clock time on another day.
    static func moving(_ date: Date, to day: String) -> Date {
        self.date(day, time(date)) ?? date
    }

    /// Days the coach and its editors may reach: a year back, today at the latest.
    static var editableDays: ClosedRange<Date> {
        let now = Date()
        return (calendar.date(byAdding: .day, value: -366, to: now) ?? now)...now
    }
}
