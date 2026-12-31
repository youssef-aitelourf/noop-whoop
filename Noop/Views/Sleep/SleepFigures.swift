import NoopCore
import SwiftUI

/// What only a score knows: need and debt, efficiency, consistency.
struct SleepFigures: View {
    let score: WhoopSleepScore
    let debtMilli: Int
    let neededMilli: Int

    var body: some View {
        need
        efficiency
        if let percentage = score.sleepConsistencyPercentage {
            DetailSection(title: "Régularité", tint: NoopTheme.Tints.sleep) {
                DetailRow(
                    name: String(localized: "Régularité des horaires"),
                    value: VitalsMetric.sleep.format(percentage),
                    explanation: String(localized: "À quel point tes heures de coucher et de lever se ressemblent.")
                )
            }
        }
    }

    private var need: some View {
        // Orange once the debt passes an hour.
        DetailSection(
            title: "Dette et besoin",
            tint: SleepDebtAlert.isHigh(debtMilli: debtMilli) ? NoopTheme.Tints.recoveryMedium : NoopTheme.Tints.sleep
        ) {
            DetailRow(name: String(localized: "Besoin de sommeil"), value: time(neededMilli))
            Hairline()
            DetailRow(
                name: String(localized: "Dette de sommeil"),
                value: time(debtMilli),
                explanation: String(localized: "Le manque de sommeil accumulé, ajouté à ton besoin de cette nuit.")
            )
            Hairline()
            DetailNote("Le reste de ton besoin :")
            DetailRow(name: String(localized: "Base habituelle"), value: time(score.sleepNeeded.baselineMilli))
            Hairline()
            DetailRow(name: String(localized: "Effort récent"), value: time(score.sleepNeeded.needFromRecentStrainMilli))
            Hairline()
            DetailRow(name: String(localized: "Siestes"), value: time(score.sleepNeeded.needFromRecentNapMilli))
        }
    }

    private var efficiency: some View {
        DetailSection(title: "Efficacité", tint: NoopTheme.Tints.sleep) {
            DetailRow(
                name: String(localized: "Temps au lit passé à dormir"),
                value: VitalsMetric.sleep.format(score.sleepEfficiencyPercentage)
            )
            Hairline()
            DetailRow(name: String(localized: "Cycles de sommeil"), value: "\(score.stageSummary.sleepCycleCount)")
            Hairline()
            DetailRow(name: String(localized: "Réveils et agitations"), value: "\(score.stageSummary.disturbanceCount)")
        }
    }

    /// A nap lowers the need, so the amount can be negative.
    private func time(_ milli: Int) -> String {
        let text = NoopTheme.formatDuration(milli: abs(milli))
        return milli < 0 ? "−\(text)" : text
    }
}
