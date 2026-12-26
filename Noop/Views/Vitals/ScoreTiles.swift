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
                .font(.body)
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

/// Recovery or sleep over the whole width, with the 7 days up to `date`.
struct WideScoreTile: View {
    let metric: VitalsMetric
    let date: String

    @Environment(AppState.self) private var appState

    var body: some View {
        let summary = ScoreSummary(metric, appState: appState, date: date)
        let nights = metric == .sleep ? LastNights(appState, ending: date) : nil
        let week = metric == .recovery ? appState.trend(for: .recovery, days: 7, ending: date) : []
        ScoreLink(metric: metric) {
            HStack(alignment: .bottom, spacing: NoopTheme.Space.m) {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                    CardHeader(title: metric.title, symbol: metric.symbol, tint: summary.tint)
                    TileFigure(figure: summary.figure, missing: summary.missing, size: .hero)
                    if let state = summary.state {
                        StateMark(state)
                            .font(.subheadline.weight(.semibold))
                    }
                    if let note = summary.note {
                        Text(verbatim: note)
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
                if let nights {
                    nights.bars(spacing: NoopTheme.Space.xxs)
                        .frame(maxWidth: 170)
                } else if week.contains(where: { $0.value != nil }) {
                    MiniBars(
                        values: week.map(\.value),
                        colors: week.map { $0.value.map { NoopTheme.recoveryColor(for: $0) } ?? NoopTheme.background },
                        maximum: 100,
                        labels: week.map { DayKey.format($0.date, .dateTime.weekday(.narrow)) },
                        height: 84
                    )
                    .frame(maxWidth: 170)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopTintedCard(summary.tint)
        }
        .accessibilityLabel(metric.title)
        .accessibilityValue([summary.spoken, nights?.spoken].compactMap { $0 }.joined(separator: ". "))
    }
}

/// A score on half a row.
struct ScoreTile: View {
    let metric: VitalsMetric

    @Environment(AppState.self) private var appState

    var body: some View {
        let summary = ScoreSummary(metric, appState: appState, date: appState.selectedDay.date)
        let nights = metric == .sleep ? LastNights(appState, ending: appState.selectedDay.date) : nil
        ScoreLink(metric: metric) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                CardHeader(title: metric.title, symbol: metric.symbol, tint: summary.tint)
                TileFigure(figure: summary.figure, missing: summary.missing)
                if let nights {
                    nights.bars(spacing: NoopTheme.Space.xxs)
                } else if let fraction = summary.fraction {
                    NotchBar(fraction: fraction, color: summary.tint.ink, target: summary.target)
                }
                if let note = summary.note {
                    Text(verbatim: note)
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .noopTintedCard(summary.tint)
        }
        .accessibilityLabel(metric.title)
        .accessibilityValue([summary.spoken, nights?.spoken].compactMap { $0 }.joined(separator: ". "))
    }
}

/// The time slept of the 7 nights up to a day.
private struct LastNights {
    let days: [(date: String, value: Double?)]
    let selected: String

    /// Nil when none of them is known.
    @MainActor
    init?(_ appState: AppState, ending date: String) {
        selected = date
        let minutes = appState.asleepMinutesByNight()
        days = TrendSeries.points(ending: selected, count: 7) { minutes[$0] }.map { ($0.date, $0.value) }
        if days.allSatisfy({ $0.value == nil }) { return nil }
    }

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
