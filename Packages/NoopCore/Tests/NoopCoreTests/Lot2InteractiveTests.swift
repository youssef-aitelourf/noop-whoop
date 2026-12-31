import Foundation
import Testing
@testable import NoopCore

@Suite("Lot 2 — Interactive Sleep Hypnogram Lookup & Live/Multi-Range HR Series")
struct Lot2InteractiveTests {

    @Test("SleepHypnogramLookup resolves stages, exact boundaries, and off-wrist noData gaps")
    func sleepHypnogramLookupCoversStagesAndGaps() throws {
        let s1 = WhoopSleepStageSegment(startUnix: 1000, endUnix: 2000, stage: .deep)
        let s2 = WhoopSleepStageSegment(startUnix: 2000, endUnix: 3000, stage: .rem)
        // 18-minute off-wrist gap: 3000 -> 4080
        let s3 = WhoopSleepStageSegment(startUnix: 4080, endUnix: 5000, stage: .light)
        let stages = [s1, s2, s3]

        // Empty list returns nil
        #expect(SleepHypnogramLookup.timestamp(atFraction: 0.5, in: []) == nil)
        #expect(SleepHypnogramLookup.reading(at: 1500, in: []) == nil)

        // Fractions clamp cleanly to [1000, 5000]
        #expect(SleepHypnogramLookup.timestamp(atFraction: -0.5, in: stages) == 1000)
        #expect(SleepHypnogramLookup.timestamp(atFraction: 0.0, in: stages) == 1000)
        #expect(SleepHypnogramLookup.timestamp(atFraction: 0.5, in: stages) == 3000)
        #expect(SleepHypnogramLookup.timestamp(atFraction: 1.5, in: stages) == 5000)

        // Inside Deep segment
        let deep = try #require(SleepHypnogramLookup.reading(at: 1500, in: stages))
        #expect(deep.stage == .deep)
        #expect(deep.durationSeconds == 1000)

        // Inside 18-min off-wrist gap -> stage MUST be nil (noData), never fabricated sleep
        let gap = try #require(SleepHypnogramLookup.reading(at: 3500, in: stages))
        #expect(gap.stage == nil)
        #expect(gap.segmentStart == 3000)
        #expect(gap.segmentEnd == 4080)
        #expect(gap.durationSeconds == 1080)

        // After gap -> Light segment
        let light = try #require(SleepHypnogramLookup.reading(at: 4500, in: stages))
        #expect(light.stage == .light)
    }

    @Test("BiometricTimeSeries aggregates instantaneous 1h and averaged 6h/24h/7d HR without inventing gaps")
    func heartRateSeriesInstantaneousAverageAndGaps() throws {
        let nowUnix: Int64 = 1_798_600_000
        let now = Date(timeIntervalSince1970: TimeInterval(nowUnix))

        // Build samples across last hour with a 20-minute gap and invalid/off-wrist samples
        var samples: [BleSensorSample] = []
        // 1st cluster: [now-3000 ..< now-2900] at 60..70 bpm
        for i in 0..<20 {
            samples.append(BleSensorSample(
                timestamp: nowUnix - 3000 + Int64(i * 5),
                heartRate: 60 + (i % 2) * 10,
                skinContact: true,
                source: .historical
            ))
        }
        // Off-wrist sample inside gap (strap reports HR 0) -> MUST be filtered out
        samples.append(BleSensorSample(
            timestamp: nowUnix - 2000,
            heartRate: 0,
            skinContact: true,
            source: .historical
        ))
        // Out-of-range HR (10 bpm) -> MUST be filtered out
        samples.append(BleSensorSample(
            timestamp: nowUnix - 1800,
            heartRate: 10,
            skinContact: true,
            source: .historical
        ))
        // 2nd cluster: [now-600 ..< now-540] at 120 bpm
        for i in 0..<12 {
            samples.append(BleSensorSample(
                timestamp: nowUnix - 600 + Int64(i * 5),
                heartRate: 120,
                skinContact: true,
                source: .historical
            ))
        }

        // 1h window -> instantaneous points
        let h1 = BiometricTimeSeries.heartRate(from: samples, window: .hour1, now: now)
        #expect(!h1.isEmpty)
        let allH1Instant = h1.allSatisfy { $0.isInstantaneous }
        #expect(allH1Instant)
        #expect(!h1.contains { $0.value > 150 || $0.value < 25 })

        // Touching middle of the 20-minute gap must return nil (never snap across a gap!)
        let midGap = BiometricTimeSeries.nearestPoint(
            to: nowUnix - 1800,
            in: h1,
            maxDistanceSeconds: BiometricRangeWindow.hour1.maxLineGapSeconds
        )
        #expect(midGap == nil)

        // Touching right next to the 2nd cluster snaps to ~120 bpm
        let nearCluster = try #require(BiometricTimeSeries.nearestPoint(
            to: nowUnix - 570,
            in: h1,
            maxDistanceSeconds: BiometricRangeWindow.hour1.maxLineGapSeconds
        ))
        #expect(nearCluster.value == 120.0)

        // 24h window -> averaged buckets with real min/max
        let h24 = BiometricTimeSeries.heartRate(from: samples, window: .hours24, now: now)
        #expect(!h24.isEmpty)
        #expect(h24.allSatisfy { !$0.isInstantaneous })
        let firstBucket = try #require(h24.first)
        #expect(firstBucket.min == 60.0)
        #expect(firstBucket.max == 70.0)
        #expect(firstBucket.value == 65.0)
    }
}
