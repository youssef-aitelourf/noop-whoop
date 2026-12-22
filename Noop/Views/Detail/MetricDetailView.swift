import NoopCore
import SwiftUI

struct MetricDetailView: View {
    let metric: VitalsMetric

    @Environment(AppState.self) private var appState

    private var day: DaySummary { appState.selectedDay }
    private var reading: MetricReading { VitalsReader.reading(metric, in: day) }

    var body: some View {
        DetailPage(
            title: metric.title,
            date: day.date,
            value: valueText,
            sentence: sentence,
            color: color,
            format: metric.format,
            points: { appState.trend(for: metric, days: $0) }
        ) {
            switch metric {
            case .recovery: RecoveryDetail(day: day, baselines: appState.snapshot.baselines)
            case .strain: StrainDetail(day: day, context: appState.telemetryContext, historyDays: historyDays)
            case .sleep: SleepDetail(day: day)
            }
        }
    }

    /// Days of history up to the displayed one.
    private var historyDays: Int {
        appState.snapshot.days.count { $0.date <= day.date }
    }

    private var valueText: String {
        switch reading {
        case .value(let value): metric.format(value)
        case .pending: String(localized: "En attente")
        case .missing: String(localized: "Pas de données")
        }
    }

    // Without a recovery score, the day's zone is the last known one: do not colour with it.
    private var color: Color {
        metric == .recovery && day.recovery?.score == nil ? NoopTheme.textSecondary : metric.color(for: day)
    }

    private var sentence: String {
        switch reading {
        case .pending: String(localized: "Le score de ce jour n'est pas encore calculé.")
        case .missing: String(localized: "Aucun score pour ce jour.")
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
