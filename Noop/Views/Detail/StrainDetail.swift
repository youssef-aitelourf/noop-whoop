import NoopCore
import SwiftUI

struct StrainDetail: View {
    let day: DaySummary
    let context: CoachTelemetryContext
    let historyDays: Int

    var body: some View {
        // Without a recovery score there is no target for the day.
        if day.recovery?.score != nil {
            DetailSection(title: "Cible du jour") {
                DetailRow(
                    name: String(localized: "Strain conseillé"),
                    value: day.strainTarget.rangeText,
                    explanation: String(localized: "Calculé à partir de ta récupération du jour.")
                )
            }
        }
        DetailSection(title: "Activités") {
            if day.workouts.isEmpty {
                DetailNote("Aucune séance enregistrée ce jour-là.")
            } else {
                DetailNote("Les zones vont de 0 (très léger) à 5 (maximal), selon ta fréquence cardiaque.")
                ForEach(day.workouts) { workout in
                    Hairline()
                    WorkoutSummary(workout: workout)
                }
            }
        }
        LoadVigilanceSection(context: context, historyDays: historyDays)
    }
}
