import Foundation

/// What one home card says of one day, in raw figures: a widget can draw it without the app.
/// No sentence and no color here. Unknown is nil.
public struct HomeCardContent: Sendable, Equatable, Codable {
    /// A phase of the night, in minutes, or a macro, in grams.
    public struct Part: Sendable, Equatable, Codable {
        public enum Kind: String, Sendable, Codable {
            case deep, rem, light, awake, protein, netCarbs, fat
        }

        public let kind: Kind
        public let value: Double?
        public let goal: Double?
        /// Over the same days as the average of the card.
        public fileprivate(set) var average: Double?

        public init(_ kind: Kind, value: Double?, goal: Double? = nil, average: Double? = nil) {
            self.kind = kind
            self.value = value
            self.goal = goal
            self.average = average
        }
    }

    public let card: HomeCard
    public let size: HomeCardSize
    public let date: String
    /// In the unit of the card. The sessions add up their days.
    public let figure: Double?
    public let goal: Double?
    /// 3 or 7 days ending at `date`.
    public let days: [TrendPoint]
    /// Large cards only, over the known days, nil under 2.
    public let average: Double?
    /// How many days the average is made of, 0 without one.
    public let averagedDays: Int
    /// The day under way has a total that is not over: it stays out of the average.
    public let averageLeavesOutToday: Bool
    /// The usual range of a measure.
    public let usual: ClosedRange<Double>?
    /// What the strain of the day aims for.
    public let target: ClosedRange<Double>?
    /// Percent of the sleep need.
    public let share: Double?
    /// The day of the weigh-in behind the figure.
    public let measuredOn: String?
    public let parts: [Part]

    /// The part of one kind.
    public func part(_ kind: Part.Kind) -> Part? {
        parts.first { $0.kind == kind }
    }

    @MainActor
    public init(_ card: HomeCard, _ size: HomeCardSize, _ date: String, _ source: some HomeCardSource) {
        self.card = card
        self.size = size
        self.date = date
        let days = card == .coach ? [] : source.cardDays(card, count: size.days, ending: date)
        self.days = days
        let known = days.compactMap(\.value)
        // A day without a session adds nothing: the total only needs one that has some.
        figure = card == .sessions
            ? (known.isEmpty ? nil : known.reduce(0, +))
            : source.cardFigure(card, on: date)
        goal = source.cardGoal(card, on: date)
        usual = source.cardUsual(card, ending: date)
        target = source.cardTarget(card, on: date)
        share = source.cardShare(card, on: date)
        measuredOn = source.cardMeasuredOn(card, on: date)

        var finished = days
        if card.isRunningTotal { finished.removeAll { $0.date == source.today } }
        let values = finished.compactMap(\.value)
        let isAveraged = size == .large && card.hasAverage && values.count >= 2
        average = isAveraged ? values.reduce(0, +) / Double(values.count) : nil
        averagedDays = isAveraged ? values.count : 0
        averageLeavesOutToday = isAveraged && finished.count < days.count

        var parts = source.cardParts(card, on: date)
        if size == .large, !parts.isEmpty {
            let past = finished.map { source.cardParts(card, on: $0.date) }
            for index in parts.indices {
                let kind = parts[index].kind
                let values = past.compactMap { day in day.first { $0.kind == kind }?.value }
                parts[index].average = values.count >= 2 ? values.reduce(0, +) / Double(values.count) : nil
            }
        }
        self.parts = parts
    }
}

/// Where the figures of the cards come from.
@MainActor
public protocol HomeCardSource {
    /// The day under way.
    var today: String { get }
    /// What the card says of the day.
    func cardFigure(_ card: HomeCard, on date: String) -> Double?
    /// What was measured on each of the `count` days ending at `date`.
    func cardDays(_ card: HomeCard, count: Int, ending date: String) -> [TrendPoint]
    func cardGoal(_ card: HomeCard, on date: String) -> Double?
    func cardUsual(_ card: HomeCard, ending date: String) -> ClosedRange<Double>?
    func cardTarget(_ card: HomeCard, on date: String) -> ClosedRange<Double>?
    func cardShare(_ card: HomeCard, on date: String) -> Double?
    func cardMeasuredOn(_ card: HomeCard, on date: String) -> String?
    func cardParts(_ card: HomeCard, on date: String) -> [HomeCardContent.Part]
}
