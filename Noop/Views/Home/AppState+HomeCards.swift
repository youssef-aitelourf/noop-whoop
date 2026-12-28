import Foundation
import NoopCore

/// The figures of the home cards. Each one is what the page it opens shows.
extension AppState: HomeCardSource {
    var today: String { LocalDay.today }

    func cardFigure(_ card: HomeCard, on date: String) -> Double? {
        switch card {
        case .recovery: score(.recovery, on: date)
        case .strain: score(.strain, on: date)
        case .sleep, .night: asleepMinutes(on: date)
        case .meals: nutrition.eaten(on: date)?.kcal
        case .macros: nutrition.eaten(on: date)?.protein
        // The sessions add up their days.
        case .liveWorkout, .coach, .sessions: nil
        case .calories, .steps, .skinTemp, .weight, .hrv, .rhr, .spo2, .respiratory:
            card.tile.flatMap { tileValue($0, on: date) }
        }
    }

    func cardDays(_ card: HomeCard, count: Int, ending date: String) -> [TrendPoint] {
        switch card {
        case .liveWorkout, .coach: []
        case .recovery: trend(for: VitalsMetric.recovery, days: count, ending: date)
        case .strain: trend(for: VitalsMetric.strain, days: count, ending: date)
        case .sleep, .night: nights(count, ending: date)
        case .sessions: SessionHistory.points(sessionEntries, ending: date, count: count)
        case .meals: TrendSeries.points(ending: date, count: count) { self.nutrition.eaten(on: $0)?.kcal }
        case .macros: TrendSeries.points(ending: date, count: count) { self.nutrition.eaten(on: $0)?.protein }
        case .calories, .steps, .skinTemp, .weight, .hrv, .rhr, .spo2, .respiratory:
            card.tile.map { trend(for: $0, days: count, ending: date) } ?? []
        }
    }

    func cardGoal(_ card: HomeCard, on date: String) -> Double? {
        switch card {
        case .meals: nutrition.shownGoal(on: date)?.kcal
        case .macros: nutrition.shownGoal(on: date)?.protein
        // Only a goal the user chose.
        case .steps: stepGoal.map(Double.init)
        default: nil
        }
    }

    func cardUsual(_ card: HomeCard, ending date: String) -> ClosedRange<Double>? {
        guard card == .hrv || card == .rhr, let tile = card.tile else { return nil }
        return usualRange(tile, ending: date)
    }

    func cardTarget(_ card: HomeCard, on date: String) -> ClosedRange<Double>? {
        guard card == .strain, hasDailyTarget(on: date) else { return nil }
        let target = daySummary(on: date).strainTarget
        return target.min...max(target.min, target.max)
    }

    func cardShare(_ card: HomeCard, on date: String) -> Double? {
        card == .sleep ? score(.sleep, on: date) : nil
    }

    func cardMeasuredOn(_ card: HomeCard, on date: String) -> String? {
        card == .weight ? weights.last { $0.date <= date }?.date : nil
    }

    func cardParts(_ card: HomeCard, on date: String) -> [HomeCardContent.Part] {
        switch card {
        case .night:
            let night = NightSummary(day: daySummary(on: date), phone: phoneDay(on: date))
            return (night.map { $0.phases + [$0.awake].compactMap { $0 } } ?? []).map {
                .init($0.kind, value: Double($0.milli) / 60_000)
            }
        case .meals, .macros:
            let eaten = nutrition.eaten(on: date)
            let targets = nutrition.shownGoal(on: date)?.targets
            return Macro.allCases.map { macro in
                .init(macro.kind, value: eaten.map { macro.grams(in: $0) }, goal: targets.map { macro.grams(in: $0) })
            }
        default:
            return []
        }
    }

    private func score(_ metric: VitalsMetric, on date: String) -> Double? {
        guard case .value(let value) = VitalsReader.reading(metric, in: daySummary(on: date)) else { return nil }
        return value
    }

    private func nights(_ count: Int, ending date: String) -> [TrendPoint] {
        let minutes = asleepMinutesByNight()
        return TrendSeries.points(ending: date, count: count) { minutes[$0] }
    }
}

extension Macro {
    var kind: HomeCardContent.Part.Kind {
        switch self {
        case .protein: .protein
        case .netCarbs: .netCarbs
        case .fat: .fat
        }
    }
}
