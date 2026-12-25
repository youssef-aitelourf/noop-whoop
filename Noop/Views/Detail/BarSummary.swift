import NoopCore
import SwiftUI

/// In place of the detail of a day, when the selected bar stands for a week or a month.
struct BarSummary: View {
    let window: TrendWindow
    let key: String
    /// For sums, what they are made of. The plain total when nil.
    var total: String?
    let showDays: () -> Void

    var body: some View {
        if let bar = window.bar(key) {
            let series = window.series
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                Text(verbatim: window.grouping.name(key))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                DetailRow(name: name, value: total ?? series.text(bar.value))
                Hairline()
                DetailRow(
                    name: series.summed
                        ? String(localized: "Jours avec une séance")
                        : String(localized: "Jours mesurés"),
                    value: bar.measuredDays.formatted(.number.locale(AppLocale.current))
                )
                Button("Voir jour par jour", action: showDays)
                    .buttonStyle(.noopSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopCard()
        }
    }

    private var name: String {
        if window.series.summed { return String(localized: "Total") }
        return window.series.averagesPerDay ? String(localized: "Moyenne par jour") : String(localized: "Moyenne")
    }
}
