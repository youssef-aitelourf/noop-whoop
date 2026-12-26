import Foundation

/// A moment and when it happened.
public struct DayEvent: Equatable, Hashable, Sendable {
    public let moment: DayMoment
    public let at: Date

    public init(_ moment: DayMoment, at: Date) {
        self.moment = moment
        self.at = at
    }
}

/// What is known of a day, from which its moments follow. Nothing here is a schedule: a moment exists because
/// something happened.
public struct DayTraces: Sendable {
    public var day: String
    public var now: Date
    public var timeZone: TimeZone = .current
    /// The first time the app was opened that morning.
    public var firstOpening: Date?
    /// The end of the night, when Apple Health or the strap knows it.
    public var wokeAt: Date?
    /// Each food and when it was logged.
    public var foods: [(meal: Meal, at: Date)] = []
    public var sessionEnds: [Date] = []
    public var stepGoalReachedAt: Date?
    /// Minutes after noon, see `usualBedtime`.
    public var bedtime: Int?
    /// The end of the day once seen: it does not move any more.
    public var endedAt: Date?

    public init(day: String, now: Date) {
        self.day = day
        self.now = now
    }

    /// Foods logged this close together are one meal being added.
    static let mealGap: TimeInterval = 45 * 60

    /// In the order they happened. The last one is the moment of now.
    public var events: [DayEvent] {
        var events: [DayEvent] = []
        if let at = wake { events.append(DayEvent(.wake, at: at)) }
        for meal in Meal.allCases {
            if let at = time(of: meal) { events.append(DayEvent(DayMoment(meal), at: at)) }
        }
        if let at = sessionEnds.filter({ $0 <= now && isToday($0) }).max() { events.append(DayEvent(.session, at: at)) }
        if let stepGoalReachedAt { events.append(DayEvent(.steps, at: stepGoalReachedAt)) }
        if let at = end, at <= now { events.append(DayEvent(.end, at: at)) }
        // The night comes first even for someone who woke up after midnight and ate.
        return events.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element)
    }

    /// When the end of the day comes, if nothing else happens before.
    public var nextChange: Date? { end.flatMap { $0 > now ? $0 : nil } }

    /// An opening counts as waking up from 4 in the morning until noon.
    public static func isMorning(_ date: Date, timeZone: TimeZone = .current) -> Bool {
        (4..<12).contains(calendar(timeZone).component(.hour, from: date))
    }

    private var wake: Date? {
        if let wokeAt, wokeAt <= now, isToday(wokeAt) { return wokeAt }
        return firstOpening
    }

    /// The end of the first round of adding: a food added to the breakfast hours later is no new breakfast.
    /// Snacks come back during the day, so the last round counts.
    private func time(of meal: Meal) -> Date? {
        let times = foods.filter { $0.meal == meal && isToday($0.at) }.map(\.at).sorted()
        guard var last = times.first else { return nil }
        for time in times.dropFirst() {
            if time.timeIntervalSince(last) > Self.mealGap, meal != .snack { break }
            last = time
        }
        return last
    }

    /// An hour before the usual bedtime, or after the dinner when no night says when that is.
    private var end: Date? {
        if let endedAt { return endedAt }
        guard let earliest = clock(20), let latest = clock(23) else { return nil }
        if let bedtime, let noon = clock(12) {
            return min(latest, max(earliest, noon.addingTimeInterval(Double(bedtime - 60) * 60)))
        }
        return time(of: .dinner).map { max(earliest, $0.addingTimeInterval(3600)) }
    }

    private func isToday(_ date: Date) -> Bool { LocalDay.key(for: date, timeZone: timeZone) == day }

    private func clock(_ hour: Int) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Self.calendar(timeZone).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour))
    }

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// The median time of falling asleep, in minutes after noon so that midnight changes nothing. Nil under 3 nights.
    public static func usualBedtime(_ asleepAt: [Date], timeZone: TimeZone = .current) -> Int? {
        guard asleepAt.count >= 3 else { return nil }
        let minutes = asleepAt.map { date in
            let parts = calendar(timeZone).dateComponents([.hour, .minute], from: date)
            return ((parts.hour ?? 0) * 60 + (parts.minute ?? 0) + 720) % 1440
        }.sorted()
        return minutes[minutes.count / 2]
    }
}
