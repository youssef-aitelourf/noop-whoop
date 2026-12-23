import Accessibility
import Charts
import NoopCore
import SwiftUI

/// Up to 7 days, outlined bars with their value; longer, plain bars and the value of the touched day.
struct TrendChart: View {
    let points: [TrendPoint]
    let series: TrendSeriesStyle
    /// Lower, for a chart in a conversation.
    var isCompact = false

    var body: some View {
        if let stats = PeriodStats(points) {
            content(stats)
                // Larger labels would run into each other.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(series.title), \(points.count) jours"))
                .accessibilityChartDescriptor(TrendChartDescriptor(points: points, stats: stats, series: series))
        } else {
            EmptyStateView(symbol: "chart.bar", message: "Aucune donnée sur cette période.")
        }
    }

    // Bars start at zero, so they flatten values that all sit within 10 % of the highest one
    // (weight, temperature, oxygen): those get a line and points on a tight scale instead.
    @ViewBuilder
    private func content(_ stats: PeriodStats) -> some View {
        let usesLine = !series.startsAtZero && stats.minimum > stats.maximum * 0.9
        if !usesLine && points.count <= 7 {
            WeekBars(points: points, series: series, stats: stats, heightScale: isCompact ? 0.6 : 1)
        } else {
            PeriodChart(
                points: points, series: series, usesLine: usesLine, average: average(stats),
                heightScale: isCompact ? 0.6 : 1
            )
        }
    }

    /// The line the caption of a week speaks of.
    private func average(_ stats: PeriodStats) -> Double? {
        points.count <= 7 && stats.count > 1 ? stats.average : nil
    }
}

private struct WeekBars: View {
    let points: [TrendPoint]
    let series: TrendSeriesStyle
    let stats: PeriodStats
    let heightScale: Double

    @ScaledMetric(relativeTo: .body) private var fullHeight = 180.0
    @ScaledMetric(relativeTo: .footnote) private var valueHeight = 22.0

    private var height: Double { fullHeight * heightScale }
    private var top: Double { max(stats.maximum, .leastNonzeroMagnitude) }

