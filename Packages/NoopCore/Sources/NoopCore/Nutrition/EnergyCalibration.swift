import Foundation

/// The calibration the user applied to the estimated days.
public struct EnergyCorrection: Codable, Equatable, Sendable {
    public var kilocaloriesPerDay: Double
    public var appliedOn: String // YYYY-MM-DD

    public init(kilocaloriesPerDay: Double, appliedOn: String) {
        self.kilocaloriesPerDay = kilocaloriesPerDay
        self.appliedOn = appliedOn
    }
}

/// What the meals and the weight say the body really burns: food eaten, less the change of its own energy.
public enum EnergyCalibration: Equatable, Sendable {
    /// Something is still missing.
    case collecting(Progress)
    /// The weight moves too much around its trend: the margin, in kcal per day.
    case tooVariable(margin: Double)
    /// Too far from the calculation to be believed: forgotten meals or a wrong profile.
    case implausible(measured: Double, estimate: Double)
    case ready(Proposal)

    public struct Progress: Equatable, Sendable {
        public let weighIns: Int
        /// Days between the first and the last weigh-in.
        public let weighInSpan: Int
        public let foodDays: Int
        public let foodDaysNeeded: Int
    }

    /// All figures are in kcal per day.
    public struct Proposal: Equatable, Sendable {
        public let measured: Double
        public let estimate: Double
        public let margin: Double
        public var correction: Double { measured - estimate }
    }

    /// The calculation of a day without any correction, and its resting part.
    public struct DayEstimate: Equatable, Sendable {
        public let total: Double
        public let resting: Double

        public init(total: Double, resting: Double) {
            self.total = total
            self.resting = resting
        }
    }

    public static let windowDays = 28
    public static let weighInsNeeded = 6
    public static let weighInSpanNeeded = 14
    static let foodDaysAtLeast = 12
    static let foodDaysShare = 0.8
    /// Less than this share of rest means that meals are missing.
    static let completeDayShare = 0.6
    static let kilocaloriesPerKilogram = 7700.0
    public static let largestMargin = 300.0
    static let plausibleRatio = 0.7...1.4

    /// Over the days before `today`, which is not over yet.
    public static func evaluate(
        today: String, weights: [WeightEntry], days: [NutritionDayTotals], estimate: (String) -> DayEstimate?
    ) -> EnergyCalibration {
        let window = -windowDays ... -1
        var byOffset: [Int: Double] = [:]
        for entry in weights {
            if let offset = offset(of: entry.date, from: today), window.contains(offset) {
                byOffset[offset] = entry.kilograms
            }
        }
        let weighIns = byOffset.sorted { $0.key < $1.key }
        let first = weighIns.first?.key ?? 0
        let last = weighIns.last?.key ?? 0

        // Only between the two ends of the weight trend: it says nothing of the other days.
        var meals: [String: (eaten: Double, estimate: Double)] = [:]
        for day in days where day.entryCount > 0 && !weighIns.isEmpty {
            guard let offset = offset(of: day.date, from: today), (first...last).contains(offset),
                  let calculated = estimate(day.date), day.totals.kcal >= completeDayShare * calculated.resting
            else { continue }
            meals[day.date] = (day.totals.kcal, calculated.total)
        }
        let span = weighIns.isEmpty ? 0 : last - first + 1
        let progress = Progress(
            weighIns: weighIns.count,
            weighInSpan: last - first,
            foodDays: meals.count,
            foodDaysNeeded: max(foodDaysAtLeast, Int((Double(span) * foodDaysShare).rounded(.up)))
        )
        guard progress.weighIns >= weighInsNeeded, progress.weighInSpan >= weighInSpanNeeded,
              progress.foodDays >= progress.foodDaysNeeded
        else { return .collecting(progress) }

        // Least squares over all the weigh-ins: the first and the last alone carry too much water noise.
        let count = Double(weighIns.count)
        let meanDay = weighIns.reduce(0) { $0 + Double($1.key) } / count
        let meanWeight = weighIns.reduce(0) { $0 + $1.value } / count
        let spread = weighIns.reduce(0) { $0 + pow(Double($1.key) - meanDay, 2) }
        let slope = weighIns.reduce(0) { $0 + (Double($1.key) - meanDay) * ($1.value - meanWeight) } / spread
        let residuals = weighIns.reduce(0) {
            $0 + pow($1.value - meanWeight - slope * (Double($1.key) - meanDay), 2)
        }
        let margin = 1.96 * (residuals / (count - 2) / spread).squareRoot() * kilocaloriesPerKilogram
        guard margin <= largestMargin else { return .tooVariable(margin: margin) }

        let eaten = meals.values.reduce(0) { $0 + $1.eaten } / Double(meals.count)
        let calculated = meals.values.reduce(0) { $0 + $1.estimate } / Double(meals.count)
        let measured = eaten - slope * kilocaloriesPerKilogram
        guard plausibleRatio.contains(measured / calculated) else {
            return .implausible(measured: measured, estimate: calculated)
        }
        return .ready(Proposal(measured: measured, estimate: calculated, margin: margin))
    }

    /// Days from `today` to `date`, negative in the past. Nil for a malformed date.
    private static func offset(of date: String, from today: String) -> Int? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        func day(_ key: String) -> Date? {
            let parts = key.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        }
        guard let from = day(today), let to = day(date) else { return nil }
        return calendar.dateComponents([.day], from: from, to: to).day
    }
}
