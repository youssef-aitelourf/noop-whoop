import Foundation

/// The part of the day a live card speaks of (limits chosen with Youssef on 31/12/2026).
public enum DayPeriod: String, Sendable, Equatable {
    case morning, day, evening

    /// `minutes` since local midnight: before 11:00 morning, before 18:00 day, then evening.
    public init(minutes: Int) {
        self = minutes < 11 * 60 ? .morning : minutes < 18 * 60 ? .day : .evening
    }

    /// The moment whose figures the live card shows: the night and what is left in the morning, what is left
    /// during the day, the totals in the evening.
    public var factsMoment: DayMoment {
        switch self {
        case .morning: .morning
        case .day: .afternoon
        case .evening: .evening
        }
    }
}

/// What the card of the home page shows: a moment of the day, or where the day stands now.
public enum InsightChoice: Equatable, Sendable {
    case moment(DayMoment)
    case live(DayPeriod)
}

public enum InsightTiming {
    /// A moment older than this gives way to a live card.
    public static let staleAfter: TimeInterval = 3 * 3_600

    /// Today, the last moment while it is recent, else the period of `now`. Another day keeps its last moment.
    /// Times are real elapsed time, so the hour the clocks change counts once. Nil without any moment.
    /// `hasFigures` says if the moment a period shows has anything to show: a blank live card never replaces one.
    public static func choose(
        lastMoment: DayMoment?, happenedAt: Date?, now: Date, isToday: Bool, timeZone: TimeZone,
        hasFigures: (DayMoment) -> Bool = { _ in true }
    ) -> InsightChoice? {
        guard let lastMoment else { return nil }
        guard isToday, let happenedAt, now.timeIntervalSince(happenedAt) >= staleAfter else {
            return .moment(lastMoment)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        let period = DayPeriod(minutes: (parts.hour ?? 0) * 60 + (parts.minute ?? 0))
        return hasFigures(period.factsMoment) ? .live(period) : .moment(lastMoment)
    }
}
