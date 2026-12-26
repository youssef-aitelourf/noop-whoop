import Foundation

/// The points of each day, keyed `yyyy-MM-dd`: one per moment at most.
public typealias DayPointHistory = [String: [DayPoint]]

extension Dictionary where Key == String, Value == [DayPoint] {
    public static var keptDays: Int { 180 }

    public func point(_ moment: DayMoment, on day: String) -> DayPoint? {
        self[day]?.first { $0.moment == moment.rawValue }
    }

    /// The moments of a day, in the order they happened. The fixed hours come in theirs.
    public func moments(on day: String) -> [DayMoment] {
        (self[day] ?? []).compactMap { point in DayMoment(rawValue: point.moment).map { ($0, point) } }
            .sorted { left, right in
                if let a = left.0.fixedMinutes, let b = right.0.fixedMinutes { return a < b }
                return (left.1.happenedAt ?? left.1.takenAt ?? .distantPast)
                    < (right.1.happenedAt ?? right.1.takenAt ?? .distantPast)
            }
            .map(\.0)
    }

    /// Replaces the point of the same moment, except that steps read back never replace a point that was taken.
    public mutating func insert(_ point: DayPoint, on day: String) {
        var points = self[day] ?? []
        if let index = points.firstIndex(where: { $0.moment == point.moment }) {
            guard point.takenAt != nil || points[index].takenAt == nil else { return }
            points[index] = point
        } else {
            points.append(point)
        }
        self[day] = points
    }

    public func pruned(today: String) -> Self {
        guard let first = TrendSeries.points(ending: today, count: Self.keptDays, value: { _ in nil }).first?.date
        else { return self }
        return filter { $0.key >= first }
    }

    /// With a restored copy: what this iPhone has wins, unless it only read the steps back.
    public func merging(restored: Self) -> Self {
        var result = self
        for (day, points) in restored {
            for point in points {
                let own = result[day]?.first { $0.moment == point.moment }
                if own == nil || (own?.takenAt == nil && point.takenAt != nil) { result.insert(point, on: day) }
            }
        }
        return result
    }

    /// Without what came from an account: the meals and the words of its coach.
    public func withoutAccountData() -> Self {
        mapValues { points in
            // A meal logged there goes with it.
            points.filter { DayMoment(rawValue: $0.moment)?.meal == nil }.map { point in
                var point = point
                point.eatenKcal = nil
                point.goalKcal = nil
                point.protein = nil
                point.proteinGoal = nil
                point.sentence = nil
                point.sentenceBasis = nil
                return point
            }
        }
    }
}

private func median(_ values: [Int]) -> Double {
    let sorted = values.sorted()
    let middle = sorted.count / 2
    if sorted.count % 2 == 1 { return Double(sorted[middle]) }
    return Double(sorted[middle - 1] + sorted[middle]) / 2
}

/// The steps a day is measured against: the chosen ones, else the usual ones.
public struct StepGoal: Equatable, Sendable {
    public static let range = 1000...50000
    public static let step = 500

    public let steps: Int
    /// Worked out from the past days, not chosen.
    public let isUsual: Bool

    public init(steps: Int, isUsual: Bool) {
        self.steps = steps
        self.isUsual = isUsual
    }

    /// Usual: the median of the last 30 full days that have steps, to the nearest 500. Nil under 7 days.
    public static func resolved(chosen: Int?, steps: [String: Int], before today: String) -> StepGoal? {
        if let chosen { return StepGoal(steps: chosen, isUsual: false) }
        let values = steps.filter { $0.key < today && $0.value > 0 }
            .sorted { $0.key < $1.key }
            .suffix(30)
            .map(\.value)
        guard values.count >= 7 else { return nil }
        let rounded = Int((median(values) / Double(step)).rounded()) * step
        return StepGoal(steps: Swift.max(step, rounded), isUsual: true)
    }
}
