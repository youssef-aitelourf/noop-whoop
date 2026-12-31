import Accessibility
import Charts
import NoopCore
import SwiftUI

/// Up to 7 days, outlined bars with their value; longer, plain bars and the value of the touched day.
struct TrendChart: View {
    let points: [TrendPoint]
    let series: TrendSeriesStyle
    /// What each point stands for.
    var grouping: TrendPeriod.Grouping = .day
    /// Lower, for a chart in a conversation.
    var isCompact = false
    /// The day touched. With it, every day can be, even one without a value.
    var selection: Binding<String>?
    /// Weeks or months: their bars, so the line weighs the measured days as the caption does.
    var bars: [TrendBar]?

    var body: some View {
        let stats = PeriodStats(points)
        if stats != nil || (selection != nil && series.keepsEmptyDays) {
            content(stats)
                // Larger labels would run into each other.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
                .accessibilityChartDescriptor(TrendChartDescriptor(
                    points: points, stats: stats, series: series, grouping: grouping
                ))
                .modifier(DaySteps(points: points, series: series, grouping: grouping, selection: selection))
                .noopFeedback(.selection, trigger: selection?.wrappedValue)
        } else {
            EmptyStateView(symbol: "chart.bar", message: "Aucune donnée sur cette période.")
        }
    }

    private var label: Text {
        switch grouping {
        case .day: Text("\(series.title), \(points.count) jours")
        case .week: Text("\(series.title), \(points.count) semaines")
        case .month: Text("\(series.title), \(points.count) mois")
        }
    }

    // Bars start at zero, so they flatten values that all sit within 10 % of the highest one
    // (weight, temperature, oxygen): those get a line and points on a tight scale instead.
    @ViewBuilder
    private func content(_ stats: PeriodStats?) -> some View {
        let usesLine = stats.map {
            !series.startsAtZero && ((series.keepsLine && grouping != .day) || $0.minimum > $0.maximum * 0.9)
        } ?? false
        if !usesLine && grouping == .day && points.count <= 7 {
            WeekBars(
                points: points, series: series, average: average, heightScale: isCompact ? 0.6 : 1,
                selection: selection
            )
        } else {
            PeriodChart(
                points: points, series: series, grouping: grouping, usesLine: usesLine, average: average,
                heightScale: isCompact ? 0.6 : 1, selection: selection
            )
        }
    }

    /// The line the caption of the period speaks of, over a week as over months.
    private var average: Double? {
        guard series.showsAverage else { return nil }
        if let bars, grouping != .day { return TrendBar.averageLine(bars, summed: series.summed) }
        return PeriodStats.averageLine(points, unfinished: series.unfinishedDay)
    }
}

private struct WeekBars: View {
    let points: [TrendPoint]
    let series: TrendSeriesStyle
    var average: Double?
    let heightScale: Double
    var selection: Binding<String>?

    @ScaledMetric(relativeTo: .body) private var fullHeight = 180.0
    @ScaledMetric(relativeTo: .footnote) private var valueHeight = 22.0
    @State private var touched: String?

