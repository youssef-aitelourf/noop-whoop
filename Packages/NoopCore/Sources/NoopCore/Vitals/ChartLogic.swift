import Foundation

public enum WeightTrend {
    /// Share of a new weigh-in that moves the trend, for one day since the previous one.
    private static let dailyWeight = 0.2

    /// Exponential smoothing of the weigh-ins, oldest first. The longer since the previous one, the more
    /// the new one counts, so that days without weighing do not slow the line down.
    public static func smoothed(_ entries: [WeightEntry]) -> [WeightEntry] {
        var trend: WeightEntry?
        return entries.sorted { $0.date < $1.date }.map { entry in
            guard let previous = trend else {
                trend = entry
                return entry
            }
            let days = max(1, TrendSeries.days(from: previous.date, to: entry.date))
            let share = 1 - pow(1 - dailyWeight, Double(days))
            let next = WeightEntry(
                date: entry.date,
                kilograms: previous.kilograms + share * (entry.kilograms - previous.kilograms)
            )
            trend = next
            return next
        }
    }
}

/// The figures of a period. Days without data count as missing, never as zero.
public struct PeriodStats: Equatable, Sendable {
    public let count: Int
    public let missing: Int
    public let average: Double
    public let minimum: Double
    public let maximum: Double
    public let first: Double
    public let last: Double

    /// Nil when no day of the period has a value.
    public init?(_ points: [TrendPoint]) {
        let values = points.compactMap(\.value)
        guard let first = values.first, let last = values.last else { return nil }
        count = values.count
        missing = points.count - values.count
        average = values.reduce(0, +) / Double(values.count)
        minimum = values.min() ?? first
        maximum = values.max() ?? first
        self.first = first
        self.last = last
    }

    /// Without the day still under way: a total counted until now would pull the average down.
    public init?(_ points: [TrendPoint], unfinished day: String?) {
        self.init(points.filter { $0.date != day })
    }
}

public enum ChartScale {
    /// The values with a margin, so that small differences show. `floor` keeps a flat series readable.
    public static func fitted(_ values: [Double], floor: Double = 0.01) -> ClosedRange<Double> {
        let low = values.min() ?? 0
        let high = values.max() ?? 0
        let margin = max((high - low) * 0.2, abs(high) * floor, 0.5)
        return (low - margin)...(high + margin)
    }
}

public enum UsualPosition: Equatable, Sendable {
    case below, within, above

    public init(_ value: Double, in usual: ClosedRange<Double>) {
        self = value < usual.lowerBound ? .below : value > usual.upperBound ? .above : .within
    }

    /// The value and the usual range on a shared 0...1 scale, with room on both sides.
    public static func barPositions(
        _ value: Double, usual: ClosedRange<Double>
    ) -> (value: Double, usual: ClosedRange<Double>) {
        // The scale follows the range itself: oxygen and temperature move by tenths.
        let spread = usual.upperBound - usual.lowerBound
        let width = spread > 0 ? spread : 1
        let low = min(value, usual.lowerBound) - width / 2
        let span = max(value, usual.upperBound) + width / 2 - low
        func position(_ number: Double) -> Double { (number - low) / span }
        return (position(value), position(usual.lowerBound)...position(usual.upperBound))
    }
}

extension VitalsTile {
    /// Rows of the Vitals page: two tiles each, weight alone on its own. One each with very large text.
    public static func rows(_ tiles: [VitalsTile], oneColumn: Bool = false) -> [[VitalsTile]] {
        var rows: [[VitalsTile]] = []
        var open: [VitalsTile] = []
        for tile in tiles {
            if oneColumn || tile == .weight {
                if !open.isEmpty { rows.append(open) }
                rows.append([tile])
                open = []
            } else {
                open.append(tile)
                if open.count == 2 {
                    rows.append(open)
                    open = []
                }
            }
        }
        if !open.isEmpty { rows.append(open) }
        return rows
    }
}
