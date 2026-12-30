import Foundation
import Testing
@testable import NoopCore

@Suite("Lot 3 — RSA Respiratory Rate, WHOOP 4.0 Skin Temp, Uncalibrated SpO2 & Multi-Window Vitals")
struct Lot3VitalsAndDetailTests {

    @Test("RespiratoryRateEstimator recovers exact synthetic 15.0 rpm RSA frequency from R-R intervals")
    func respiratoryRateRecoversSyntheticRSA() throws {
        let startUnix: Int64 = 1_798_502_400
        let endUnix = startUnix + 20 * 60 // 20 minutes
        // 15 breaths/min = 0.25 Hz modulation on R-R intervals (1000 ms +/- 60 ms)
        var samples: [BleSensorSample] = []
        samples.reserveCapacity(Int(endUnix - startUnix))
        for ts in startUnix..<endUnix {
            let t = Double(ts - startUnix)
            let rr = Int((1000.0 + 60.0 * sin(2.0 * Double.pi * 0.25 * t)).rounded())
            samples.append(BleSensorSample(
                timestamp: ts,
                heartRate: 60,
                rrIntervalsMs: [rr],
                skinContact: true,
                source: .historical
            ))
        }

        let rpm = try #require(RespiratoryRateEstimator.estimateNocturnalRPM(
            from: samples, startUnix: startUnix, endUnix: endUnix
        ))
        #expect(abs(rpm - 15.0) <= 0.5)

        // Insufficient span (< 3 min) must return nil (never fabricate)
        #expect(RespiratoryRateEstimator.estimateNocturnalRPM(
            from: Array(samples.prefix(60)), startUnix: startUnix, endUnix: startUnix + 60
        ) == nil)

        // Detail series returns non-empty points on 1h window
        let series = RespiratoryRateEstimator.series(
            from: samples, window: .hour1, now: Date(timeIntervalSince1970: TimeInterval(endUnix))
        )
        #expect(!series.isEmpty)
        #expect(abs(series[0].value - 15.0) <= 0.8)
    }

    @Test("Whoop4SkinTempEstimator learns per-device anchor ignoring off-wrist floor and computes relative °C")
    func whoop4SkinTempDeviceAnchorAndSeries() throws {
        let baseTs: Int64 = 1_798_502_400
        var samples: [BleSensorSample] = []
        // Off-wrist noise around raw 515 -> must be ignored by deviceAnchorRaw
        for i in 0..<40 {
            samples.append(BleSensorSample(
                timestamp: baseTs + Int64(i), heartRate: 60, skinContact: true, skinTempRaw: 515, source: .historical
            ))
        }
        // Worn samples around raw 900 (anchorRaw = 900 -> 33.00 °C)
        for i in 0..<120 {
            samples.append(BleSensorSample(
                timestamp: baseTs + 100 + Int64(i), heartRate: 54, skinContact: true, skinTempRaw: 900, source: .historical
            ))
        }
        // Warmer night samples at raw 910 (+10 raw * 0.05 = +0.50 °C -> 33.50 °C)
        for i in 0..<60 {
            samples.append(BleSensorSample(
                timestamp: baseTs + 300 + Int64(i), heartRate: 54, skinContact: true, skinTempRaw: 910, source: .historical
            ))
        }

        let anchor = try #require(Whoop4SkinTempEstimator.deviceAnchorRaw(from: samples))
        #expect(anchor == 900.0)
        #expect(Whoop4SkinTempEstimator.celsius(raw: 900, anchorRaw: anchor) == 33.0)
        #expect(Whoop4SkinTempEstimator.celsius(raw: 910, anchorRaw: anchor) == 33.5)
        // Off-wrist raw 515 is rejected (< 600)
        #expect(Whoop4SkinTempEstimator.celsius(raw: 515, anchorRaw: anchor) == nil)
        // Saturated / garbage raw 2047 is rejected
        #expect(Whoop4SkinTempEstimator.celsius(raw: 2047, anchorRaw: anchor) == nil)

        let nocturnalC = try #require(Whoop4SkinTempEstimator.estimateNocturnalCelsius(
            from: samples, startUnix: baseTs + 300, endUnix: baseTs + 360, anchorRaw: anchor
        ))
        #expect(nocturnalC == 33.5)

        let series = Whoop4SkinTempEstimator.series(
            from: samples, anchorRaw: anchor, window: .hour1,
            now: Date(timeIntervalSince1970: TimeInterval(baseTs + 400))
        )
        #expect(!series.isEmpty)
        #expect(series.allSatisfy { $0.value >= 32.5 && $0.value <= 34.0 })
    }

    @Test("LocalBiometricScorer populates nocturnal respiratoryRate and skinTempCelsius while keeping SpO2 nil")
    func localScorerPopulatesRespAndSkinTempNotSpo2() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let midnight = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 0, minute: 0))!
        let refDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12, minute: 0))!
        let dayStart = Int64(midnight.timeIntervalSince1970)

        var samples: [BleSensorSample] = []
        // 4 hours of 1 Hz sleep (00:30 -> 04:30) with clean 15 rpm (0.25 Hz) RSA + skinTempRaw 905
        for sec in stride(from: 30 * 60, to: 4 * 3600 + 30 * 60, by: 1) {
            let rr = Int((1100.0 + 55.0 * sin(2.0 * Double.pi * 0.25 * Double(sec))).rounded())
            samples.append(BleSensorSample(
                timestamp: dayStart + Int64(sec),
                heartRate: 54,
                rrIntervalsMs: [rr],
                accelMagnitudeG: 1.0,
                accelX: 0.01, accelY: 0.02, accelZ: 0.999,
                skinContact: true,
                skinTempRaw: 905,
                source: .historical
            ))
        }

        let dataset = LocalBiometricScorer.buildDataset(
            from: samples,
            profile: WhoopProfile(userId: 1, email: "", firstName: "Alex", lastName: ""),
            bodyMeasurement: WhoopBodyMeasurement(heightMeter: 1.78, weightKilogram: 72, maxHeartRate: 199),
            referenceDate: refDate
        )
        let sleepScore = try #require(dataset.sleeps.last?.score)
        let recScore = try #require(dataset.recoveries.last?.score)

        let resp = try #require(sleepScore.respiratoryRate)
        #expect(abs(resp - 15.0) <= 0.6)
        let skinTemp = try #require(recScore.skinTempCelsius)
        #expect(abs(skinTemp - 33.0) <= 0.1)
        // SpO2 must remain nil (never fabricated from uncalibrated WHOOP 4.0 raw ADC)
        #expect(recScore.spo2Percentage == nil)
    }

    @Test("MissingReason.uncalibratedOnStrap displays honest French and English wording")
    func uncalibratedOnStrapLabel() {
        let fr = AppLanguage.$override.withValue(.french) { MissingReason.uncalibratedOnStrap.label }
        let en = AppLanguage.$override.withValue(.english) { MissingReason.uncalibratedOnStrap.label }
        #expect(fr == "Non calibré sur WHOOP 4.0")
        #expect(en == "Uncalibrated on WHOOP 4.0")
    }

    @Test("BiometricTimeSeries.hrvRmssd computes multi-window HRV points without inventing sparse gaps")
    func hrvMultiWindowSeries() {
        let nowUnix: Int64 = 1_798_600_000
        let now = Date(timeIntervalSince1970: TimeInterval(nowUnix))
        let samples = (0..<60).map { i in
            BleSensorSample(
                timestamp: nowUnix - 1800 + Int64(i * 4),
                heartRate: 60,
                rrIntervalsMs: [i % 2 == 0 ? 960 : 1000],
                skinContact: true,
                source: .historical
            )
        }
        let h1 = BiometricTimeSeries.hrvRmssd(from: samples, window: .hour1, now: now)
        #expect(!h1.isEmpty)
        #expect(abs(h1[0].value - 40.0) <= 0.5)
    }
}
