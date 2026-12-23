import Charts
import NoopCore
import SwiftUI

/// Weigh-ins of the period. From 5 up, as circles around a smoothed trend line; points only before.
struct WeightChart: View {
    let points: [TrendPoint]

    @Environment(AppState.self) private var appState
    @ScaledMetric(relativeTo: .body) private var height = 220.0

    private static let weighInsForTrend = 5

    var body: some View {
        if let stats = PeriodStats(points) {
            let trend = trend(shows: stats.count >= Self.weighInsForTrend)
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                chart(stats, trend: trend)
                    .frame(height: height)
                    // Larger labels would run into each other.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("\(VitalsTile.weight.title), \(points.count) jours"))
                    .accessibilityChartDescriptor(TrendChartDescriptor(
                        points: points,
                        stats: stats,
                        series: TrendSeriesStyle(
                            title: VitalsTile.weight.title,
                            format: VitalsTile.weight.format,
                            points: { _ in points }
                        )
                    ))
                if !trend.isEmpty { legend }
            }
        } else {
            EmptyStateView(symbol: "scalemass", message: "Aucune donnée sur cette période.")
        }
    }

    /// Smoothed over every entry, so that changing the period does not move the line.
    private func trend(shows: Bool) -> [WeightEntry] {
        guard shows, let start = points.first?.date, let end = points.last?.date else { return [] }
        return WeightTrend.smoothed(appState.weights).filter { $0.date >= start && $0.date <= end }
    }

    private func chart(_ stats: PeriodStats, trend: [WeightEntry]) -> some View {
        Chart {
            ForEach(points) { point in
                if let value = point.value {
                    PointMark(x: .value("Jour", point.date), y: .value("Poids", value))
                        .symbol {
                            if trend.isEmpty {
                                Circle().fill(NoopTheme.textPrimary).frame(width: 9, height: 9)
                            } else {
                                Circle().strokeBorder(NoopTheme.textSecondary, lineWidth: 2).frame(width: 10, height: 10)
                            }
                        }
                }
            }
            ForEach(trend) { entry in
                LineMark(x: .value("Jour", entry.date), y: .value("Tendance", entry.kilograms))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
        }
        .chartXScale(domain: points.map(\.date))
        .chartYScale(domain: ChartScale.fitted([stats.minimum, stats.maximum] + trend.map(\.kilograms)))
        .chartXAxis {
            AxisMarks(preset: .aligned, values: points.map(\.date)) { axisValue in
                AxisValueLabel(collisionResolution: .disabled) {
                    if let date = axisValue.as(String.self), labelledDates.contains(date) {
                        Text(verbatim: DayKey.format(date, .dateTime.day().month(.abbreviated)))
                            .font(.footnote.weight(date == points.last?.date ? .bold : .regular))
                            .foregroundStyle(date == points.last?.date ? NoopTheme.textPrimary : NoopTheme.textMuted)
                            .fixedSize()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(NoopTheme.separator)
                AxisValueLabel()
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textMuted)
            }
        }
    }

    /// Three dates, the last day among them.
    private var labelledDates: Set<String> {
        let step = max(1, (points.count - 1) / 2)
        return Set(points.reversed().enumerated().filter { $0.offset % step == 0 }.map(\.element.date))
    }

    private var legend: some View {
        HStack(spacing: NoopTheme.Space.m) {
            HStack(spacing: NoopTheme.Space.xs) {
                Capsule()
                    .fill(NoopTheme.textPrimary)
                    .frame(width: 22, height: 4)
                Text("Tendance")
            }
            HStack(spacing: NoopTheme.Space.xs) {
                Circle()
                    .strokeBorder(NoopTheme.textSecondary, lineWidth: 2)
                    .frame(width: 10, height: 10)
                Text("Pesées")
            }
        }
        .font(.footnote)
        .foregroundStyle(NoopTheme.textSecondary)
        .accessibilityHidden(true)
    }
}
