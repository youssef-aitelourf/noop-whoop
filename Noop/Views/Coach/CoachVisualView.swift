import NoopCore
import SwiftUI

/// A visual of a coach message, drawn from the values the message kept.
struct CoachVisualView: View {
    let visual: CoachVisual
    /// When the message was written.
    let date: Date

    var body: some View {
        switch visual {
        case .trend(let series):
            CoachTrendCard(series: series)
        case .figures(let readings):
            CoachFiguresCard(readings: readings, date: date)
        case let .macros(eaten, targets):
            CoachMacrosCard(eaten: eaten, targets: targets, date: date)
        case let .plan(title, steps):
            CoachPlanCard(title: title, steps: steps)
        }
    }
}

/// One or two measures over the same days, one chart under the other.
private struct CoachTrendCard: View {
    let series: [CoachVisual.Series]

    @Environment(AppState.self) private var appState

    var body: some View {
        let styles = series.map { (style: $0.metric.trendStyle($0.points, days: appState.snapshot.days), points: $0.points) }
        let card = VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            ForEach(Array(styles.enumerated()), id: \.offset) { index, item in
                if index > 0 { Hairline() }
                chart(item.style, item.points)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopTile()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(styles.map { spoken($0.style, $0.points) }.joined(separator: " "))

        // One chart can also be heard point by point.
        if styles.count == 1, let item = styles.first, let stats = PeriodStats(item.points) {
            card.accessibilityChartDescriptor(
                TrendChartDescriptor(points: item.points, stats: stats, series: item.style)
            )
        } else {
            card
        }
    }

    private func chart(_ style: TrendSeriesStyle, _ points: [TrendPoint]) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text(verbatim: style.title)
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)
            if let stats = PeriodStats(points) {
                AverageCaption(stats: stats, days: points.count, format: style.format, showsLine: points.count <= 7)
            }
            TrendChart(points: points, series: style, isCompact: true)
                .padding(.top, NoopTheme.Space.xxs)
        }
    }

    private func spoken(_ style: TrendSeriesStyle, _ points: [TrendPoint]) -> String {
        let days = points.count
        guard let stats = PeriodStats(points) else {
            return "\(style.title). " + String(localized: "Aucune mesure sur \(days) jours.")
        }
        var sentences = [
            "\(style.title).",
            String(localized: "Sur \(days) jours : moyenne \(style.format(stats.average)), de \(style.format(stats.minimum)) à \(style.format(stats.maximum))."),
            String(localized: "Dernière mesure : \(style.format(stats.last))."),
        ]
        if stats.missing > 0 {
            sentences.append(String(localized: "Jours sans mesure : \(stats.missing)."))
        }
        return sentences.joined(separator: " ")
    }
}
