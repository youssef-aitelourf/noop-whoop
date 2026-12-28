import NoopCore
import SwiftUI

/// The page of the recovery or of the strain.
struct MetricDetailView: View {
    let metric: VitalsMetric

    @Environment(AppState.self) private var appState

    private var day: DaySummary { appState.selectedDay }

    var body: some View {
        let summary = ScoreSummary(metric, appState: appState, date: day.date)
        DetailPage(
            title: metric.title,
            date: day.date,
            figure: summary.figure,
            missing: summary.missing,
            state: summary.state,
            sentence: sentence,
            series: .score(metric, days: appState.snapshot.days) { appState.scoreHistory(metric) }
        ) {
            switch metric {
            case .recovery: RecoveryDetail(date: day.date)
            case .strain: StrainDetail(day: day, context: appState.telemetryContext, historyDays: historyDays)
            // The sleep is a tab of its own.
            case .sleep: EmptyView()
            }
        }
        .onAppear {
            if metric == .strain || metric == .recovery {
                appState.refreshIntraday24h()
            }
        }
    }

    /// Days of history up to the displayed one.
    private var historyDays: Int {
        appState.snapshot.days.count { $0.date <= day.date }
    }

    private var sentence: String? {
        switch VitalsReader.reading(metric, in: day) {
        case .pending: String(localized: "Le score de ce jour n'est pas encore calculé.")
        case .missing: String(localized: "Aucun score pour ce jour.")
        case .value(let value):
            switch metric {
            case .recovery: recoverySentence
            case .strain: strainSentence(value)
            case .sleep: nil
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
}