    var body: some View {
        VStack(spacing: NoopTheme.Space.xs) {
            HStack(alignment: .bottom, spacing: NoopTheme.Space.xs) {
                ForEach(points) { point in
                    column(point)
                }
            }
            .frame(height: height + valueHeight, alignment: .bottom)
            .background(alignment: .bottom) {
                if stats.count > 1 {
                    Rectangle()
                        .fill(NoopTheme.textPrimary)
                        .frame(height: 3)
                        .offset(y: -height * stats.average / top + 1.5)
                }
            }
            HStack(spacing: NoopTheme.Space.xs) {
                ForEach(points) { point in
                    Text(verbatim: DayKey.format(point.date, .dateTime.weekday(.abbreviated)))
                        .font(.footnote.weight(point.date == points.last?.date ? .bold : .regular))
                        .foregroundStyle(point.date == points.last?.date ? NoopTheme.textPrimary : NoopTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    // A day without data keeps its column empty.
    @ViewBuilder
    private func column(_ point: TrendPoint) -> some View {
        if let value = point.value {
            let isLast = point.date == points.last?.date
            let color = series.barColor?(point) ?? series.color
            let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.small, style: .continuous)
            let barHeight = max(8, height * value / top)
            VStack(spacing: NoopTheme.Space.xxs) {
                Text(verbatim: (series.barText ?? series.format)(value))
                    .font(.footnote.weight(isLast ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .padding(.horizontal, 2)
                    // Keeps the figure readable where the average line passes.
                    .background(NoopTheme.background)
                shape
                    .fill(isLast ? color : NoopTheme.background)
                    .overlay { shape.strokeBorder(color, lineWidth: NoopTheme.outlineWidth) }
                    .overlay(alignment: .top) {
                        if let state = series.state(point), barHeight >= 32 {
                            Image(systemName: state.level.symbol)
                                .font(.footnote)
                                .foregroundStyle(isLast ? NoopTheme.onAccent : NoopTheme.textPrimary)
                                .padding(.top, NoopTheme.Space.xs)
                        }
                    }
                    .frame(height: barHeight)
            }
            .frame(maxWidth: .infinity)
        } else {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: 1)
        }
    }
}

private struct PeriodChart: View {
    let points: [TrendPoint]
    let series: TrendSeriesStyle
    let usesLine: Bool
    var average: Double?
    let heightScale: Double

    @ScaledMetric(relativeTo: .body) private var height = 200.0
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var touched: String?

    /// Past days stay at 3:1 on the background, in light and dark.
    private static let pastOpacity = 0.8

    private var shown: TrendPoint? {
        points.first { $0.date == touched && $0.value != nil } ?? points.last { $0.value != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            if let shown, let value = shown.value {
                Text("\(DayKey.long(shown.date)) : \(series.format(value))")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
            }
            chart
                .frame(height: height * heightScale)
        }
        .noopFeedback(.selection, trigger: touched)
    }

    private var domain: ClosedRange<Double> {
        let values = points.compactMap(\.value)
        return usesLine ? ChartScale.fitted(values) : 0...max((values.max() ?? 0) * 1.1, 1)
    }

    private var chart: some View {
        Chart {
            if let average {
                RuleMark(y: .value("Moyenne", average))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            if usesLine {
                lineMarks
            } else {
                barMarks
            }
        }
        .chartXScale(domain: points.map(\.date))
        .chartYScale(domain: domain)
        .chartXAxis {
            // Charts thins out string axes by itself unless every day gets a mark: choose the labels here.
            AxisMarks(preset: .aligned, values: points.map(\.date)) { axisValue in
                AxisValueLabel(collisionResolution: .disabled) {
                    if let date = axisValue.as(String.self), labelledDates.contains(date) {
                        Text(verbatim: axisLabel(date))
                            .font(.footnote.weight(date == points.last?.date ? .bold : .regular))
                            .foregroundStyle(date == points.last?.date ? NoopTheme.textPrimary : NoopTheme.textMuted)
                            .fixedSize()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { axisValue in
                AxisGridLine().foregroundStyle(NoopTheme.separator)
                AxisValueLabel {
                    if let value = axisValue.as(Double.self) {
                        Text(verbatim: series.format(value))
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.textMuted)
                    }
                }
            }
        }
        // A tap rather than a drag, which would hold the scrolling of the page.
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        guard let frame = proxy.plotFrame else { return }
                        touched = proxy.value(atX: location.x - geometry[frame].origin.x, as: String.self)
                    }
            }
        }
    }

    @ChartContentBuilder private var barMarks: some ChartContent {
        ForEach(points) { point in
            if let value = point.value {
                BarMark(x: .value("Jour", point.date), y: .value(series.title, value))
                    .foregroundStyle(color(of: point))
                    .cornerRadius(NoopTheme.Radius.bar)
            }
        }
    }

    // One series per run of consecutive days, so the line never crosses a day without data.
    @ChartContentBuilder private var lineMarks: some ChartContent {
        ForEach(Array(points.split { $0.value == nil }.enumerated()), id: \.offset) { index, run in
            ForEach(run) { point in
                if let value = point.value {
                    LineMark(x: .value("Jour", point.date), y: .value(series.title, value), series: .value("Série", index))
                        .foregroundStyle((series.barColor?(point) ?? series.color).opacity(Self.pastOpacity))
                    PointMark(x: .value("Jour", point.date), y: .value(series.title, value))
                        .foregroundStyle(color(of: point))
                        .symbolSize(point.date == shown?.date ? 90 : 36)
                }
            }
        }
    }

    private func color(of point: TrendPoint) -> Color {
        let color = series.barColor?(point) ?? series.color
        return point.date == shown?.date ? color : color.opacity(Self.pastOpacity)
    }

    /// Counted back from the displayed day, so it always has a label.
    private var labelledDates: Set<String> {
        // Half as many with large text, where they would overlap.
        let step = (points.count <= 7 ? 1 : (points.count <= 14 ? 3 : 7)) * (typeSize.isAccessibilitySize ? 2 : 1)
        return Set(points.reversed().enumerated().filter { $0.offset % step == 0 }.map(\.element.date))
    }

    private func axisLabel(_ date: String) -> String {
        points.count <= 7
            ? DayKey.format(date, .dateTime.weekday(.abbreviated))
            : DayKey.format(date, .dateTime.day().month(.abbreviated))
    }
}

/// What VoiceOver says and plays for a chart.
struct TrendChartDescriptor: AXChartDescriptorRepresentable {
    let points: [TrendPoint]
    let stats: PeriodStats
    let series: TrendSeriesStyle

    func makeChartDescriptor() -> AXChartDescriptor {
        let format = series.format
        let days = points.compactMap { point in
            point.value.map { (name: DayKey.long(point.date), value: $0) }
        }
        return AXChartDescriptor(
            title: series.title,
            summary: String(localized: "Plus bas \(format(stats.minimum)), plus haut \(format(stats.maximum)), moyenne \(format(stats.average)), dernière valeur \(format(stats.last))."),
            xAxis: AXCategoricalDataAxisDescriptor(
                title: String(localized: "Jour"), categoryOrder: days.map(\.name)
            ),
            yAxis: AXNumericDataAxisDescriptor(
                title: series.title,
                range: stats.minimum...max(stats.maximum, stats.minimum + 1),
                gridlinePositions: [],
                valueDescriptionProvider: format
            ),
            series: [AXDataSeriesDescriptor(
                name: series.title,
                isContinuous: false,
                dataPoints: days.map { AXDataPoint(x: $0.name, y: $0.value) }
            )]
        )
    }
}
