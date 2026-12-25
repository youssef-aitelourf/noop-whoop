import NoopCore
import SwiftUI

/// Name of a tile with its symbol.
struct TileName: View {
    let title: String
    let symbol: String
    let color: Color

    @Environment(AccessibilityOptions.self) private var options

    var body: some View {
        HStack(spacing: NoopTheme.Space.xs) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(verbatim: title)
                .foregroundStyle(NoopTheme.textPrimary)
        }
        .font(.subheadline.weight(options.figureStyle.labelWeight))
    }
}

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

/// Recovery over the whole width, outlined in the color of its state, with the last 7 days.
struct RecoveryTile: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let summary = ScoreSummary(.recovery, appState: appState, date: appState.selectedDay.date)
        let week = appState.trend(for: .recovery, days: 7)
        NavigationLink {
            MetricDetailView(metric: .recovery)
        } label: {
            HStack(alignment: .bottom, spacing: NoopTheme.Space.m) {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                    TileName(title: summary.metric.title, symbol: summary.metric.symbol, color: summary.color)
                    TileFigure(figure: summary.figure, missing: summary.missing, size: .hero)
                    if let state = summary.state {
                        StateMark(state)
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
                if week.contains(where: { $0.value != nil }) {
                    MiniBars(
                        values: week.map(\.value),
                        colors: week.map { $0.value.map { NoopTheme.recoveryColor(for: $0) } ?? NoopTheme.track },
                        maximum: 100,
                        labels: week.map { DayKey.format($0.date, .dateTime.weekday(.narrow)) },
                        height: 84
                    )
                    .frame(maxWidth: 170)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopTile(outline: summary.state?.color, padding: NoopTheme.Space.screen)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(summary.metric.title)
        .accessibilityValue(summary.spoken)
    }
}

/// Strain or sleep, half width.
struct ScoreTile: View {
    let metric: VitalsMetric

    @Environment(AppState.self) private var appState

    var body: some View {
        let summary = ScoreSummary(metric, appState: appState, date: appState.selectedDay.date)
        let nights = metric == .sleep ? LastNights(appState) : nil
        NavigationLink {
            MetricDetailView(metric: metric)
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                TileName(title: metric.title, symbol: metric.symbol, color: summary.color)
                TileFigure(figure: summary.figure, missing: summary.missing)
                if let nights {
                    nights.bars(spacing: NoopTheme.Space.xxs)
                } else if let fraction = summary.fraction {
                    NotchBar(fraction: fraction, color: summary.color, target: summary.target)
                }
                if let note = summary.note {
                    Text(verbatim: note)
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .noopTile()
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(metric.title)
        .accessibilityValue([summary.spoken, nights?.spoken].compactMap { $0 }.joined(separator: ". "))
    }
}

/// The time slept of the 7 nights up to the day of Vitals.
private struct LastNights {
    let days: [(date: String, value: Double?)]
    let selected: String

    /// Nil when none of them is known.
    @MainActor
    init?(_ appState: AppState) {
        selected = appState.selectedDay.date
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
        let nights = metric == .sleep && !dynamicTypeSize.isAccessibilitySize ? LastNights(appState) : nil
        NavigationLink {
            MetricDetailView(metric: metric)
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                Text(verbatim: metric.title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(NoopTheme.textSecondary)
                    // One long word: smaller rather than cut.
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                TileFigure(figure: summary.figure, missing: summary.missing, size: .hero)
                if let state = summary.state {
                    StateMark(state)
                        .font(.title2.weight(.semibold))
                }
                if let nights {
                    nights.bars(spacing: NoopTheme.Space.xs)
                } else if let fraction = summary.fraction {
                    NotchBar(fraction: fraction, color: summary.color, mark: weekAverage, target: summary.target)
                }
                if let note = summary.note {
                    Text(verbatim: note)
                        .font(.body)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopTile(outline: metric == .recovery ? summary.state?.color : nil, padding: NoopTheme.Space.screen)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(metric.title)
        .accessibilityValue([summary.spoken, nights?.spoken].compactMap { $0 }.joined(separator: ". "))
    }

    /// The mark on the recovery bar.
    private var weekAverage: Double? {
        guard metric == .recovery else { return nil }
        return PeriodStats(appState.trend(for: metric, days: 7)).map { VitalsReader.fraction(metric, value: $0.average) }
    }
}

/// Stands for recovery and strain while there is no WHOOP data.
struct StrapTile: View {
    @State private var showStrap = false

    var body: some View {
        Button {
            showStrap = true
        } label: {
            HStack(spacing: NoopTheme.Space.s) {
                Text("Récupération et strain, avec le bracelet")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NoopTheme.textSecondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(NoopTheme.textMuted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .noopTile()
        }
        .buttonStyle(.pressable)
        .accessibilityHint("Ouvre la page du bracelet")
        .sheet(isPresented: $showStrap) {
            StrapConnectionSheet()
                .statusToast()
        }
    }
}
