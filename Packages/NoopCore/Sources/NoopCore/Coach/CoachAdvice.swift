import Foundation

/// The short advice at the top of the Coach page, worked out on the iPhone from what is measured. Only the kind
/// and what to show: the app words it.
public struct CoachAdvice: Equatable, Sendable {
    /// What is known about one day. Nil is unknown, never zero.
    public struct Input: Equatable, Sendable {
        public var isPast = false
        /// Hour of the day, to word a day that is not over.
        public var hour = 12
        public var recovery: Double?
        public var strain: Double?
        /// Only meaningful with a recovery score.
        public var target: StrainTarget?
        public var asleepMinutes: Double?
        /// Share of the sleep need, only when the strap or the account gives one.
        public var sleepPercent: Double?
        public var steps: Int?
        public var usualSteps: ClosedRange<Double>?
        public var burnedKcal: Double?
        public var eatenKcal: Double?
        public var goalKcal: Double?
        public var journalEnabled = false

        public init() {}

        /// Under 85 % of the need. Without a known need, under 6 hours.
        public var isShortNight: Bool {
            if let sleepPercent { return sleepPercent < 85 }
            return asleepMinutes.map { $0 < 360 } ?? false
        }

        public var recoveryZone: RecoveryZone? {
            recovery.map(NoopAnalyticsEngine.recoveryZone(for:))
        }
    }

    public enum Kind: Equatable, Sendable {
        case noData
        case pastDay
        case lowRecovery
        case overTarget
        case targetReached
        case underTarget
        case lateUnderTarget
        case readyHigh
        case readyModerate
        case shortNight
        case fewerSteps
        case usualSteps
        case caloriesLeft
        case measuresOnly
    }

    public enum Measure: Equatable, Sendable {
        case recovery, strain, sleep, steps, calories
    }

    public enum Question: Equatable, Sendable {
        case dinner, todaySession, tomorrowSession, explainSleep, improveRecovery, moveMore, calories
        case macroGoals, journalHabits, daySummary, reviewDay, bedtime
        case capabilities, trackSleep, anySession
    }

    public let kind: Kind
    /// Up to three, the most telling first.
    public let measures: [Measure]
    /// Up to three, each one answerable with what exists.
    public let questions: [Question]

    public init(_ input: Input) {
        let measures = Self.measures(input)
        let kind = measures.isEmpty ? .noData : Self.kind(input)
        self.kind = kind
        self.measures = Array(measures.prefix(3))
        questions = Array(Self.questions(input, kind: kind).prefix(3))
    }

    private static func measures(_ input: Input) -> [Measure] {
        var measures: [Measure] = []
        if input.recovery != nil { measures.append(.recovery) }
        if input.strain != nil { measures.append(.strain) }
        if input.asleepMinutes != nil { measures.append(.sleep) }
        if input.steps != nil { measures.append(.steps) }
        if input.eatenKcal != nil || input.burnedKcal != nil { measures.append(.calories) }
        return measures
    }

    /// The first rule that applies wins: rest before effort, the strap's figures before the phone's.
    private static func kind(_ input: Input) -> Kind {
        if input.isPast { return .pastDay }
        let isLate = input.hour >= 21
        if input.recoveryZone == .red { return .lowRecovery }
        if let strain = input.strain, let target = input.target, input.recovery != nil {
            if strain > target.max { return .overTarget }
            if strain >= target.min { return .targetReached }
            return isLate ? .lateUnderTarget : .underTarget
        }
        if let zone = input.recoveryZone, !isLate { return zone == .green ? .readyHigh : .readyModerate }
        if input.isShortNight { return .shortNight }
        if let steps = input.steps, let usual = input.usualSteps {
            // Before the evening, fewer steps than a whole day says nothing.
            if Double(steps) >= usual.lowerBound { return .usualSteps }
            if input.hour >= 17 { return .fewerSteps }
        }
        if let eaten = input.eatenKcal, let goal = input.goalKcal, eaten < goal { return .caloriesLeft }
        return .measuresOnly
    }

    private static func questions(_ input: Input, kind: Kind) -> [Question] {
        if kind == .noData { return [.capabilities, .trackSleep, .anySession] }
        var questions: [Question] = []
        if input.isPast {
            questions.append(.reviewDay)
        } else if input.hour >= 16, input.goalKcal != nil || input.eatenKcal != nil {
            questions.append(.dinner)
        }
        if let zone = input.recoveryZone {
            if zone != .green { questions.append(.improveRecovery) }
            if !input.isPast { questions.append(input.hour >= 16 ? .tomorrowSession : .todaySession) }
        }
        if input.asleepMinutes != nil { questions.append(.explainSleep) }
        if input.steps != nil, !input.isPast { questions.append(.moveMore) }
        if input.eatenKcal != nil || input.burnedKcal != nil, !input.isPast { questions.append(.calories) }
        if input.goalKcal != nil { questions.append(.macroGoals) }
        if input.journalEnabled, input.recovery != nil { questions.append(.journalHabits) }
        return questions + [.daySummary, .bedtime]
    }
}