    private var height: Double { fullHeight * heightScale }
    private var top: Double { max(points.compactMap(\.value).max() ?? 0, .leastNonzeroMagnitude) }
    /// Filled bar and bold label.
    private var highlighted: String? { selection?.wrappedValue ?? touched ?? points.last?.date }
    private var activePoint: TrendPoint? {
        guard let target = selection?.wrappedValue ?? touched else { return nil }
        return points.first { $0.date == target }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            if let active = activePoint {
                Text(verbatim: String(localized: "\(DayKey.long(active.date)) : \(series.text(active.value))"))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(NoopTheme.textPrimary)
            }
            HStack(alignment: .bottom, spacing: NoopTheme.Space.xs) {
                ForEach(points) { point in
                    column(point)
                }
            }
            .frame(height: height + valueHeight, alignment: .bottom)
            .background(alignment: .bottom) {
                if let average {
                    // Dashed, as over longer periods.
                    AverageRule()
                        .stroke(NoopTheme.textPrimary.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .frame(height: 1.5)
                        .offset(y: -height * average / top + 0.75)
                }
            }
            HStack(spacing: NoopTheme.Space.xs) {
                ForEach(points) { point in
                    Text(verbatim: DayKey.format(point.date, .dateTime.weekday(.abbreviated)))
                        .font(.footnote.weight(point.date == highlighted ? .bold : .regular))
                        .foregroundStyle(point.date == highlighted ? NoopTheme.textPrimary : NoopTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        // Over the bar and its label: any day can be tapped to read its exact date and value.
        .overlay {
            HStack(spacing: NoopTheme.Space.xs) {
                ForEach(points) { point in
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if let selection {
                                selection.wrappedValue = point.date
                            } else {
                                touched = point.date
                            }
                        }
                }
            }
        }
        .noopFeedback(.selection, trigger: touched)
    }

    // A day without data keeps its column empty.
    @ViewBuilder
    private func column(_ point: TrendPoint) -> some View {
        if let value = point.value {
            let isHighlighted = point.date == highlighted
            let color = series.barColor?(point) ?? series.color
            let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.small, style: .continuous)
            let barHeight = max(8, height * value / top)
            VStack(spacing: NoopTheme.Space.xxs) {
                Text(verbatim: (series.barText ?? series.format)(value))
                    .font(.footnote.weight(isHighlighted ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .padding(.horizontal, 2)
                    // Keeps the figure readable where the average line passes.
                    .background(NoopTheme.background)
                shape
                    .fill(isHighlighted ? color : NoopTheme.background)
                    .overlay { shape.strokeBorder(color, lineWidth: NoopTheme.outlineWidth) }
                    .overlay(alignment: .top) {
                        if let state = series.state(point), barHeight >= 32 {
                            Image(systemName: state.level.symbol)
                                .font(.footnote)
                                .foregroundStyle(isHighlighted ? NoopTheme.onAccent : NoopTheme.textPrimary)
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
    let grouping: TrendPeriod.Grouping
    let usesLine: Bool
    var average: Double?
    let heightScale: Double
    var selection: Binding<String>?

    @ScaledMetric(relativeTo: .body) private var height = 200.0
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var touched: String?

    /// Past days stay at 3:1 on the background, in light and dark.
    private static let pastOpacity = 0.8

    private var shown: TrendPoint? {
        if let selection { return points.first { $0.date == selection.wrappedValue } }
        return points.first { $0.date == touched && $0.value != nil } ?? points.last { $0.value != nil }
    }

    /// Bold label.
    private var highlighted: String? { selection?.wrappedValue ?? points.last?.date }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            if let shown {
                Text(verbatim: grouping == .day
                    ? String(localized: "\(DayKey.long(shown.date)) : \(series.text(shown.value))")
                    : "\(grouping.name(shown.date)) · \(series.barText(of: shown.value))")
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
                    .foregroundStyle(NoopTheme.textPrimary.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .annotation(position: .top, alignment: .trailing, spacing: 2) {
                        Text("moy. \(series.format(average))")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(NoopTheme.textPrimary)
                            .accessibilityHidden(true)
                    }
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
                            .font(.footnote.weight(date == highlighted ? .bold : .regular))
                            .foregroundStyle(date == highlighted ? NoopTheme.textPrimary : NoopTheme.textMuted)
                            .fixedSize()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { axisValue in
                AxisGridLine().foregroundStyle(NoopTheme.separator)
                AxisValueLabel {
                    // Without any value, the scale would mean nothing.
                    if let value = axisValue.as(Double.self), points.contains(where: { $0.value != nil }) {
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
                        let date = proxy.value(atX: location.x - geometry[frame].origin.x, as: String.self)
                        if let selection {
                            if let date { selection.wrappedValue = date }
                        } else {
                            touched = date
                        }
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

    /// Counted from the highlighted day, so it always has a label.
    private var labelledDates: Set<String> {
        let every = switch grouping {
        case .day: points.count <= 7 ? 1 : (points.count <= 14 ? 3 : 7)
        case .week: points.count <= 13 ? 4 : 8
        case .month: 3
        }
        // Half as many with large text, where they would overlap.
        let step = every * (typeSize.isAccessibilitySize ? 2 : 1)
        let anchor = points.firstIndex { $0.date == highlighted } ?? points.count - 1
        return Set(points.enumerated().filter { ($0.offset - anchor) % step == 0 }.map(\.element.date))
    }

    private func axisLabel(_ date: String) -> String {
        if grouping == .month { return DayKey.format(date, .dateTime.month(.abbreviated)) }
        return grouping == .day && points.count <= 7
            ? DayKey.format(date, .dateTime.weekday(.abbreviated))
            : DayKey.format(date, .dateTime.day().month(.abbreviated))
    }
}

/// VoiceOver moves the selection, one day or bar per swipe.
struct DaySteps: ViewModifier {
    let points: [TrendPoint]
    let series: TrendSeriesStyle
    var grouping: TrendPeriod.Grouping = .day
    let selection: Binding<String>?

    func body(content: Content) -> some View {
        if let selection {
            let index = points.firstIndex { $0.date == selection.wrappedValue }
            content
                .accessibilityValue(index.map {
                    String(localized: "\(grouping.name(points[$0].date)) : \(series.barText(of: points[$0].value, grouping))")
                } ?? "")
                .accessibilityAdjustableAction { direction in
                    guard let index else { return }
                    let next = index + (direction == .increment ? 1 : -1)
                    if points.indices.contains(next) { selection.wrappedValue = points[next].date }
                }
        } else {
            content
        }
    }
}

/// What VoiceOver says and plays for a chart.
struct TrendChartDescriptor: AXChartDescriptorRepresentable {
    let points: [TrendPoint]
    let stats: PeriodStats?
    let series: TrendSeriesStyle
    var grouping: TrendPeriod.Grouping = .day

    func makeChartDescriptor() -> AXChartDescriptor {
        let format = series.format
        let days = points.compactMap { point in
            point.value.map { (name: grouping.name(point.date), value: $0) }
        }
        let low = stats?.minimum ?? 0
        let high = stats?.maximum ?? 0
        let finished = PeriodStats(points, unfinished: series.unfinishedDay)
        var summary: String?
        if let stats, let finished {
            summary = String(localized: "Plus bas \(format(finished.minimum)), plus haut \(format(finished.maximum)), moyenne \(format(finished.average)), dernière valeur \(format(stats.last)).")
        }
        return AXChartDescriptor(
            title: series.title,
            summary: series.spokenSummary ?? summary,
            xAxis: AXCategoricalDataAxisDescriptor(
                title: grouping.axisTitle, categoryOrder: days.map(\.name)
            ),
            yAxis: AXNumericDataAxisDescriptor(
                title: series.title,
                range: low...max(high, low + 1),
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


/// A horizontal line across its frame.
private struct AverageRule: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}
