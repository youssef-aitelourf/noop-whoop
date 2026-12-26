import Foundation

/// The four times of the day the card sums things up, on the iPhone's clock.
public enum DayMoment: String, Codable, CaseIterable, Sendable {
    case morning, midday, afternoon, evening

    /// Since midnight.
    public var minutes: Int {
        switch self {
        case .morning: 9 * 60 + 30
        case .midday: 12 * 60 + 30
        case .afternoon: 17 * 60
        case .evening: 22 * 60
        }
    }

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// The latest one reached today. Nil before the first.
    public static func current(at date: Date, timeZone: TimeZone = .current) -> DayMoment? {
        // The time on the clock, not the time since midnight: a day with a change of hour has its moments too.
        let parts = calendar(timeZone).dateComponents([.hour, .minute], from: date)
        let now = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return allCases.last { $0.minutes <= now }
    }

    public static func next(after date: Date, timeZone: TimeZone = .current) -> Date {
        let calendar = calendar(timeZone)
        let times = allCases.compactMap { moment in
            calendar.nextDate(
                after: date,
                matching: DateComponents(hour: moment.minutes / 60, minute: moment.minutes % 60, second: 0),
                matchingPolicy: .nextTime
            )
        }
        return times.min() ?? date.addingTimeInterval(3600)
    }

    /// This moment on a day keyed `yyyy-MM-dd`.
    public func date(on day: String, timeZone: TimeZone = .current) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Self.calendar(timeZone).date(from: DateComponents(
            year: parts[0], month: parts[1], day: parts[2], hour: minutes / 60, minute: minutes % 60
        ))
    }
}

/// What a moment looked like. Kept so that the card can show it again, and to learn the usual day later.
public struct DayPoint: Codable, Equatable, Sendable {
    /// A `DayMoment`, as text: a moment added later must not make the file unreadable.
    public var moment: String
    /// Nil: the app was not opened then, only the steps were read back.
    public var takenAt: Date?
    /// At the moment itself when the pedometer can tell.
    public var steps: Int?
    public var stepGoal: Int?
    /// 0: the meals were read and there were none.
    public var eatenKcal: Int?
    public var goalKcal: Int?
    public var protein: Int?
    public var proteinGoal: Int?
    public var burnedKcal: Int?
    public var asleepMinutes: Int?
    public var sleepPercent: Int?
    public var sessionMinutes: Int?
    /// Worded by the coach on the server.
    public var sentence: String?
    /// What the sentence was asked for. Set before asking, so that a moment never asks twice.
    public var sentenceBasis: String?

    public init(
        moment: DayMoment, takenAt: Date? = nil, steps: Int? = nil, stepGoal: Int? = nil,
        eatenKcal: Int? = nil, goalKcal: Int? = nil, protein: Int? = nil, proteinGoal: Int? = nil,
        burnedKcal: Int? = nil, asleepMinutes: Int? = nil, sleepPercent: Int? = nil,
        sessionMinutes: Int? = nil, sentence: String? = nil, sentenceBasis: String? = nil
    ) {
        self.moment = moment.rawValue
        self.takenAt = takenAt
        self.steps = steps
        self.stepGoal = stepGoal
        self.eatenKcal = eatenKcal
        self.goalKcal = goalKcal
        self.protein = protein
        self.proteinGoal = proteinGoal
        self.burnedKcal = burnedKcal
        self.asleepMinutes = asleepMinutes
        self.sleepPercent = sleepPercent
        self.sessionMinutes = sessionMinutes
        self.sentence = sentence
        self.sentenceBasis = sentenceBasis
    }
}
