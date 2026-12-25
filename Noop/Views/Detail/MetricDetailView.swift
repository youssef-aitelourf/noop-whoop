import NoopCore
import SwiftUI

struct MetricDetailView: View {
    let metric: VitalsMetric

    @Environment(AppState.self) private var appState
    @State private var browsed: TrendBrowse?

    private var opening: String { appState.selectedDay.date }

    private var browse: Binding<TrendBrowse> {
        Binding(
            get: { browsed ?? TrendBrowse(opening: opening, today: LocalDay.today) },
            set: { browsed = $0 }
        )
    }

    /// The sleep page follows the night touched; the others stay on the day of Vitals.
    private var day: DaySummary {
        let shown = browse.wrappedValue
        return appState.daySummary(on: metric == .sleep && shown.period.grouping == .day ? shown.selected : opening)
    }

    var body: some View {
        let summary = ScoreSummary(metric, appState: appState, date: day.date)
        DetailPage(
            title: metric.title,
            date: day.date,
            figure: figure(summary),
            missing: summary.missing,
            state: summary.state,
            sentence: sentence,
            series: series,
            browse: browse
        ) {
            switch metric {
            case .recovery: RecoveryDetail(date: day.date)
            case .strain: StrainDetail(day: day, context: appState.telemetryContext, historyDays: historyDays)
            case .sleep: SleepDetail(day: day)
            }
        }
    }

    /// The chart of the sleep is in share of the need: so is the figure above it, when there is a score.
    private func figure(_ summary: ScoreSummary) -> Figure? {
        guard metric == .sleep, case .value(let percent) = VitalsReader.reading(metric, in: day) else {
            return summary.figure
        }
        return Figure(number: percent.appFormatted(decimals: 0), unit: "%")
    }

    /// Days of history up to the displayed one.
    private var historyDays: Int {
        appState.snapshot.days.count { $0.date <= day.date }
    }

    private var series: TrendSeriesStyle {
        // Without any sleep score, the chart shows the time slept.
        if metric == .sleep && appState.trend(for: .sleep, days: 30, ending: opening).allSatisfy({ $0.value == nil }) {
            return asleepSeries
        }
        var series = TrendSeriesStyle.score(metric, days: appState.snapshot.days) { appState.scoreHistory(metric) }
        // Every night can be touched, to see what is known of it.
        series.keepsEmptyDays = metric == .sleep
        return series
    }

    private var asleepSeries: TrendSeriesStyle {
        TrendSeriesStyle(
            title: String(localized: "Temps dormi"),
            color: metric.tint,
            format: { NoopTheme.formatDuration(milli: Int($0 * 60_000)) },
            startsAtZero: true,
            keepsEmptyDays: true,
            history: { TrendHistory(appState.asleepMinutesByNight()) }
        )
    }

    private var sentence: String? {
        switch VitalsReader.reading(metric, in: day) {
        case .pending: String(localized: "Le score de ce jour n'est pas encore calculé.")
        case .missing: metric == .sleep ? nil : String(localized: "Aucun score pour ce jour.")
        case .value(let value):
            switch metric {
            case .recovery: recoverySentence
            case .strain: strainSentence(value)
            case .sleep: sleepSentence
            }
        }
    }

    private var recoverySentence: String {
        if day.recovery?.score?.userCalibrating == true {
            return String(localized: "Le bracelet apprend encore à te connaître : ce score peut beaucoup bouger.")
        }
        return switch day.recoveryZone {
        case .green: String(localized: "Ton corps a bien récupéré : tu peux y aller fort.")
        case .yellow: String(localized: "Récupération moyenne : dose ton effort.")
        case .red: String(localized: "Récupération basse : privilégie le repos.")
        }
    }

    private func strainSentence(_ strain: Double) -> String {
        guard day.recovery?.score != nil else {
            return String(localized: "Ton effort cumulé de la journée, sur 21.")
        }
        let isToday = day.date == appState.snapshot.latestDay.date
        return if strain < day.strainTarget.min {
            isToday
                ? String(localized: "Tu es sous la cible du jour : il te reste de la marge.")
                : String(localized: "Ton effort est resté sous la cible de ce jour.")
        } else if strain > day.strainTarget.max {
            isToday
                ? String(localized: "Tu as dépassé la cible du jour : pense à récupérer.")
                : String(localized: "Ton effort a dépassé la cible de ce jour.")
        } else {
            String(localized: "Ton effort est dans la cible du jour.")
        }
    }

    private var sleepSentence: String {
        guard day.sleepNeededMilli > 0 else {
            return String(localized: "La part de ton besoin de sommeil que tu as couverte.")
        }
        let slept = NoopTheme.formatDuration(milli: day.sleepDurationMilli)
        let needed = NoopTheme.formatDuration(milli: day.sleepNeededMilli)
        return String(localized: "Tu as dormi \(slept) sur les \(needed) dont tu avais besoin.")
    }
}
