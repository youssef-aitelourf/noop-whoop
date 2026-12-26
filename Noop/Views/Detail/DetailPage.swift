import NoopCore
import SwiftUI

/// Order shared by every detail page: value of the day, state, sentence, the period, then the detail.
struct DetailPage<Detail: View>: View {
    let title: String
    let date: String
    var figure: Figure?
    var missing: String?
    var state: VitalsState?
    var sentence: String?
    let series: TrendSeriesStyle
    /// Under the average of a period of weeks or months, when its figure needs its unit.
    var averageNote: String?
    /// Given by a page that follows the selected day. The others start on `date` and keep their own.
    var browse: Binding<TrendBrowse>?
    @ViewBuilder var detail: Detail

    @Environment(AppState.self) private var appState
    @State private var ownBrowse: TrendBrowse?

    private var browsing: Binding<TrendBrowse> {
        browse ?? Binding(
            get: { ownBrowse ?? TrendBrowse(opening: date, today: LocalDay.today) },
            set: { ownBrowse = $0 }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                if browsing.wrappedValue.period.grouping == .day {
                    header
                } else {
                    PeriodHeader(series: series, browse: browsing.wrappedValue, note: averageNote)
                }
                TrendSection(series: series, date: date, missing: missing, browse: browsing)
                // The detail of a day gives way to the summary of a bar.
                if browsing.wrappedValue.period.grouping == .day {
                    detail
                }
            }
            .padding(.horizontal, NoopTheme.Space.screen)
            .padding(.vertical, NoopTheme.Space.m)
        }
        .refreshable { await appState.refreshAll() }
        .background(NoopTheme.background)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text(verbatim: DayKey.long(date))
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .lastTextBaseline) {
                    value
                    Spacer(minLength: NoopTheme.Space.s)
                    mark
                }
                VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                    value
                    mark
                }
            }
            if let sentence {
                Text(verbatim: sentence)
                    .font(.body)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var value: some View {
        if let figure {
            HeroFigure(text: figure.number, unit: figure.unit)
        } else if let missing {
            Text(verbatim: missing)
                .font(.title2.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
        }
    }

    @ViewBuilder
    private var mark: some View {
        if let state {
            StateMark(state)
                .font(.title3.weight(.semibold))
        }
    }
}
