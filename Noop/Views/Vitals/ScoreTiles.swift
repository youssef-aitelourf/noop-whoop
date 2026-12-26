import NoopCore
import SwiftUI

/// The figure of a tile, or why there is none.
struct TileFigure: View {
    let figure: Figure?
    let missing: String?
    var size: HeroFigure.Size = .tile

    var body: some View {
        if let figure {
            HeroFigure(text: figure.number, unit: figure.unit, size: size)
        } else {
            Text(verbatim: missing ?? "")
                .font(size == .tile ? .subheadline : .body)
                .foregroundStyle(NoopTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The page of a score. The sleep has a tab of its own.
struct ScoreLink<Label: View>: View {
    let metric: VitalsMetric
    @ViewBuilder var label: Label

    @Environment(AppState.self) private var appState

    var body: some View {
        Group {
            if metric == .sleep {
                Button {
                    appState.selectedTab = .sleep
                } label: {
                    label
                }
            } else {
                NavigationLink {
                    MetricDetailView(metric: metric)
                } label: {
                    label
                }
            }
        }
        .buttonStyle(.pressable)
    }
}

/// A score over the whole row: its state, the 7 days up to `date` and their average.
struct LargeScoreTile: View {
    let metric: VitalsMetric
    let date: String

    @Environment(AppState.self) private var appState

    var body: some View {
        let summary = ScoreSummary(metric, appState: appState, date: date)
        let content = HomeCardContent(HomeCard(metric), .large, date, appState)
        let average = content.averageText(metric.dayText)
        ScoreLink(metric: metric) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                CardHeader(title: metric.title, symbol: metric.symbol, tint: summary.tint)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .lastTextBaseline, spacing: NoopTheme.Space.m) {
                        TileFigure(figure: summary.figure, missing: summary.missing, size: .hero)
                        Spacer(minLength: 0)
                        detail(summary, alignment: .trailing)
                    }
                    VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                        TileFigure(figure: summary.figure, missing: summary.missing, size: .hero)
                        detail(summary, alignment: .leading)
                    }
                }
                if content.hasDays {
                    ScoreBars(content: content)
                }
                if let average {
                    CardNote(average)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopTintedCard(summary.tint)
        }
        .accessibilityLabel(metric.title)
        .accessibilityValue(
            [summary.spoken, content.spokenDays(metric.dayText), average].compactMap { $0 }.joined(separator: ". ")
        )
    }

    private func detail(_ summary: ScoreSummary, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: NoopTheme.Space.xxs) {
            if let state = summary.state {
                StateMark(state)
                    .font(.subheadline.weight(.semibold))
            }
            if let note = summary.note {
                CardNote(note)
            }
        }
    }
}

/// A score on half a row: the figure, then 3 days, or the state and the bar of a recovery.
struct ScoreTile: View {
    let metric: VitalsMetric

    @Environment(AppState.self) private var appState

    var body: some View {
        let date = appState.selectedDay.date
        let summary = ScoreSummary(metric, appState: appState, date: date)
        let content = HomeCardContent(HomeCard(metric), .small, date, appState)
        // Only the recovery says its state: the strain and the night have their figure.
        let state = metric == .recovery ? summary.state : nil
        ScoreLink(metric: metric) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                CardHeader(title: metric.title, symbol: metric.symbol, tint: summary.tint)
                TileFigure(figure: summary.figure, missing: summary.missing)
                if let state {
                    StateMark(state)
                        .font(.footnote.weight(.semibold))
                    if let fraction = summary.fraction {
                        NotchBar(fraction: fraction, color: summary.tint.ink)
                    }
                } else if content.hasDays {
                    ScoreBars(content: content)
                        .smallChart(.small)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .noopSmallCard(summary.tint)
        }
        .accessibilityLabel(metric.title)
        .accessibilityValue(
            [summary.figure?.text ?? summary.missing, state?.word, state == nil ? content.spokenDays(metric.dayText) : nil]
                .compactMap { $0 }.joined(separator: ". ")
        )
    }
}

/// The days of a score: recovery in the colors of its zones, strain over 21, sleep in time slept.
private struct ScoreBars: View {
    let content: HomeCardContent

