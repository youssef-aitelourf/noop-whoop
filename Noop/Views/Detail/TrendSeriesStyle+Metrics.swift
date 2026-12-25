import NoopCore
import SwiftUI

extension TrendSeriesStyle {
    /// Recovery, strain or sleep, in share of the need. `days` gives the strain target of each day.
    static func score(
        _ metric: VitalsMetric, days: [DaySummary], history: @escaping () -> TrendHistory = { TrendHistory() }
    ) -> TrendSeriesStyle {
        let daysByDate = Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        return TrendSeriesStyle(
            title: metric.title,
            color: metric.tint,
            format: metric.format,
            barText: { $0.appFormatted(decimals: metric == .strain ? 1 : 0) },
            startsAtZero: true,
            state: { point in
                guard let value = point.value else { return nil }
                switch metric {
                case .recovery: return .recovery(NoopAnalyticsEngine.recoveryZone(for: value))
                case .sleep: return .sleep(percent: value)
                case .strain:
                    guard let past = daysByDate[point.date], past.recovery?.score != nil else { return nil }
                    return .strain(value, target: past.strainTarget)
                }
            },
            barColor: metric == .recovery
                ? { point in point.value.map { NoopTheme.recoveryColor(for: $0) } ?? metric.tint }
                : nil,
            history: history
        )
    }

    static func tile(
        _ tile: VitalsTile, title: String, startsAtZero: Bool = false,
        history: @escaping () -> TrendHistory = { TrendHistory() }
    ) -> TrendSeriesStyle {
        TrendSeriesStyle(
            title: title,
            color: tile.color,
            format: tile.format,
            barText: { tile.figure($0).number },
            startsAtZero: startsAtZero,
            averagesPerDay: tile == .calories || tile == .steps,
            keepsLine: tile == .weight || tile == .skinTemp,
            history: history
        )
    }
}
