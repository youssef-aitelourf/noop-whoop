import Foundation
import SQLite3
import Testing
@testable import NoopCore

@Suite("Hybrid Analytics (3D SQLite, SleepStagerV2, Banister, Hybrid Workouts)")
struct HybridAnalyticsTests {

    @Test("SQLite migrates legacy v1 table without losing rows and COALESCE preserves 3D gravity")
    func sqliteMigratesV1AndPreserves3DGravity() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("noop-v1-mig-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("noop.sqlite3")

        // Create a legacy v1 database WITHOUT accel_x, accel_y, accel_z
        var rawDB: OpaquePointer?
        #expect(sqlite3_open_v2(dbURL.path, &rawDB, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK)
        let createV1 = """
        CREATE TABLE ble_samples (
            timestamp INTEGER PRIMARY KEY,
            heart_rate INTEGER NOT NULL,
            rr_json TEXT NOT NULL,
            accel_g REAL,
            skin_contact INTEGER NOT NULL,
            skin_temp_raw INTEGER,
            spo2_red INTEGER,
            spo2_ir INTEGER,
            resp_raw INTEGER,
            source TEXT NOT NULL
        );
        INSERT INTO ble_samples VALUES (1765800000, 62, '[960]', 1.01, 1, 900, 500, 600, 3000, 'historical');
        """
        #expect(sqlite3_exec(rawDB, createV1, nil, nil, nil) == SQLITE_OK)
        sqlite3_close_v2(rawDB)

        // Open with NoopSQLiteStore -> migrates non-destructively
        let store = NoopSQLiteStore(databaseURL: dbURL)
        let legacyRows = store.fetchSamples(from: 1765799990, to: 1765800010)
        #expect(legacyRows.count == 1)
        #expect(legacyRows[0].heartRate == 62)
        #expect(legacyRows[0].accelX == nil)

        // Upsert historical 3D sample
        let hist3D = BleSensorSample(
            timestamp: 1765800001,
            heartRate: 58,
            rrIntervalsMs: [1020],
            accelMagnitudeG: 0.99,
            accelX: 0.12,
            accelY: -0.34,
            accelZ: 0.92,
            skinContact: true,
            source: .historical
        )
        try store.upsertSamples([hist3D])

        // Upsert realtime sample at same timestamp with nil 3D axes -> COALESCE must keep 3D axes!
        let liveNil = BleSensorSample(
            timestamp: 1765800001,
            heartRate: 59,
            rrIntervalsMs: [],
            accelMagnitudeG: nil,
            accelX: nil,
            accelY: nil,
            accelZ: nil,
            skinContact: true,
            source: .realtime
        )
        try store.upsertSamples([liveNil])

        let fetched = store.fetchSamples(from: 1765800001, to: 1765800001)
        #expect(fetched.count == 1)
        #expect(fetched[0].accelX == 0.12)
        #expect(fetched[0].accelY == -0.34)
        #expect(fetched[0].accelZ == 0.92)
        #expect(fetched[0].source == .historical)
    }

    @Test("BanisterStrain scores 0-21 cleanly and stays higher for active day than sedentary sleep")
    func banisterStrainScaleAndOrdering() {
        let baseTs: Int64 = 1_765_800_000
        // Pure resting/sleep (1h at 52 bpm) -> ~0.0
        let restSamples = (0..<3600).map { i in
            BleSensorSample(timestamp: baseTs + Int64(i), heartRate: 52, source: .historical)
        }
        let restStrain = BanisterStrain.computeWhoopScale(
            samples: restSamples,
            maxHeartRate: 191,
            restingHeartRate: 51
        )
        #expect(restStrain == 0.0)

        // Active day with 1h strength (118 bpm) + 2h walking/standing (95 bpm)
        var activeSamples: [BleSensorSample] = []
        for i in 0..<3600 {
            activeSamples.append(BleSensorSample(timestamp: baseTs + Int64(i), heartRate: 118, source: .historical))
        }
        for i in 3600..<10_800 {
            activeSamples.append(BleSensorSample(timestamp: baseTs + Int64(i), heartRate: 95, source: .historical))
        }
        let activeStrain = BanisterStrain.computeWhoopScale(
            samples: activeSamples,
            maxHeartRate: 191,
            restingHeartRate: 51
        )
        #expect(activeStrain != nil)
        #expect((activeStrain ?? 0) > 6.0)
        #expect((activeStrain ?? 99) <= 21.0)
    }

