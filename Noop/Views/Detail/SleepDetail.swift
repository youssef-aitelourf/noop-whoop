import NoopCore
import SwiftUI

struct SleepDetail: View {
    let day: DaySummary

    @Environment(AppState.self) private var appState

    var body: some View {
        if let score = day.sleep?.score {
            duration
            stages(score.stageSummary)
            efficiency(score.sleepEfficiencyPercentage)
            need(score.sleepNeeded)
        } else if let phone = appState.phoneDay(on: day.date), phone.asleepMinutes != nil {
            phoneNight(phone)
        } else if day.sleep != nil {
            DetailSection(title: "La nuit") {
                DetailNote("Aucune nuit analysée pour ce jour.")
            }
        } else {
            noNight
        }
    }

    /// Apple does not say whether reading was refused: only what the settings of Noop know is claimed.
    private var noNight: some View {
        DetailSection(title: "La nuit") {
            DetailNote("Pas de données de sommeil")
            if !appState.showsExamples {
                if appState.healthKit.isEnabled && appState.healthKit.readsVitals {
                    DetailNote("Une montre, l'iPhone ou une autre app doit enregistrer ton sommeil dans Apple Santé.")
                } else {
                    NavigationLink("Régler Apple Santé") {
                        HealthKitSettingsView()
                    }
                    .buttonStyle(.noopSecondary)
                }
            }
        }
    }

    /// Apple Health gives durations, without a score or a need.
    private func phoneNight(_ phone: PhoneHealthDay) -> some View {
        let rows: [(name: String, minutes: Double?)] = [
            (String(localized: "Temps dormi"), phone.asleepMinutes),
            (String(localized: "Profond"), phone.deepMinutes),
            (String(localized: "Paradoxal (rêves)"), phone.remMinutes),
            (String(localized: "Léger"), phone.coreMinutes),
            (String(localized: "Éveillé"), phone.awakeMinutes),
        ]
        return DetailSection(title: "La nuit") {
            ForEach(rows, id: \.name) { row in
                if let minutes = row.minutes {
                    DetailRow(name: row.name, value: time(Int(minutes * 60_000)))
                }
            }
        }
    }

    private var duration: some View {
        DetailSection(title: "Durée et besoin") {
            DetailRow(name: String(localized: "Temps dormi"), value: time(day.sleepDurationMilli))
            Hairline()
            DetailRow(name: String(localized: "Besoin de sommeil"), value: time(day.sleepNeededMilli))
        }
    }

    private func stages(_ summary: WhoopSleepStageSummary) -> some View {
        let phases: [(name: String, milli: Int, color: Color)] = [
            (String(localized: "Éveillé"), summary.totalAwakeTimeMilli, NoopTheme.textMuted),
            (String(localized: "Léger"), summary.totalLightSleepTimeMilli, NoopTheme.sleepLavender.opacity(0.45)),
            (String(localized: "Profond"), summary.totalSlowWaveSleepTimeMilli, NoopTheme.sleepLavender),
            (String(localized: "Paradoxal (rêves)"), summary.totalRemSleepTimeMilli, NoopTheme.strainCyan),
        ]
        return DetailSection(title: "Phases") {
            SegmentBar(segments: phases.map { ($0.milli, $0.color) })
            ForEach(phases, id: \.name) { phase in
                LegendItem(name: phase.name, value: time(phase.milli), color: phase.color)
            }
            DetailRow(name: String(localized: "Cycles de sommeil"), value: "\(summary.sleepCycleCount)")
            Hairline()
            DetailRow(name: String(localized: "Réveils et agitations"), value: "\(summary.disturbanceCount)")
        }
    }

    private func efficiency(_ percentage: Double) -> some View {
        DetailSection(title: "Efficacité") {
            DetailRow(
                name: String(localized: "Temps au lit passé à dormir"),
                value: VitalsMetric.sleep.format(percentage)
            )
        }
    }

    private func need(_ needed: WhoopSleepNeeded) -> some View {
        DetailSection(title: "Dette et besoin") {
            DetailRow(
                name: String(localized: "Dette de sommeil"),
                value: time(day.sleepDebtMilli),
                explanation: String(localized: "Le manque de sommeil accumulé, ajouté à ton besoin de cette nuit.")
            )
            Hairline()
            DetailNote("Le reste de ton besoin :")
            DetailRow(name: String(localized: "Base habituelle"), value: time(needed.baselineMilli))
            Hairline()
            DetailRow(name: String(localized: "Effort récent"), value: time(needed.needFromRecentStrainMilli))
            Hairline()
            DetailRow(name: String(localized: "Siestes"), value: time(needed.needFromRecentNapMilli))
        }
    }

    /// A nap lowers the need, so the amount can be negative.
    private func time(_ milli: Int) -> String {
        let text = NoopTheme.formatDuration(milli: abs(milli))
        return milli < 0 ? "−\(text)" : text
    }
}
