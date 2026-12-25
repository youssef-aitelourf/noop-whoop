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
    /// See `TrendChart`.
    var selection: Binding<String>?
    @ViewBuilder var detail: Detail

    @Environment(AppState.self) private var appState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                header
                TrendSection(series: series, date: date, missing: missing, selection: selection)
                detail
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
