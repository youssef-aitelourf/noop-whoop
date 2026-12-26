import Foundation

/// The figures of one moment, live or saved. Nil is unknown, never zero.
public struct DayPointFacts: Equatable, Sendable {
    public var moment: DayMoment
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

    public init(moment: DayMoment) {
        self.moment = moment
    }

    /// Nil for a moment this version does not know.
    public init?(_ point: DayPoint) {
        guard let moment = DayMoment(rawValue: point.moment) else { return nil }
        self.moment = moment
        steps = point.steps
        stepGoal = point.stepGoal
        eatenKcal = point.eatenKcal
        goalKcal = point.goalKcal
        protein = point.protein
        proteinGoal = point.proteinGoal
        burnedKcal = point.burnedKcal
        asleepMinutes = point.asleepMinutes
        sleepPercent = point.sleepPercent
        sessionMinutes = point.sessionMinutes
    }

    public func point(happenedAt: Date? = nil, takenAt: Date?) -> DayPoint {
        DayPoint(
            moment: moment, happenedAt: happenedAt, takenAt: takenAt, steps: steps, stepGoal: stepGoal, eatenKcal: eatenKcal,
            goalKcal: goalKcal, protein: protein, proteinGoal: proteinGoal, burnedKcal: burnedKcal,
            asleepMinutes: asleepMinutes, sleepPercent: sleepPercent, sessionMinutes: sessionMinutes
        )
    }

    // MARK: Rows

    public struct Row: Equatable, Sendable, Identifiable {
        public enum Kind: String, Sendable {
            case night, stepsLeft, kcalLeft, proteinLeft
            case steps, kcalEaten, proteinEaten, kcalBurned, sessions
        }

        public let kind: Kind
        /// What is left, or what was done; above the goal when `isOver`.
        public let value: Int
        public let total: Int?
        public var isOver = false
        /// The goal is reached.
        public var isDone = false

        public var id: Kind { kind }

        public init(kind: Kind, value: Int, total: Int? = nil, isOver: Bool = false, isDone: Bool = false) {
            self.kind = kind
            self.value = value
            self.total = total
            self.isOver = isOver
            self.isDone = isDone
        }
    }

    public var rows: [Row] {
        let rows: [Row?] = switch moment {
        case .wake, .morning:
            [asleepMinutes.map { Row(kind: .night, value: $0) }, stepsLeft, kcalLeft, proteinLeft]
        case .midday, .afternoon:
            [stepsLeft, kcalLeft, proteinLeft]
        case .breakfast, .lunch, .snack, .dinner:
            [kcalLeft, proteinLeft, stepsLeft]
        case .session:
            [done(.sessions, sessionMinutes, of: nil), stepsLeft, kcalLeft, proteinLeft]
        case .steps:
            [stepsDone, kcalLeft, proteinLeft]
        case .end, .evening:
            [
                stepsDone,
                done(.kcalEaten, eatenKcal, of: goalKcal),
                done(.proteinEaten, protein, of: proteinGoal),
                done(.kcalBurned, burnedKcal, of: nil),
                done(.sessions, sessionMinutes, of: nil),
            ]
        }
        return rows.compactMap { $0 }
    }

    private var stepsDone: Row? {
        steps.map { Row(kind: .steps, value: $0, total: stepGoal, isDone: stepGoal.map { $0 <= (steps ?? 0) } ?? false) }
    }

    /// Something eaten, burned or done: nothing is nothing to show.
    private func done(_ kind: Row.Kind, _ value: Int?, of total: Int?) -> Row? {
        guard let value, value > 0 else { return nil }
        return Row(kind: kind, value: value, total: total)
    }

    private var stepsLeft: Row? {
        guard let steps, let stepGoal else { return nil }
        return Row(kind: .stepsLeft, value: max(0, stepGoal - steps), total: stepGoal, isDone: steps >= stepGoal)
    }

    /// In the morning nothing logged is the whole goal left; later it more likely means meals not logged.
    private func isFoodKnown(_ eaten: Int) -> Bool {
        eaten > 0 || moment.isMorning
    }

    private var kcalLeft: Row? {
        guard let eaten = eatenKcal, let goal = goalKcal, isFoodKnown(eaten) else { return nil }
        return Row(kind: .kcalLeft, value: abs(goal - eaten), total: goal, isOver: eaten > goal)
    }

    private var proteinLeft: Row? {
        // By the meals as a whole: a breakfast without protein is logged all the same.
        guard let protein, let goal = proteinGoal, isFoodKnown(eatenKcal ?? protein) else { return nil }
        return Row(kind: .proteinLeft, value: max(0, goal - protein), total: goal, isDone: protein >= goal)
    }

    // MARK: Verdict

    public enum Steps: Equatable, Sendable {
        case unknown, done
        /// Minutes of walking.
        case left(Int)
    }

    public enum Food: String, Sendable { case unknown, nothingLogged, meal, light, none, over }

    public enum Night: String, Sendable { case unknown, short, normal }

    public struct Verdict: Equatable, Sendable {
        public let steps: Steps
        public let food: Food
        /// Only said in the morning.
        public let night: Night
    }

    public var verdict: Verdict {
        Verdict(steps: stepsVerdict, food: foodVerdict, night: nightVerdict)
    }

    private var stepsVerdict: Steps {
        guard let steps, let stepGoal else { return .unknown }
        let left = stepGoal - steps
        guard left > 0 else { return .done }
        // A hundred steps a minute, to the nearest five minutes.
        return .left(max(5, Int((Double(left) / 500).rounded()) * 5))
    }

    private var foodVerdict: Food {
        guard let eaten = eatenKcal, let goal = goalKcal else { return .unknown }
        if eaten == 0 { return .nothingLogged }
        switch goal - eaten {
        case 500...: return .meal
        case 150..<500: return .light
        case 0..<150: return .none
        default: return .over
        }
    }

    private var nightVerdict: Night {
        guard moment.isMorning, let asleepMinutes else { return .unknown }
        var input = CoachAdvice.Input()
        input.asleepMinutes = Double(asleepMinutes)
        input.sleepPercent = sleepPercent.map(Double.init)
        return input.isShortNight ? .short : .normal
    }

    /// What a sentence rests on: it stays true while this does not change. The figures are written beside it.
    public var basis: String {
        let verdict = verdict
        let steps = switch verdict.steps {
        case .unknown: "unknown"
        case .done: "done"
        case .left: "left"
        }
        return [moment.rawValue, steps, verdict.food.rawValue, verdict.night.rawValue, AppLanguage.current.rawValue]
            .joined(separator: "|")
    }
}
