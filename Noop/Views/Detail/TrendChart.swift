import Accessibility
import Charts
import NoopCore
import SwiftUI

struct TrendChart: View {
    let points: [TrendPoint]
    let color: Color
    let label: String
    let format: (Double) -> String
    /// Totals such as calories always start at zero.
    var startsAtZero = false

    @ScaledMetric(relativeTo: .body) private var height = 200.0

    var body: some View {
        if values.isEmpty {
            EmptyStateView(symbol: "chart.bar", message: "Aucune donnée sur cette période.")
        } else {
            chart
                .accessibilityChartDescriptor(descriptor)
                .frame(height: height)
                // Larger axis labels would run into each other.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text("\(label), \(points.count) jours"))
        }
    }

    private var values: [Double] { points.compactMap(\.value) }

    /// Past days stay at 3:1 on the background and on a card, in light and dark.
    private static let pastOpacity = 0.8

    private var descriptor: TrendChartDescriptor {
        let average = values.reduce(0, +) / Double(max(1, values.count))
        let summary = String(localized: "Plus bas \(format(values.min() ?? 0)), plus haut \(format(values.max() ?? 0)), moyenne \(format(average)), dernière valeur \(format(values.last ?? 0)).")
        let days = points.compactMap { point in
            point.value.map { TrendChartDescriptor.Day(name: DayKey.long(point.date), value: $0, text: format($0)) }
        }
        return TrendChartDescriptor(title: label, summary: summary, days: days)
    }

    // Bars start at zero, so they flatten values that all sit within 10 % of the highest one
    // (weight, temperature, oxygen): those get a line and points on a tight scale instead.
    private var usesLine: Bool {
        guard !startsAtZero, let low = values.min(), let high = values.max() else { return false }
        return low > high * 0.9
    }

    private var domain: ClosedRange<Double> {
        let low = values.min() ?? 0
        let high = values.max() ?? 0
        guard usesLine else { return 0...max(high * 1.1, 1) }
        let margin = max((high - low) * 0.2, high * 0.01)
        return (low - margin)...(high + margin)
    }

    private var chart: some View {
        Chart {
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
                        // The last day stands out by more than the strength of its bar.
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
                        Text(verbatim: format(value))
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.textMuted)
                    }
                }
            }
        }
    }

    @ChartContentBuilder private var barMarks: some ChartContent {
        ForEach(points) { point in
            if let value = point.value {
                BarMark(x: .value("Jour", point.date), y: .value(label, value))
                    .foregroundStyle(color(of: point))
                    .cornerRadius(6)
                    .accessibilityLabel(DayKey.long(point.date))
                    .accessibilityValue(format(value))
            }
        }
    }

    // One series per run of consecutive days, so the line never crosses a day without data.
    @ChartContentBuilder private var lineMarks: some ChartContent {
        ForEach(Array(runs.enumerated()), id: \.offset) { index, run in
            ForEach(run) { point in
                if let value = point.value {
                    LineMark(
                        x: .value("Jour", point.date),
                        y: .value(label, value),
                        series: .value("Série", index)
                    )
                    .foregroundStyle(color.opacity(Self.pastOpacity))
                    .accessibilityHidden(true)
                    PointMark(x: .value("Jour", point.date), y: .value(label, value))
                        .foregroundStyle(color(of: point))
                        .symbolSize(point.date == points.last?.date ? 90 : 36)
                        .accessibilityLabel(DayKey.long(point.date))
                        .accessibilityValue(format(value))
                }
            }
        }
    }

    private var runs: [[TrendPoint]] {
        points.split { $0.value == nil }.map(Array.init)
    }

    private func color(of point: TrendPoint) -> Color {
        point.date == points.last?.date ? color : color.opacity(Self.pastOpacity)
    }

    /// Counted back from the displayed day, so it always has a label.
    private var labelledDates: Set<String> {
        let step = points.count <= 7 ? 1 : (points.count <= 14 ? 3 : 7)
        return Set(points.reversed().enumerated().filter { $0.offset % step == 0 }.map(\.element.date))
    }

    private func axisLabel(_ date: String) -> String {
        points.count <= 7
            ? DayKey.format(date, .dateTime.weekday(.abbreviated))
            : DayKey.format(date, .dateTime.day().month(.abbreviated))
    }
}

/// What VoiceOver says and plays for a `TrendChart`.
private struct TrendChartDescriptor: AXChartDescriptorRepresentable {
    struct Day {
        let name: String
        let value: Double
        let text: String
    }

    let title: String
    let summary: String
    let days: [Day]

    func makeChartDescriptor() -> AXChartDescriptor {
        let low = days.map(\.value).min() ?? 0
        let high = days.map(\.value).max() ?? 0
        let names = Dictionary(days.map { ($0.value, $0.text) }, uniquingKeysWith: { first, _ in first })
        return AXChartDescriptor(
            title: title,
            summary: summary,
            xAxis: AXCategoricalDataAxisDescriptor(
                title: String(localized: "Jour"), categoryOrder: days.map(\.name)
            ),
            yAxis: AXNumericDataAxisDescriptor(
                title: title, range: low...max(high, low + 1), gridlinePositions: []
            ) { value in
                names[value] ?? value.appFormatted(decimals: 1)
            },
            series: [AXDataSeriesDescriptor(
                name: title,
                isContinuous: false,
                dataPoints: days.map { AXDataPoint(x: $0.name, y: $0.value) }
            )]
        )
    }
}

struct PeriodPicker: View {
    @Binding var days: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: NoopTheme.Space.xxs) {
            ForEach([7, 14, 30], id: \.self) { option in
                Button {
                    withAnimation(reduceMotion ? nil : .snappy) { days = option }
                } label: {
                    Text("\(option) jours")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(option == days ? NoopTheme.textPrimary : NoopTheme.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(option == days ? NoopTheme.cardElevated : .clear, in: Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(option == days ? .isSelected : [])
                .accessibilityShowsLargeContentViewer {
                    Text("\(option) jours")
                }
            }
        }
        .padding(NoopTheme.Space.xxs)
        .background(NoopTheme.card, in: Capsule())
        .noopContrastOutline(Capsule())
        // Three choices side by side: larger labels would not fit.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .noopFeedback(.selection, trigger: days)
    }
}
