import Foundation

public enum VitalsReader {
    public static func reading(_ metric: VitalsMetric, in day: DaySummary) -> MetricReading {
        switch metric {
        case .recovery: reading(day.recovery?.score?.recoveryScore, state: day.recovery?.scoreState)
        case .strain: reading(day.cycle?.score?.strain, state: day.cycle?.scoreState)
        case .sleep: reading(day.sleep?.score?.sleepPerformancePercentage, state: day.sleep?.scoreState)
        }
    }

    /// Filled share of the metric's bar, `0...1`.
    public static func fraction(_ metric: VitalsMetric, value: Double) -> Double {
        guard value.isFinite else { return 0 }
        let scale: Double = metric == .strain ? 21 : 100
        return min(1, max(0, value / scale))
    }

    /// Sensor value for a card. Steps and weight are not in `DaySummary`, so they return `nil`.
    public static func value(_ tile: VitalsTile, in day: DaySummary) -> Double? {
        let recovery = day.recovery?.score
        switch tile {
        case .calories:
            let measured = day.cycle?.score != nil || day.workouts.contains { $0.score != nil }
            return measured && day.caloriesBurned > 0 ? Double(day.caloriesBurned) : nil
        case .skinTemp: return recovery?.skinTempCelsius
        case .hrv: return recovery?.hrvRmssdMilli
        case .rhr: return recovery?.restingHeartRate
        case .spo2: return recovery?.spo2Percentage
        case .respiratory: return day.sleep?.score?.respiratoryRate
        case .steps, .weight: return nil
        }
    }

    private static func reading(_ value: Double?, state: ScoreState?) -> MetricReading {
        if let value, value.isFinite { return .value(value) }
        return state == .pendingScore ? .pending : .missing
    }
}
