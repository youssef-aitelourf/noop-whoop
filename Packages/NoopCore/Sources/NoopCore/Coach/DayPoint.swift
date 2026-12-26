import Foundation

/// Something that happened in the day and is worth a word. Raw values are saved: do not rename them.
public enum DayMoment: String, Codable, CaseIterable, Sendable {
    case wake, breakfast, lunch, snack, dinner, session, steps, end
    // The fixed hours of the first version. No longer taken, still shown on the days that have them.
    case morning, midday, afternoon, evening

    public init(_ meal: Meal) {
        self = switch meal {
        case .breakfast: .breakfast
        case .lunch: .lunch
        case .dinner: .dinner
        case .snack: .snack
        }
    }

    public var meal: Meal? {
        switch self {
        case .breakfast: .breakfast
        case .lunch: .lunch
        case .dinner: .dinner
        case .snack: .snack
        default: nil
        }
    }

    /// Minutes since midnight of the moments that had a fixed hour.
    public var fixedMinutes: Int? {
        switch self {
        case .morning: 9 * 60 + 30
        case .midday: 12 * 60 + 30
        case .afternoon: 17 * 60
        case .evening: 22 * 60
        default: nil
        }
    }

    /// The day is ahead.
    var isMorning: Bool { self == .wake || self == .morning }
    /// The day is done: nothing is left to do.
    var isEnd: Bool { self == .end || self == .evening }
}

/// What a moment looked like. Kept so that the card can show it again, and to learn the usual day later.
public struct DayPoint: Codable, Equatable, Sendable {
    /// A `DayMoment`, as text: a moment added later must not make the file unreadable.
    public var moment: String
    /// When it happened. Nil for a fixed hour.
    public var happenedAt: Date?
    /// Nil: a fixed hour the app was not opened for, only its steps were read back.
    public var takenAt: Date?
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
        moment: DayMoment, happenedAt: Date? = nil, takenAt: Date? = nil, steps: Int? = nil, stepGoal: Int? = nil,
        eatenKcal: Int? = nil, goalKcal: Int? = nil, protein: Int? = nil, proteinGoal: Int? = nil,
        burnedKcal: Int? = nil, asleepMinutes: Int? = nil, sleepPercent: Int? = nil,
        sessionMinutes: Int? = nil, sentence: String? = nil, sentenceBasis: String? = nil
    ) {
        self.moment = moment.rawValue
        self.happenedAt = happenedAt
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
