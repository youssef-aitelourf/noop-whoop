import NoopCore
import SwiftUI

struct MetricDetailView: View {
    let metric: VitalsMetric

    @Environment(AppState.self) private var appState

    private var day: DaySummary { appState.selectedDay }

    var body: some View {
        let summary = ScoreSummary(metric, appState: appState, date: day.date)
        DetailPage(
            title: metric.title,
            date: day.date,
            figure: figure(summary),
            missing: summary.missing,
            state: summary.state,
            sentence: sentence,
            series: series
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
        if metric == .sleep && appState.trend(for: .sleep, days: 30).allSatisfy({ $0.value == nil }) {
            return asleepSeries
        }
        let daysByDate = Dictionary(appState.snapshot.days.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        return TrendSeriesStyle(
            title: metric.title,
            color: metric.tint,
            format: metric.format,
            barText: { $0.appFormatted(decimals: metric == .strain ? 1 : 0) },
            startsAtZero: true,
            state: { point in
                guard let value = point.value else { return nil }
                switch metric {
                case .recovery: return .recovery(NoopAnalyticsEngine.recoveryZone(for: value))
                case .sleep: return .sleep(percent: value)
                case .strain:
                    guard let past = daysByDate[point.date], past.recovery?.score != nil else { return nil }
                    return .strain(value, target: past.strainTarget)
                }
            },
            barColor: metric == .recovery
                ? { point in point.value.map { NoopTheme.recoveryColor(for: $0) } ?? metric.tint }
                : nil,
            points: { appState.trend(for: metric, days: $0) }
        )
    }

    private var asleepSeries: TrendSeriesStyle {
        TrendSeriesStyle(
            title: String(localized: "Temps dormi"),
            color: metric.tint,
            format: { NoopTheme.formatDuration(milli: Int($0 * 60_000)) },
            startsAtZero: true,
            points: { days in
                TrendSeries.points(ending: day.date, count: days) { appState.asleepMinutes(on: $0) }
            }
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