    var body: some View {
        DayBars(
            days: content.days, selected: content.date, color: color,
            valueColor: content.card == .recovery ? { NoopTheme.recoveryColor(for: $0) } : nil,
            maximum: maximum, spacing: content.size == .large ? NoopTheme.Space.xs : NoopTheme.Space.xxs,
            minHeight: content.size == .large ? 56 : 18
        )
    }

    private var color: Color {
        switch content.card {
        case .recovery: NoopTheme.recoveryGreen
        case .strain: NoopTheme.Tints.activity.ink
        default: NoopTheme.Tints.sleep.ink
        }
    }

    private var maximum: Double? {
        switch content.card {
        case .recovery: 100
        case .strain: 21
        default: nil
        }
    }
}

extension VitalsMetric {
    /// One day of the chart: the sleep is charted in time slept, the others in their score.
    func dayText(_ value: Double) -> String {
        self == .sleep ? NoopTheme.formatDuration(milli: Int(value * 60_000)) : format(value)
    }
}

/// The time slept of the 7 nights up to a day.
private struct LastNights {
    let days: [TrendPoint]
    let selected: String

    /// Nil when none of them is known.
    @MainActor
    init?(_ appState: AppState, ending date: String) {
        selected = date
        days = appState.cardDays(.sleep, count: HomeCardSize.large.days, ending: date)
        if days.allSatisfy({ $0.value == nil }) { return nil }
    }

    @MainActor
    func bars(spacing: CGFloat) -> DayBars {
        DayBars(days: days, selected: selected, color: VitalsMetric.sleep.tint, spacing: spacing)
    }

    var spoken: String {
        let nights = days.compactMap { day in
            day.value.map {
                "\(DayKey.format(day.date, .dateTime.weekday(.wide))) \(NoopTheme.formatDuration(milli: Int($0 * 60_000)))"
            }
        }.joined(separator: ", ")
        return String(localized: "7 dernières nuits : \(nights)")
    }
}

/// One score, large and stacked: very large text and the simplified home.
struct ScoreCard: View {
    let metric: VitalsMetric

    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let summary = ScoreSummary(metric, appState: appState, date: appState.selectedDay.date)
        // Like the week of the sessions card, the nights give way to very large text.
        let date = appState.selectedDay.date
        let nights = metric == .sleep && !dynamicTypeSize.isAccessibilitySize ? LastNights(appState, ending: date) : nil
        ScoreLink(metric: metric) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                CardHeader(title: metric.title, symbol: metric.symbol, tint: summary.tint, font: .title2)
                TileFigure(figure: summary.figure, missing: summary.missing, size: .hero)
                if let state = summary.state {
                    StateMark(state)
                        .font(.title2.weight(.semibold))
                }
                if let nights {
                    nights.bars(spacing: NoopTheme.Space.xs)
                } else if let fraction = summary.fraction {
                    NotchBar(fraction: fraction, color: summary.tint.ink, mark: weekAverage, target: summary.target)
                }
                if let note = summary.note {
                    Text(verbatim: note)
                        .font(.body)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopTintedCard(summary.tint)
        }
        .accessibilityLabel(metric.title)
        .accessibilityValue([summary.spoken, nights?.spoken].compactMap { $0 }.joined(separator: ". "))
    }

    /// The mark on the recovery bar.
    private var weekAverage: Double? {
        guard metric == .recovery else { return nil }
        return PeriodStats(appState.trend(for: metric, days: 7)).map { VitalsReader.fraction(metric, value: $0.average) }
    }
}

/// Stands for what only the strap measures, while there is no WHOOP data.
struct StrapTile: View {
    var title: LocalizedStringKey = "Récupération et strain, avec le bracelet"

    @State private var showStrap = false

    var body: some View {
        Button {
            showStrap = true
        } label: {
            HStack(spacing: NoopTheme.Space.s) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NoopTheme.textSecondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(NoopTheme.textMuted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44, maxHeight: .infinity)
            .noopCard()
        }
        .buttonStyle(.pressable)
        .accessibilityHint("Ouvre la page du bracelet")
        .sheet(isPresented: $showStrap) {
            StrapConnectionSheet()
                .statusToast()
        }
    }
}
