import Foundation

/// A measure the coach can ask the app to draw.
public enum CoachMetric: String, Codable, CaseIterable, Sendable {
    case recovery, strain, sleep, hrv, rhr, spo2, respiratory, steps, weight
    case skinTemperature = "skin_temp"
    case burned, eaten, protein, fat
    case netCarbs = "net_carbs"
}

/// What the coach asks to show. It names measures, never their values: the app has them.
public enum CoachVisualRequest: Equatable, Sendable {
    /// One or two measures over 7, 14 or 30 days.
    case trend([CoachMetric], days: Int)
    /// Up to four measures of the day.
    case figures([CoachMetric])
    /// What was eaten today against the goal.
    case macros
    /// Up to six steps, such as a session. The only content the coach writes itself.
    case plan(title: String, steps: [CoachPlanStep])
}

public struct CoachPlanStep: Codable, Equatable, Sendable {
    public let label: String
    public let detail: String

    public init(label: String, detail: String) {
        self.label = label
        self.detail = detail
    }
}

/// What a message shows, with the values of the moment: an old conversation never changes.
public enum CoachVisual: Codable, Equatable, Sendable {
    case trend([Series])
    case figures([Reading])
    case macros(eaten: Nutrients, targets: MacroTargets?)
    case plan(title: String, steps: [CoachPlanStep])

    public struct Series: Codable, Equatable, Sendable {
        public let metric: CoachMetric
        /// Consecutive days, oldest first. A day without data has no value.
        public let points: [TrendPoint]

        public init(metric: CoachMetric, points: [TrendPoint]) {
            self.metric = metric
            self.points = points
        }
    }

    public struct Reading: Codable, Equatable, Sendable {
        public let metric: CoachMetric
        public let value: Double
        /// The strain target, or the usual range of the other measures.
        public let range: ClosedRange<Double>?

        public init(metric: CoachMetric, value: Double, range: ClosedRange<Double>? = nil) {
            self.metric = metric
            self.value = value
            self.range = range
        }
    }
}

/// The values the app can draw, gathered when a question is sent.
public struct CoachVisualData: Sendable {
    /// 30 consecutive days ending on the day of the conversation, oldest first.
    public var series: [CoachMetric: [TrendPoint]]
    public var ranges: [CoachMetric: ClosedRange<Double>]
    public var eatenToday: Nutrients?
    public var targets: MacroTargets?
    /// YYYY-MM-DD date corresponding to the last point in `series` (the date shown by `figures`).
    public var date: String?

    public init(
        series: [CoachMetric: [TrendPoint]] = [:], ranges: [CoachMetric: ClosedRange<Double>] = [:],
        eatenToday: Nutrients? = nil, targets: MacroTargets? = nil, date: String? = nil
    ) {
        self.series = series
        self.ranges = ranges
        self.eatenToday = eatenToday
        self.targets = targets
        self.date = date
    }
}