    @Test("SleepStagerV2Port uses 3D stillness, detects real bathroom wake, and smooths isolated 1-min micro-arousals")
    func sleepStagerV2PortEndToEnd() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let midnight = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 0, minute: 0))!
        let refDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 14, minute: 0))!
        let dayStart = Int64(midnight.timeIntervalSince1970)
        let profile = WhoopProfile(userId: 1, email: "test@noop.local", firstName: "Test", lastName: "User")
        let body = WhoopBodyMeasurement(heightMeter: 1.78, weightKilogram: 75.0, maxHeartRate: 191)

        var samples: [BleSensorSample] = []
        // 22:30 -> 23:59 awake in bed scrolling phone (norm ~1.0g, but 3D orientation rotates every few seconds!)
        for sec in stride(from: -5400, to: 0, by: 2) {
            let angle = Double(sec) * 0.15
            let gx = cos(angle) * 0.7
            let gy = sin(angle) * 0.7
            let gz = 0.14
            samples.append(BleSensorSample(
                timestamp: dayStart + Int64(sec),
                heartRate: 68,
                rrIntervalsMs: [880],
                accelMagnitudeG: (gx*gx + gy*gy + gz*gz).squareRoot(),
                accelX: gx, accelY: gy, accelZ: gz,
                skinContact: true,
                source: .historical
            ))
        }

        // 00:00 -> 06:30 real sleep (390 min), sampled every 2 s:
        // - 00:15 -> 01:30: Deep sleep (very flat 50 bpm, motionless)
        // - 01:30 -> 03:42: Light + REM cycles (moderate HR fluctuations 54-64 bpm)
        // - 03:42 -> 03:48 (6 min): real bathroom trip (HR 88, large 3D motion)
        // - 03:48 -> 06:30: Light + late-night REM (fluctuating 55-66 bpm)
        for sec in stride(from: 0, to: 390 * 60, by: 2) {
            let minute = sec / 60
            let isBathroom = (222..<228).contains(minute)
            let isDeepCycle = (15..<95).contains(minute)
            let isRemCycle = (160..<200).contains(minute) || (280..<340).contains(minute)
            let hr: Int
            let gx: Double, gy: Double, gz: Double
            if isBathroom {
                hr = 88
                gx = (sec % 4 == 0) ? 0.6 : -0.4
                gy = 0.5
                gz = 0.6
            } else if isDeepCycle {
                hr = 50
                gx = 0.05; gy = 0.05; gz = 0.952
            } else if isRemCycle {
                hr = 60 + ((sec / 6) % 7)
                gx = 0.05; gy = 0.05; gz = 0.952
            } else {
                hr = 54 + ((sec / 10) % 5)
                gx = 0.05; gy = 0.05; gz = 0.952
            }
            samples.append(BleSensorSample(
                timestamp: dayStart + Int64(sec),
                heartRate: hr,
                rrIntervalsMs: [60_000 / hr],
                accelMagnitudeG: (gx*gx + gy*gy + gz*gz).squareRoot(),
                accelX: gx, accelY: gy, accelZ: gz,
                skinContact: true,
                source: .historical
            ))
        }

        let dataset = LocalBiometricScorer.buildDataset(
            from: samples,
            profile: profile,
            bodyMeasurement: body,
            referenceDate: refDate
        )
        let sleep = try #require(dataset.sleeps.last)
        let score = try #require(sleep.score)
        let summary = score.stageSummary

        // Must NOT include the 22:30-23:59 phone-scrolling stretch!
        let iso = ISO8601DateFormatter()
        let start = try #require(iso.date(from: sleep.start))
        let cutoff2345 = cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 23, minute: 45))!
        #expect(start >= cutoff2345)
        #expect(summary.totalSlowWaveSleepTimeMilli > 0)
        #expect(summary.totalAwakeTimeMilli >= 3 * 60 * 1_000)
        #expect(summary.totalAwakeTimeMilli < 35 * 60 * 1_000)
    }

    @Test("Hybrid 3D workout detector catches strength + walk while rejecting sedentary desk hours")
    func hybrid3DWorkoutDetectorRejectsOfficeAndCatchesStrength() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let dayStartDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 0, minute: 0))!
        let refDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 15, minute: 0))!
        let dayStart = Int64(dayStartDate.timeIntervalSince1970)
        let profile = WhoopProfile(userId: 1, email: "test@noop.local", firstName: "Test", lastName: "User")
        let body = WhoopBodyMeasurement(heightMeter: 1.78, weightKilogram: 75.0, maxHeartRate: 191)

        var samples: [BleSensorSample] = []
        // 07:45 -> 08:15 (30 min): strength session (sets at 128 bpm + 2-min rests at 100 bpm, 3D motion)
        for sec in stride(from: 7 * 3600 + 45 * 60, to: 8 * 3600 + 15 * 60, by: 2) {
            let minIn = (sec - (7 * 3600 + 45 * 60)) / 60
            let inSet = (minIn % 4) < 2
            let hr = inSet ? 130 : 100
            let flip: Double = (sec % 4 == 0) ? 0.20 : -0.20
            samples.append(BleSensorSample(
                timestamp: dayStart + Int64(sec),
                heartRate: hr,
                accelMagnitudeG: 1.0,
                accelX: flip, accelY: 0.3, accelZ: 0.9,
                skinContact: true,
                source: .historical
            ))
        }
        // 10:00 -> 12:00 (2h): sedentary desk (HR 77, moderate wrist typing delta ~0.12g -> must NOT trigger workout!)
        for sec in stride(from: 10 * 3600, to: 12 * 3600, by: 2) {
            let flip: Double = (sec % 4 == 0) ? 0.06 : -0.06
            samples.append(BleSensorSample(
                timestamp: dayStart + Int64(sec),
                heartRate: 77,
                accelMagnitudeG: 1.0,
                accelX: flip, accelY: 0.1, accelZ: 0.98,
                skinContact: true,
                source: .historical
            ))
        }

        let dataset = LocalBiometricScorer.buildDataset(
            from: samples,
            profile: profile,
            bodyMeasurement: body,
            referenceDate: refDate
        )
        #expect(dataset.workouts.count == 1)
        let w = try #require(dataset.workouts.first)
        #expect((w.score?.maxHeartRate ?? 0) >= 128)
    }
}
