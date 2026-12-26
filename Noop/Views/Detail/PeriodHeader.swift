import NoopCore
import SwiftUI

/// Over weeks or months, a single day would contradict the chart: the average of the period instead.
struct PeriodHeader: View {
    let series: TrendSeriesStyle
    let browse: TrendBrowse
    /// Under the average, when its figure needs its unit.
    var note: String?

    var body: some View {
        let average = TrendWindow(browse, series: series, history: series.history()).average
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text(verbatim: DayKey.range(browse.span))
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
            if let average {
                HeroFigure(text: series.format(average))
                Text(verbatim: note ?? String(localized: "en moyenne"))
                    .font(.body)
                    .foregroundStyle(NoopTheme.textSecondary)
            } else {
                Text("Aucune donnée sur cette période.")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
