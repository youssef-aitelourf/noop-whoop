import NoopCore
import SwiftUI

struct EnergyView: View {
    let date: String

    @Environment(AppState.self) private var appState

    var body: some View {
        let energy = appState.energyBurned(on: date)
        let value = energy?.total ?? appState.tileValue(.calories, on: date)
        DetailPage(
            title: String(localized: "Calories dépensées"),
            date: date,
            // The unit is in the sentence: at the largest sizes, number and unit would not fit on one line.
            value: value.map(VitalsTile.calories.format) ?? "–",
            sentence: sentence(energy, hasValue: value != nil),
            color: NoopTheme.strainCyan,
            format: VitalsTile.calories.format,
            chartStartsAtZero: true,
            points: { appState.trend(for: .calories, days: $0, ending: date) }
        ) {
            if let energy {
                EnergyBreakdownSection(date: date, energy: energy)
            } else {
                EnergyMissingSection(date: date)
            }
            EnergySessionsSection(date: date, isMeasured: energy?.isEstimated == false)
        }
    }

    private func sentence(_ energy: EnergyBurned?, hasValue: Bool) -> String {
        guard let energy else {
            if !hasValue {
                return appState.missingReason(.calories, on: date)?.label ?? String(localized: "Pas de données")
            }
            return appState.showsExamples
                ? String(localized: "kcal. Donnée d'exemple")
                : String(localized: "kcal. Mesure incomplète")
        }
        guard energy.isEstimated else { return String(localized: "kcal, mesurées") }
        return date == LocalDay.today
            ? String(localized: "kcal, estimées. Le repos est compté jusqu'à maintenant.")
            : String(localized: "kcal, estimées")
    }
}
