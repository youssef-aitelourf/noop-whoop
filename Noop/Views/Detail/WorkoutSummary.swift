import NoopCore
import SwiftUI

struct WorkoutSummary: View {
    let workout: WhoopWorkout

    var body: some View {
        let sport = WhoopSports.meta(for: workout.sportId, fallbackName: workout.sportName)
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Label(sport.localizedName, systemImage: sport.sfSymbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(NoopTheme.strainCyan)
                .accessibilityAddTraits(.isHeader)
            if let score = workout.score {
                DetailRow(name: VitalsMetric.strain.title, value: VitalsMetric.strain.format(score.strain))
                DetailRow(name: String(localized: "Fréquence cardiaque moyenne"),
                          value: VitalsTile.rhr.format(Double(score.averageHeartRate)))
                DetailRow(name: String(localized: "Fréquence cardiaque maximale"),
                          value: VitalsTile.rhr.format(Double(score.maxHeartRate)))
                DetailRow(name: String(localized: "Énergie dépensée"),
                          value: String(localized: "\(VitalsTile.calories.format(score.kilojoules / 4.184)) kcal"))
                HeartRateZones(durations: score.zoneDurations)
            } else {
                DetailNote("Score en attente.")
            }
        }
    }
}

private struct HeartRateZones: View {
    let durations: WhoopZoneDurations

    private struct Zone: Identifiable {
        let id: Int
        let milli: Int
        let color: Color
    }

    private var zones: [Zone] {
        let colors = [
            NoopTheme.textMuted, NoopTheme.strainCyan.opacity(0.5), NoopTheme.strainCyan,
            NoopTheme.recoveryGreen, NoopTheme.recoveryYellow, NoopTheme.recoveryRed,
        ]
        let millis = [
            durations.zoneZeroMilli, durations.zoneOneMilli, durations.zoneTwoMilli,
            durations.zoneThreeMilli, durations.zoneFourMilli, durations.zoneFiveMilli,
        ]
        return millis.indices.map { Zone(id: $0, milli: millis[$0], color: colors[$0]) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            SegmentBar(segments: zones.map { ($0.milli, $0.color) })
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading, spacing: NoopTheme.Space.xs) {
                ForEach(zones) { zone in
                    LegendItem(
                        name: String(localized: "Zone \(zone.id)"),
                        value: NoopTheme.formatDuration(milli: zone.milli),
                        color: zone.color
                    )
                }
            }
        }
    }
}
