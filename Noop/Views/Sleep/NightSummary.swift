import NoopCore
import SwiftUI

/// What is known of one night: from a WHOOP score, else from the durations of Apple Health.
struct NightSummary {
    struct Phase: Identifiable {
        let kind: HomeCardContent.Part.Kind
        let name: String
        let milli: Int
        let color: Color

        var id: String { name }
    }

    let asleepMilli: Int
    /// Deep, dream and light sleep, those that are known.
    let phases: [Phase]
    let awake: Phase?
    /// Off-wrist / missing telemetry duration during the nocturnal sleep span.
    let noDataMilli: Int

    init?(day: DaySummary, phone: PhoneHealthDay?) {
        let deep: Int?
        let rem: Int?
        let light: Int?
        let awakeMilli: Int?
        if let stages = day.sleep?.score?.stageSummary {
            asleepMilli = day.sleepDurationMilli
            deep = stages.totalSlowWaveSleepTimeMilli
            rem = stages.totalRemSleepTimeMilli
            light = stages.totalLightSleepTimeMilli
            awakeMilli = stages.totalAwakeTimeMilli
            noDataMilli = stages.totalNoDataTimeMilli
        } else if let phone, let asleep = phone.asleepMinutes {
            asleepMilli = Self.milli(asleep)
            deep = phone.deepMinutes.map(Self.milli)
            rem = phone.remMinutes.map(Self.milli)
            light = phone.coreMinutes.map(Self.milli)
            awakeMilli = phone.awakeMinutes.map(Self.milli)
            noDataMilli = 0
        } else {
            return nil
        }
        phases = [
            deep.map { Phase(kind: .deep, name: String(localized: "Profond"), milli: $0, color: NoopTheme.sleepLavender) },
            rem.map { Phase(kind: .rem, name: String(localized: "Paradoxal"), milli: $0, color: NoopTheme.strainCyan) },
            light.map { Phase(kind: .light, name: String(localized: "Léger"), milli: $0, color: NoopTheme.sleepLavender.opacity(0.45)) },
        ].compactMap { $0 }
        awake = awakeMilli.map { Phase(kind: .awake, name: String(localized: "Éveillé"), milli: $0, color: NoopTheme.textMuted) }
    }

    private static func milli(_ minutes: Double) -> Int { Int(minutes * 60_000) }
}
