import NoopCore
import SwiftUI

struct StrainDetail: View {
    let day: DaySummary
    let context: CoachTelemetryContext
    let historyDays: Int

    var body: some View {
        DetailSection(title: "Cible du jour") {
            // Without a recovery score, the day's target comes from an earlier one.
            if day.recovery?.score != nil {
                DetailRow(
                    name: String(localized: "Strain conseillé"),
                    value: String(localized: "\(VitalsMetric.strain.format(day.strainTarget.min)) à \(VitalsMetric.strain.format(day.strainTarget.max))"),
                    explanation: String(localized: "Calculé à partir de ta récupération du jour.")
                )
            } else {
                DetailNote("Pas de cible : il n'y a pas de score de récupération pour ce jour.")
            }
        }
        DetailSection(title: "Activités") {
            if day.workouts.isEmpty {
                DetailNote("Aucune séance enregistrée ce jour-là.")
            } else {
                DetailNote("Les zones vont de 0 (très léger) à 5 (maximal), selon ta fréquence cardiaque.")
                ForEach(day.workouts) { workout in
                    Divider().overlay(NoopTheme.border)
                    WorkoutSummary(workout: workout)
                }
            }
        }
        LoadVigilanceSection(context: context, historyDays: historyDays)
    }
}
