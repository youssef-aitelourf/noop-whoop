import NoopCore
import SwiftUI

struct EnergyView: View {
    /// The day the page was opened for: the chart starts on the period ending on it.
    private let opening: String

    @Environment(AppState.self) private var appState
    /// The period of the chart and the day touched in it, shown by the whole page. Vitals keeps its own.
    @State private var browse: TrendBrowse

    init(date: String) {
        opening = date
        _browse = State(initialValue: TrendBrowse(opening: date, today: LocalDay.today))
    }

    var body: some View {
        // With bars of weeks, the top of the page stays on the day it was opened for.
        let date = browse.period.grouping == .day ? browse.selected : opening
        // The day the page was opened for reads as its tile on Vitals; the others as their bar.
        let energy = date == opening ? appState.energyBurned(on: date) : appState.chartEnergy(on: date)
        // Without any estimate, the strap's or the example's own figure.
        let value = energy?.total
            ?? (appState.energyBurned(on: date) == nil ? appState.tileValue(.calories, on: date) : nil)
        DetailPage(
            title: String(localized: "Calories dépensées"),
            date: date,
            // The unit is in the sentence: at the largest sizes, number and unit would not fit on one line.
            figure: value.map(VitalsTile.calories.figure),
            missing: value == nil
                ? appState.missingReason(.calories, on: date)?.label ?? String(localized: "Pas de données")
                : nil,
            sentence: value == nil ? nil : sentence(energy, on: date),
            series: TrendSeriesStyle(
                title: String(localized: "Calories dépensées"),
                color: NoopTheme.strainCyan,
                format: VitalsTile.calories.format,
                startsAtZero: true,
                unfinishedDay: LocalDay.today,
                averagesPerDay: true,
                keepsEmptyDays: true,
                history: { appState.tileHistory(.calories, shown: opening) }
            ),
            browse: $browse
        ) {
            if let energy {
                EnergyBreakdownSection(date: date, energy: energy)
            } else {
                EnergyMissingSection(date: date)
            }
            EnergySessionsSection(date: date, isMeasured: energy?.isEstimated == false)
        }
    }

    private func sentence(_ energy: EnergyBurned?, on date: String) -> String {
        guard let energy else {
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
