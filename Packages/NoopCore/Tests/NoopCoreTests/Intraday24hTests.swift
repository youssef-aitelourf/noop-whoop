import XCTest
@testable import NoopCore

final class Intraday24hTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_000_000)

    func testEmptyWindowProducesAllNilAndZeroZones() {
        let summary = Intraday24hSummary.build(from: [], maxHeartRate: 190, now: now)

        XCTAssertEqual(summary.windowEnd, Int64(now.timeIntervalSince1970))
        XCTAssertEqual(summary.windowStart, Int64(now.timeIntervalSince1970) - 86_400)
        XCTAssertTrue(summary.points.isEmpty)
        XCTAssertNil(summary.latestHR)
        XCTAssertNil(summary.minHR)
        XCTAssertNil(summary.maxHR)
        XCTAssertNil(summary.restingHR)
        XCTAssertNil(summary.hrvRmssdMs)
        XCTAssertNil(summary.onWristPercent)
        XCTAssertEqual(summary.totalSamples, 0)
        XCTAssertEqual(summary.zones.count, 4)
        XCTAssertEqual(summary.zones.map(\.label), ["Z0–Z1", "Z2", "Z3", "Z4–Z5"])
        XCTAssertTrue(summary.zones.allSatisfy { $0.minutes == 0 && $0.fraction == 0 })
    }

    func testStrictFilteringRejectsOffWristAndOutOfRangeHeartRates() {
        let nowUnix = Int64(now.timeIntervalSince1970)
        let samples: [BleSensorSample] = [
            // Off wrist: the strap reports no heart rate (frame[55] is not a wear flag)
            BleSensorSample(timestamp: nowUnix - 100, heartRate: 0, skinContact: true),
            BleSensorSample(timestamp: nowUnix - 99, heartRate: 0, skinContact: true),
            // On wrist, out of physiological range 25...250
            BleSensorSample(timestamp: nowUnix - 98, heartRate: 0, skinContact: true),
            BleSensorSample(timestamp: nowUnix - 97, heartRate: 24, skinContact: true),
            BleSensorSample(timestamp: nowUnix - 96, heartRate: 251, skinContact: true),
        ]

        let summary = Intraday24hSummary.build(from: samples, maxHeartRate: 190, now: now)

        XCTAssertEqual(summary.totalSamples, 5)
        XCTAssertTrue(summary.points.isEmpty)
        XCTAssertNil(summary.latestHR)
        XCTAssertNil(summary.minHR)
        XCTAssertNil(summary.maxHR)
        XCTAssertNil(summary.restingHR)
        XCTAssertNil(summary.hrvRmssdMs)
        XCTAssertNil(summary.onWristPercent)
        XCTAssertTrue(summary.zones.allSatisfy { $0.minutes == 0 && $0.fraction == 0 })
    }

    func testExact24HourRollingWindowIgnoresOlderAndFutureSamples() {
        let nowUnix = Int64(now.timeIntervalSince1970)
        let exactStart = nowUnix - 86_400

        let samples: [BleSensorSample] = [
            // 1 second older than 24h -> ignored
            BleSensorSample(timestamp: exactStart - 1, heartRate: 40, skinContact: true),
            // Exactly at windowStart -> included
            BleSensorSample(timestamp: exactStart, heartRate: 60, skinContact: true),
            // Exactly at windowEnd -> included
            BleSensorSample(timestamp: nowUnix, heartRate: 80, skinContact: true),
            // 1 second in the future -> ignored
            BleSensorSample(timestamp: nowUnix + 1, heartRate: 180, skinContact: true),
        ]

        let summary = Intraday24hSummary.build(from: samples, maxHeartRate: 190, now: now)

        XCTAssertEqual(summary.totalSamples, 2)
        XCTAssertEqual(summary.minHR, 60)
        XCTAssertEqual(summary.maxHR, 80)
        XCTAssertEqual(summary.latestHR, 80)
        XCTAssertEqual(summary.points.count, 2)
        XCTAssertEqual(summary.points.first?.heartRateAvg, 60)
        XCTAssertEqual(summary.points.last?.heartRateAvg, 80)
    }

    func testMinuteAggregationStatsZonesAndMotion() throws {
        // Align to a clean minute boundary inside the last 24h.
        let nowUnix = Int64(now.timeIntervalSince1970)
        let baseMinute = (nowUnix / 60 - 10) * 60
        let maxHR = 200 // Easy thresholds: <120 Z0-Z1, 120..<140 Z2, 140..<160 Z3, >=160 Z4-Z5

        var samples: [BleSensorSample] = []

        // Minute 0: 60 samples at 60 bpm (Z0-Z1), with valid RR intervals & accel 1.05g
        for sec in 0..<60 {
            let rr = (sec % 2 == 0) ? [980] : [1_020]
            samples.append(
                BleSensorSample(
                    timestamp: baseMinute + Int64(sec),
                    heartRate: 60,
                    rrIntervalsMs: rr,
                    accelMagnitudeG: 1.05,
                    skinContact: true
                )
            )
        }

        // Minute 1: 60 samples at 130 bpm (Z2), accel 1.20g
        for sec in 0..<60 {
            samples.append(
                BleSensorSample(
                    timestamp: baseMinute + 60 + Int64(sec),
                    heartRate: 130,
                    rrIntervalsMs: [],
                    accelMagnitudeG: 1.20,
                    skinContact: true
                )
            )
        }

        // Minute 2: 60 samples at 150 bpm (Z3), no accel
        for sec in 0..<60 {
            samples.append(
                BleSensorSample(
                    timestamp: baseMinute + 120 + Int64(sec),
                    heartRate: 150,
                    rrIntervalsMs: [],
                    accelMagnitudeG: nil,
                    skinContact: true
                )
            )
        }

        // Minute 3: 60 samples at 170 bpm (Z4-Z5), plus 60 off-wrist samples in minute 4
        for sec in 0..<60 {
            samples.append(
                BleSensorSample(
                    timestamp: baseMinute + 180 + Int64(sec),
                    heartRate: 170,
                    rrIntervalsMs: [],
                    accelMagnitudeG: 0.90,
                    skinContact: true
                )
            )
        }
        for sec in 0..<60 {
            samples.append(
                BleSensorSample(
                    timestamp: baseMinute + 240 + Int64(sec),
                    heartRate: 0, // off wrist: no heart rate
                    rrIntervalsMs: [],
                    accelMagnitudeG: 1.0,
                    skinContact: true
                )
            )
        }

        let summary = Intraday24hSummary.build(from: samples, maxHeartRate: maxHR, now: now)

        XCTAssertEqual(summary.totalSamples, 300)
        // 240 on-wrist out of 300 total -> 80%
        XCTAssertEqual(try XCTUnwrap(summary.onWristPercent), 80.0, accuracy: 0.01)

        // 4 valid minutes (minute 4 was off-wrist)
        XCTAssertEqual(summary.points.count, 4)
        XCTAssertEqual(summary.points[0].heartRateAvg, 60.0, accuracy: 0.01)
        XCTAssertEqual(summary.points[1].heartRateAvg, 130.0, accuracy: 0.01)
        XCTAssertEqual(summary.points[2].heartRateAvg, 150.0, accuracy: 0.01)
        XCTAssertEqual(summary.points[3].heartRateAvg, 170.0, accuracy: 0.01)

        // Motion: |1.05 - 1.0| = 0.05, |1.20 - 1.0| = 0.20, nil, |0.90 - 1.0| = 0.10
        XCTAssertEqual(try XCTUnwrap(summary.points[0].motionG), 0.05, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(summary.points[1].motionG), 0.20, accuracy: 0.0001)
        XCTAssertNil(summary.points[2].motionG)
        XCTAssertEqual(try XCTUnwrap(summary.points[3].motionG), 0.10, accuracy: 0.0001)

        // HR stats: min=60, max=170, latest=170, p05=60 (first 60 of 240 samples are 60 bpm)
        XCTAssertEqual(summary.minHR, 60)
        XCTAssertEqual(summary.maxHR, 170)
        XCTAssertEqual(summary.latestHR, 170)
        XCTAssertEqual(summary.restingHR, 60)

        // HRV: alternating 980 / 1020 -> diff is 40 ms -> rMSSD == 40.0 ms
        XCTAssertEqual(try XCTUnwrap(summary.hrvRmssdMs), 40.0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(summary.points[0].hrvRmssdMs), 40.0, accuracy: 0.01)
        // Minute 3 is 3 minutes away from minute 0 (outside ±2 min window) -> nil
        XCTAssertNil(summary.points[3].hrvRmssdMs)

        // Zones: 1 min each, 25% each
        XCTAssertEqual(summary.zones.count, 4)
        for zone in summary.zones {
            XCTAssertEqual(zone.minutes, 1)
            XCTAssertEqual(zone.fraction, 0.25, accuracy: 0.001)
        }
    }
}
