import NoopCore
import SwiftUI

/// Where each measure of the coach comes from, and how the app already writes it.
extension CoachMetric {
    var score: VitalsMetric? {
        switch self {
        case .recovery: .recovery
        case .strain: .strain
        case .sleep: .sleep
        default: nil
        }
    }

    var tile: VitalsTile? {
        switch self {
        case .hrv: .hrv
        case .rhr: .rhr
        case .spo2: .spo2
        case .respiratory: .respiratory
        case .steps: .steps
        case .weight: .weight
        case .skinTemperature: .skinTemp
        case .burned: .calories
        case .recovery, .strain, .sleep, .eaten, .protein, .fat, .netCarbs: nil
        }
    }

    var macro: Macro? {
        switch self {
        case .protein: .protein
        case .netCarbs: .netCarbs
        case .fat: .fat
        default: nil
        }
    }

    /// Calories or grams of a macro.
    func amount(in nutrients: Nutrients) -> Double {
        macro?.grams(in: nutrients) ?? nutrients.kcal
    }

    var title: String {
        if let score { return score.title }
        if self == .burned { return String(localized: "Calories dépensées") }
        if let tile { return tile.title }
        return macro?.title ?? String(localized: "Calories notées")
    }

    func format(_ value: Double) -> String {
        if let score { return score.format(value) }
        if self == .burned { return value.wholeKcalText }
        if let tile { return tile.format(value) }
        return macro == nil ? value.wholeKcalText : value.gramsText
    }

    /// The chart of the detail page of the measure, over frozen points.
    func trendStyle(_ points: [TrendPoint], days: [DaySummary]) -> TrendSeriesStyle {
        if let score { return .score(score, days: days) { _ in points } }
        if let tile {
            let startsAtZero = tile == .steps || tile == .calories
            return .tile(tile, title: title, startsAtZero: startsAtZero) { _ in points }
        }
        return TrendSeriesStyle(
            title: title,
            color: macro?.color ?? NoopTheme.textPrimary,
            format: format,
            barText: { $0.appFormatted(decimals: 0) },
            startsAtZero: true,
            points: { _ in points }
        )
    }
}

extension CoachVisual {
    /// A few words to announce the visual.
    var name: String {
        switch self {
        case .trend(let series):
            let titles = series.map(\.metric.title).joined(separator: ", ")
            return String(localized: "courbe \(titles)")
        case .figures(let readings):
            let titles = readings.map(\.metric.title).joined(separator: ", ")
            return String(localized: "chiffres \(titles)")
        case .macros:
            return String(localized: "calories et macros")
        case .plan(let title, _):
            return title
        }
    }
}
