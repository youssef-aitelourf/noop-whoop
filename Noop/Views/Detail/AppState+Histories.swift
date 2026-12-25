import Foundation
import NoopCore

/// The values of each chart over everything known. Lookups are built once: a year asks for 365 days.
extension AppState {
    func scoreHistory(_ metric: VitalsMetric) -> TrendHistory {
        var values: [String: Double] = [:]
        for day in snapshot.days {
            if case .value(let value) = VitalsReader.reading(metric, in: day) { values[day.date] = value }
        }
        return TrendHistory(values)
    }

    /// `shown` is the day of the page: it says which source a measure that differs between them keeps,
    /// for every period alike.
    func tileHistory(_ tile: VitalsTile, shown: String) -> TrendHistory {
        switch tile {
        case .steps:
            return TrendHistory(stepsByDay.mapValues(Double.init))
        case .weight:
            return TrendHistory(Dictionary(weights.map { ($0.date, $0.kilograms) }, uniquingKeysWith: { _, last in last }))
        case .calories:
            return calorieHistory()
        case .skinTemp, .hrv, .rhr, .spo2, .respiratory:
            let dates = Set(snapshot.days.map(\.date)).union(showsExamples ? [] : Array(phoneDays.keys))
            return TrendHistory(sensorSeries(tile, dates: dates.sorted(), shown: shown))
        }
    }

    /// WHOOP first, then Apple Health, as `asleepMinutes(on:)`.
    func asleepHistory() -> TrendHistory {
        var values = showsExamples ? [:] : phoneDays.compactMapValues(\.asleepMinutes)
        for day in snapshot.days where day.sleep != nil && day.sleepDurationMilli > 0 {
            values[day.date] = Double(day.sleepDurationMilli) / 60_000
        }
        return TrendHistory(values)
    }

    private func calorieHistory() -> TrendHistory {
        let days = daysByDate
        let sessionsByDate = Dictionary(grouping: sessions, by: \.date)
        let now = Date()
        // Without steps or a session, a past day has nothing of its own to go back to.
        let known = [stepsByDay.keys.min(), sessionsByDate.keys.min(), snapshot.days.map(\.date).min()]
        return TrendHistory(first: known.compactMap { $0 }.min(), value: { date in
            self.energyBurned(on: date, day: days[date], sessions: sessionsByDate[date] ?? [], now: now)?.total
                ?? VitalsSources.reading(.calories, day: days[date], phone: nil)?.value
        })
    }
}

extension TrendHistory {
    init(_ values: [String: Double]) {
        self.init(first: values.keys.min(), value: { values[$0] })
    }
}
