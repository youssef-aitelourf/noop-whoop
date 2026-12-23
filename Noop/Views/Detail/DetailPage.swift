import NoopCore
import SwiftUI

/// Order shared by every detail page: value of the day, sentence, period, chart, then the detail.
struct DetailPage<Detail: View>: View {
    let title: String
    let date: String
    let value: String
    var sentence: String?
    let color: Color
    let format: (Double) -> String
    var chartStartsAtZero = false
    let points: (Int) -> [TrendPoint]
    @ViewBuilder var detail: Detail

    @State private var days = 7
    @ScaledMetric(relativeTo: .largeTitle) private var valueSize = 48.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                header
                PeriodPicker(days: $days)
                TrendChart(points: points(days), color: color, label: title, format: format, startsAtZero: chartStartsAtZero)
                    .noopCard()
                detail
            }
            .padding(.horizontal, NoopTheme.Space.screen)
            .padding(.vertical, NoopTheme.Space.m)
        }
        .background(NoopTheme.background)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text(verbatim: DayKey.long(date))
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
            Text(verbatim: value)
                .font(.system(size: valueSize, weight: .semibold))
                .tracking(-1)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(NoopTheme.textPrimary)
            if let sentence {
                Text(verbatim: sentence)
                    .font(.body)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
