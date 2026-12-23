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
                .frame(height: height)
                // Larger axis labels would run into each other.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text("\(label), \(points.count) jours"))
        }
    }

    private var values: [Double] { points.compactMap(\.value) }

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
                        Text(verbatim: axisLabel(date))
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.textMuted)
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
                    .foregroundStyle(color.opacity(0.55))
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
        point.date == points.last?.date ? color : color.opacity(0.55)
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
            }
        }
        .padding(NoopTheme.Space.xxs)
        .background(NoopTheme.card, in: Capsule())
        // Three choices side by side: larger labels would not fit.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .sensoryFeedback(.selection, trigger: days)
    }
}
