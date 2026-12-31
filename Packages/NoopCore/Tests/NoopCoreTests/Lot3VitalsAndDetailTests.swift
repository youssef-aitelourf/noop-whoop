import Foundation
import SQLite3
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

    @Test("Whoop4SkinTempEstimator requires v24 frame[76] (strict parity with Python) and ignores deprecated frame[72]")
    func whoop4SkinTempStrictV24Only() throws {
        let baseTs: Int64 = 1_798_502_400
        var legacyOnly: [BleSensorSample] = []
        // 29 valid v24 + 60 legacy frame[72]: must return nil (< 30 v24 samples, no fallback to non-temp frame[72])
        for i in 0..<60 {
            legacyOnly.append(BleSensorSample(
                timestamp: baseTs + Int64(i),
                heartRate: 54,
                skinContact: true,
                skinTempRaw: 900,
                skinTempV24DeciC: i < 29 ? 343 : nil,
                source: .historical
            ))
        }
        #expect(Whoop4SkinTempEstimator.estimateNocturnalCelsius(
            from: legacyOnly, startUnix: baseTs, endUnix: baseTs + 100
        ) == nil)

        // Adding the 30th v24 sample yields exact 34.3 °C; mixed even values (15x 343 + 15x 344 -> 34.35 -> 34.4 half-away)
        var tieSamples: [BleSensorSample] = []
        for i in 0..<30 {
            tieSamples.append(BleSensorSample(
                timestamp: baseTs + Int64(i),
                heartRate: 54,
                skinContact: true,
                skinTempRaw: 850,
                skinTempV24DeciC: i < 15 ? 343 : 344,
                source: .historical
            ))
        }
        let tieC = try #require(Whoop4SkinTempEstimator.estimateNocturnalCelsius(
            from: tieSamples, startUnix: baseTs, endUnix: baseTs + 100
        ))
        #expect(tieC == 34.4)

        // Intraday series uses v24 frame[76] only and skips nil rows cleanly without dropping valid points
        let series = Whoop4SkinTempEstimator.series(
            from: legacyOnly, window: .hour1,
            now: Date(timeIntervalSince1970: TimeInterval(baseTs + 100))
        )
        #expect(!series.isEmpty)
        let allValid = series.allSatisfy { $0.value == 34.3 }
        #expect(allValid)
    }

    @Test("LocalBiometricScorer populates nocturnal respiratoryRate and leaves skinTemp/SpO2 nil without v24 fields")
    func localScorerPopulatesRespAndSkinTempNotSpo2() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let midnight = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 0, minute: 0))!
        let refDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12, minute: 0))!
        let dayStart = Int64(midnight.timeIntervalSince1970)

        var samples: [BleSensorSample] = []
        // 4 hours of 1 Hz sleep (00:30 -> 04:30) with clean 15 rpm (0.25 Hz) RSA, no v24 frame[76] or frame[86]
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
        // Without v24 frame[76] or frame[86], neither skin temp nor SpO2 is fabricated
        #expect(recScore.skinTempCelsius == nil)
        #expect(recScore.spo2Percentage == nil)
        #expect(recScore.spo2IsCandidateEstimate == false)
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

    // MARK: - WHOOP 4.0 v24 frame[76] (Skin Temp 0.1°C) & frame[86] (SpO2 Candidate)

    private static func makeV24Frame(
        unix: UInt32,
        hr: UInt8 = 54,
        skinContact: UInt8 = 1,
        frame72: UInt16 = 880,
        frame76: UInt16 = 343,
        slot2: UInt16 = 0x0C01,
        slot3: UInt16 = 0x0C02,
        frame86: UInt8 = 0,
        innerLength: Int = 96
    ) -> Data {
        var inner = Data(repeating: 0, count: innerLength)
        inner[0] = 47 // HISTORICAL_DATA (frame[4])
        inner[1] = 24 // frame[5] = v24
        inner[7] = UInt8(unix & 0xFF)
        inner[8] = UInt8((unix >> 8) & 0xFF)
        inner[9] = UInt8((unix >> 16) & 0xFF)
        inner[10] = UInt8((unix >> 24) & 0xFF)
        inner[17] = hr // frame[21]
        // 3D gravity (0, 0, 1g) at frame[40..51] -> inner[36..47]
        let gzBits = Float(1.0).bitPattern
        inner[44] = UInt8(gzBits & 0xFF)
        inner[45] = UInt8((gzBits >> 8) & 0xFF)
        inner[46] = UInt8((gzBits >> 16) & 0xFF)
        inner[47] = UInt8((gzBits >> 24) & 0xFF)
        inner[51] = skinContact // frame[55]
        inner[68] = UInt8(frame72 & 0xFF) // frame[72]
        inner[69] = UInt8((frame72 >> 8) & 0xFF)
        if innerLength >= 74 {
            inner[72] = UInt8(frame76 & 0xFF) // frame[76]
            inner[73] = UInt8((frame76 >> 8) & 0xFF)
        }
        if innerLength >= 80 {
            inner[76] = UInt8(slot2 & 0xFF) // frame[80]
            inner[77] = UInt8((slot2 >> 8) & 0xFF)
            inner[78] = UInt8(slot3 & 0xFF) // frame[82]
            inner[79] = UInt8((slot3 >> 8) & 0xFF)
        }
        if innerLength >= 83 {
            inner[82] = frame86 // frame[86]
        }
        let lengthField = UInt16(inner.count + 4)
        let lenBytes: [UInt8] = [UInt8(lengthField & 0xFF), UInt8((lengthField >> 8) & 0xFF)]
        let crc8 = Whoop4CRC.crc8(lenBytes)
        let crc32 = Whoop4CRC.crc32(inner)
        var wire = Data([Whoop4Frame.sof, lenBytes[0], lenBytes[1], crc8])
        wire.append(inner)
        wire.append(contentsOf: [
            UInt8(crc32 & 0xFF),
            UInt8((crc32 >> 8) & 0xFF),
            UInt8((crc32 >> 16) & 0xFF),
            UInt8((crc32 >> 24) & 0xFF),
        ])
        return wire
    }

    @Test("Whoop4Decoder decodes v24 frame[76] skin temp (0.1 °C) and gates frame[86] SpO2 on active optical slots 2/3")
    func v24DecoderSkinTemp76AndSpo286Gating() throws {
        // 1. Active optical slots (0x0701 / 0x07f2) + in-band SpO2 96 + skinTemp 34.3 °C
        let rawActive = Self.makeV24Frame(
            unix: 1_798_505_000, frame76: 343, slot2: 0x0701, slot3: 0x07F2, frame86: 96
        )
        let parsedActive = try #require(Whoop4Frame.validateAndParse(rawActive))
        guard case .historicalRecord(let sActive) = Whoop4Decoder.decode(frame: parsedActive) else {
            Issue.record("Expected historicalRecord")
            return
        }
        #expect(sActive.skinTempV24DeciC == 343)
        #expect(sActive.spo2CandidatePct == 96)

        // 2. Idle slots (0x0c01 / 0x0c02) must reject frame[86] even if byte happens to be in 70..100
        let rawIdle = Self.makeV24Frame(
            unix: 1_798_505_001, frame76: 342, slot2: 0x0C01, slot3: 0x0C02, frame86: 96
        )
        let parsedIdle = try #require(Whoop4Frame.validateAndParse(rawIdle))
        guard case .historicalRecord(let sIdle) = Whoop4Decoder.decode(frame: parsedIdle) else {
            Issue.record("Expected historicalRecord")
            return
        }
        #expect(sIdle.skinTempV24DeciC == 342)
        #expect(sIdle.spo2CandidatePct == nil)

        // 3. Status codes (e.g. 16, 160) during active slots must be rejected (outside 70..100)
        let rawStatus = Self.makeV24Frame(
            unix: 1_798_505_002, frame76: 344, slot2: 0x0701, slot3: 0x07F2, frame86: 16
        )
        let parsedStatus = try #require(Whoop4Frame.validateAndParse(rawStatus))
        guard case .historicalRecord(let sStatus) = Whoop4Decoder.decode(frame: parsedStatus) else {
            Issue.record("Expected historicalRecord")
            return
        }
        #expect(sStatus.spo2CandidatePct == nil)

        // 4. Shorter 88-byte v24 frame (innerLength = 80) decodes frame[76] safely without crashing on frame[86]
        let rawShort = Self.makeV24Frame(
            unix: 1_798_505_003, frame76: 341, innerLength: 80
        )
        let parsedShort = try #require(Whoop4Frame.validateAndParse(rawShort))
        guard case .historicalRecord(let sShort) = Whoop4Decoder.decode(frame: parsedShort) else {
            Issue.record("Expected historicalRecord")
            return
        }
        #expect(sShort.skinTempV24DeciC == 341)
        #expect(sShort.spo2CandidatePct == nil)
    }

    @Test("Whoop4SkinTempEstimator prefers v24 frame[76] (0.1 °C, no anchor) over noisy frame[72]")
    func v24SkinTemp76PrimaryPath() throws {
        let baseTs: Int64 = 1_798_505_000
        var samples: [BleSensorSample] = []
        // 40 worn nocturnal samples: frame[76]=343 (34.3 °C), while legacy frame[72]=850 (would give 31.0 °C)
        for i in 0..<40 {
            samples.append(BleSensorSample(
                timestamp: baseTs + Int64(i),
                heartRate: 54,
                skinContact: true,
                skinTempRaw: 850,
                skinTempV24DeciC: 343,
                source: .historical
            ))
        }
        // Off-wrist cool readings (21.2 °C) must be excluded from nocturnal median
        for i in 40..<60 {
            samples.append(BleSensorSample(
                timestamp: baseTs + Int64(i),
                heartRate: 0,
                skinContact: false,
                skinTempRaw: 510,
                skinTempV24DeciC: 212,
                source: .historical
            ))
        }
        let nightC = try #require(Whoop4SkinTempEstimator.estimateNocturnalCelsius(
            from: samples, startUnix: baseTs, endUnix: baseTs + 100, anchorRaw: 900.0
        ))
        #expect(nightC == 34.3)
    }

    @Test("Whoop4SpO2Estimator gates short bursts, aggregates per-window medians, and requires >= 2 locked windows")
    func whoop4Spo2WindowAggregationAndQualityGates() throws {
        let base: Int64 = 1_798_505_000
        var samples: [BleSensorSample] = []

        // Window 1 (short glitch: only 3 seconds -> MUST BE REJECTED)
        for i in 0..<3 {
            samples.append(BleSensorSample(
                timestamp: base + Int64(i), heartRate: 54, skinContact: true, spo2CandidatePct: 82, source: .historical
            ))
        }
        // Window 2 (locked: 6 seconds, median = 95.0)
        for (idx, val) in [94, 95, 95, 95, 96, 95].enumerated() {
            samples.append(BleSensorSample(
                timestamp: base + 1200 + Int64(idx * 2), heartRate: 54, skinContact: true, spo2CandidatePct: val, source: .historical
            ))
        }
        // Single locked window alone must return nil (< 2 windows)
        #expect(Whoop4SpO2Estimator.estimateNocturnalPct(from: samples, startUnix: base, endUnix: base + 4000) == nil)

        // Window 3 (locked: 20 seconds, median = 97.0)
        for i in 0..<20 {
            samples.append(BleSensorSample(
                timestamp: base + 2400 + Int64(i), heartRate: 54, skinContact: true, spo2CandidatePct: 97, source: .historical
            ))
        }
        // Window 4 (locked: 6 seconds, median = 98.0)
        for i in 0..<6 {
            samples.append(BleSensorSample(
                timestamp: base + 3600 + Int64(i), heartRate: 54, skinContact: true, spo2CandidatePct: 98, source: .historical
            ))
        }

        // Windows medians are [95.0, 97.0, 98.0] -> nightly median = 97.0 (not skewed by window 3 having 20 samples)
        let windows = Whoop4SpO2Estimator.extractLockedWindows(from: samples, startUnix: base, endUnix: base + 5000)
        #expect(windows.count == 3)
        let nightPct = try #require(Whoop4SpO2Estimator.estimateNocturnalPct(from: samples, startUnix: base, endUnix: base + 5000))
        #expect(nightPct == 97.0)

        let series = Whoop4SpO2Estimator.series(
            from: samples, window: .hours6, now: Date(timeIntervalSince1970: TimeInterval(base + 4000))
        )
        #expect(series.count == 3)
        #expect(series.map(\.value) == [95.0, 97.0, 98.0])
    }

    @Test("NoopSQLiteStore migrates existing DB and backfills skin_temp_v24_deci_c and spo2_candidate_pct from raw_history")
    func sqliteMigrationBackfillsV24TempAndSpo2() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("noop-v24-mig-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let dbURL = tmpDir.appendingPathComponent("noop.sqlite")

        // 1. Seed a legacy SQLite DB (v2 schema with accel_x/y/z, WITHOUT skin_temp_v24_deci_c or spo2_candidate_pct)
        let frameData = Self.makeV24Frame(
            unix: 1_798_510_000, hr: 55, skinContact: 1, frame72: 880, frame76: 344,
            slot2: 0x0701, slot3: 0x07F2, frame86: 97
        )
        do {
            var handle: OpaquePointer?
            #expect(sqlite3_open_v2(dbURL.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK)
            let db = try #require(handle)
            defer { sqlite3_close_v2(db) }
            let legacySQL = """
            CREATE TABLE ble_samples (
                timestamp INTEGER PRIMARY KEY,
                heart_rate INTEGER NOT NULL,
                rr_json TEXT NOT NULL,
                accel_g REAL, accel_x REAL, accel_y REAL, accel_z REAL,
                skin_contact INTEGER NOT NULL,
                skin_temp_raw INTEGER, spo2_red INTEGER, spo2_ir INTEGER, resp_raw INTEGER,
                source TEXT NOT NULL
            );
            CREATE TABLE raw_history (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                received_at REAL NOT NULL,
                frame BLOB NOT NULL
            );
            INSERT INTO ble_samples (timestamp, heart_rate, rr_json, accel_g, accel_x, accel_y, accel_z, skin_contact, skin_temp_raw, spo2_red, spo2_ir, resp_raw, source)
            VALUES (1798510000, 55, '[]', 1.0, 0.0, 0.0, 1.0, 1, 880, 510, 619, 3073, 'historical');
            """
            #expect(sqlite3_exec(db, legacySQL, nil, nil, nil) == SQLITE_OK)

            var stmt: OpaquePointer?
            #expect(sqlite3_prepare_v2(db, "INSERT INTO raw_history (received_at, frame) VALUES (1798510010, ?1);", -1, &stmt, nil) == SQLITE_OK)
            let s = try #require(stmt)
            frameData.withUnsafeBytes { bytes in
                _ = sqlite3_bind_blob(s, 1, bytes.baseAddress, Int32(bytes.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
            #expect(sqlite3_step(s) == SQLITE_DONE)
            sqlite3_finalize(s)
        }

        // 2. Open with NoopSQLiteStore -> migration adds columns and backfills from raw_history
        let store = NoopSQLiteStore(databaseURL: dbURL)
        let fetched = store.fetchSamples(from: 1_798_509_999, to: 1_798_510_001)
        #expect(fetched.count == 1)
        #expect(fetched[0].skinTempV24DeciC == 344)
        #expect(fetched[0].spo2CandidatePct == 97)
    }

    @Test("LocalBiometricScorer populates nocturnal spo2Percentage and skinTempCelsius from v24 fields")
    func localScorerPopulatesV24Spo2AndSkinTemp() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let midnight = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 0, minute: 0))!
        let refDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12, minute: 0))!
        let dayStart = Int64(midnight.timeIntervalSince1970)

        var samples: [BleSensorSample] = []
        for sec in stride(from: 30 * 60, to: 4 * 3600 + 30 * 60, by: 1) {
            let rr = Int((1100.0 + 55.0 * sin(2.0 * Double.pi * 0.25 * Double(sec))).rounded())
            var spo2: Int? = nil
            // 3 locked 15s SpO2 bursts at 01:00 (95%), 02:00 (96%), 03:00 (98%) -> nightly median 96.0%
            if (3600..<3615).contains(sec) { spo2 = 95 }
            else if (7200..<7215).contains(sec) { spo2 = 96 }
            else if (10800..<10815).contains(sec) { spo2 = 98 }

            samples.append(BleSensorSample(
                timestamp: dayStart + Int64(sec),
                heartRate: 54,
                rrIntervalsMs: [rr],
                accelMagnitudeG: 1.0,
                accelX: 0.01, accelY: 0.02, accelZ: 0.999,
                skinContact: true,
                skinTempRaw: 850,
                skinTempV24DeciC: 343,
                spo2CandidatePct: spo2,
                source: .historical
            ))
        }

        let dataset = LocalBiometricScorer.buildDataset(
            from: samples,
            profile: WhoopProfile(userId: 1, email: "", firstName: "Alex", lastName: ""),
            bodyMeasurement: WhoopBodyMeasurement(heightMeter: 1.78, weightKilogram: 72, maxHeartRate: 199),
            referenceDate: refDate
        )
        let recScore = try #require(dataset.recoveries.last?.score)
        #expect(recScore.skinTempCelsius == 34.3)
        #expect(recScore.spo2Percentage == 96.0)
        #expect(recScore.spo2IsCandidateEstimate == true)
    }

    @Test("Candidate SpO2 estimate (e.g. 92%) never triggers health monitor alerts or coach illness risk")
    func candidateSpo2ExcludedFromHealthAlertsAndIllnessRisk() throws {
        let candidateScore = WhoopRecoveryScore(
            userCalibrating: false,
            recoveryScore: 72,
            restingHeartRate: 54,
            hrvRmssdMilli: 65,
            spo2Percentage: 92.0,
            skinTempCelsius: 34.3,
            spo2IsCandidateEstimate: true
        )
        let validatedScore = WhoopRecoveryScore(
            userCalibrating: false,
            recoveryScore: 72,
            restingHeartRate: 54,
            hrvRmssdMilli: 65,
            spo2Percentage: 92.0,
            skinTempCelsius: 34.3,
            spo2IsCandidateEstimate: false
        )
        #expect(candidateScore.validatedSpo2Percentage == nil)
        #expect(validatedScore.validatedSpo2Percentage == 92.0)

        let makeSnapshot: (WhoopRecoveryScore) -> DashboardSnapshot = { score in
            let rec = WhoopRecovery(
                cycleId: 1, sleepId: "s1", userId: 1,
                createdAt: "2026-12-30T07:00:00+01:00", updatedAt: "2026-12-30T07:00:00+01:00",
                scoreState: .scored, score: score
            )
            let cycle = WhoopCycle(
                id: 1, userId: 1,
                createdAt: "2026-12-30T07:00:00+01:00", updatedAt: "2026-12-30T07:00:00+01:00",
                start: "2026-12-30T00:00:00+01:00", end: "2026-12-30T12:00:00+01:00",
                timezoneOffset: "+01:00", scoreState: .scored,
                score: WhoopCycleScore(strain: 8.0, kilojoules: 6500, averageHeartRate: 64, maxHeartRate: 135)
            )
            let dataset = WhoopDataset(
                source: .bluetooth,
                generatedAt: "2026-12-30T07:00:00+01:00",
                profile: WhoopProfile(userId: 1, email: "", firstName: "Alex", lastName: ""),
                bodyMeasurement: WhoopBodyMeasurement(heightMeter: 1.78, weightKilogram: 72, maxHeartRate: 199),
                cycles: [cycle], recoveries: [rec], sleeps: [], workouts: []
            )
            return NoopAnalyticsEngine.buildSnapshot(dataset: dataset, journal: [:], scenario: .balanced)
        }

        // 1. HealthMonitor must NOT include a SpO2 warning/alert for candidate 92%
        let candSnap = makeSnapshot(candidateScore)
        #expect(!candSnap.healthMonitor.contains(where: { $0.kind == .spo2 }))
        #expect(candSnap.baselines.avgSpo2 == 0)

        // Validated 92% MUST still produce a SpO2 .alert
        let valSnap = makeSnapshot(validatedScore)
        let valSpo2Metric = try #require(valSnap.healthMonitor.first(where: { $0.kind == .spo2 }))
        #expect(valSpo2Metric.status == .alert)

        // 2. CoachTelemetryBuilder must NOT trigger an illness flag for candidate 92%
        let candTelemetry = CoachTelemetryBuilder.build(
            snapshot: candSnap, selectedDate: candSnap.latestDay.date, athleteMemory: []
        )
        #expect(!candTelemetry.illnessTriggers.contains(where: { $0.contains("SpO2") }))

        let valTelemetry = CoachTelemetryBuilder.build(
            snapshot: valSnap, selectedDate: valSnap.latestDay.date, athleteMemory: []
        )
        #expect(valTelemetry.illnessTriggers.contains(where: { $0.contains("SpO2") }))
    }

    @Test("Decoder and SpO2 boundaries: 69/70/100/101, zero slots, gap 60 vs 61s, duplicates, and resumable SQLite backfill")
    func boundaryParityAndResumableBackfill() throws {
        // Decoder boundaries: 69 & 101 rejected; 70 & 100 accepted; 0x0000/0x0000 slots rejected; temp 99/551 rejected
        let cases: [(Int, UInt16, UInt16, UInt8, Int?, Int?)] = [
            (99,  0x0701, 0x07F2, 70,  nil, 70),
            (100, 0x0701, 0x07F2, 100, 100, 100),
            (550, 0x0701, 0x07F2, 69,  550, nil),
            (551, 0x0701, 0x07F2, 101, nil, nil),
            (343, 0x0000, 0x0000, 96,  343, nil),
        ]
        for (idx, c) in cases.enumerated() {
            let raw = Self.makeV24Frame(
                unix: UInt32(1_798_520_000 + idx), frame76: UInt16(c.0),
                slot2: c.1, slot3: c.2, frame86: c.3
            )
            let parsed = try #require(Whoop4Frame.validateAndParse(raw))
            guard case .historicalRecord(let s) = Whoop4Decoder.decode(frame: parsed) else {
                Issue.record("Expected historicalRecord")
                return
            }
            #expect(s.skinTempV24DeciC == c.4)
            #expect(s.spo2CandidatePct == c.5)
        }

        // Exact gap == 60s stays in 1 window; gap == 61s splits; duplicate ts doesn't double-count; 95.5 half-away tie
        let base: Int64 = 1_798_530_000
        var samples: [BleSensorSample] = []
        for (i, v) in [94, 95, 95, 96, 97].enumerated() {
            samples.append(BleSensorSample(timestamp: base + Int64(i * 60), heartRate: 54, skinContact: true, spo2CandidatePct: v, source: .historical))
        }
        // Duplicate timestamp at base
        samples.append(BleSensorSample(timestamp: base, heartRate: 54, skinContact: true, spo2CandidatePct: 94, source: .historical))
        let w2Start = base + 4 * 60 + 61
        for (i, v) in [95, 96, 96, 96, 97].enumerated() {
            samples.append(BleSensorSample(timestamp: w2Start + Int64(i), heartRate: 54, skinContact: true, spo2CandidatePct: v, source: .historical))
        }
        // 4 worn + 1 off-wrist sample -> must be rejected (< 5 worn samples)
        let w3Start = w2Start + 1200
        for i in 0..<5 {
            samples.append(BleSensorSample(timestamp: w3Start + Int64(i), heartRate: i < 4 ? 54 : 0, skinContact: true, spo2CandidatePct: 88, source: .historical))
        }
        let wins = Whoop4SpO2Estimator.extractLockedWindows(from: samples, startUnix: base, endUnix: w3Start + 100)
        #expect(wins.count == 2)
        #expect(Whoop4SpO2Estimator.estimateNocturnalPct(from: samples, startUnix: base, endUnix: w3Start + 100) == 95.5)

        // Resumable SQLite backfill: even if columns ALREADY exist, missing v24_backfill_done flag triggers backfill!
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("noop-v24-resume-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let dbURL = tmpDir.appendingPathComponent("noop.sqlite")
        let frameData = Self.makeV24Frame(
            unix: 1_798_540_000, frame76: 345, slot2: 0x0701, slot3: 0x07F2, frame86: 98
        )
        do {
            var handle: OpaquePointer?
            #expect(sqlite3_open_v2(dbURL.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK)
            let db = try #require(handle)
            defer { sqlite3_close_v2(db) }
            // Columns exist (as if interrupted after ALTER TABLE), but derived fields are NULL and schema_meta flag absent
            let sql = """
            CREATE TABLE ble_samples (
                timestamp INTEGER PRIMARY KEY, heart_rate INTEGER NOT NULL, rr_json TEXT NOT NULL,
                accel_g REAL, accel_x REAL, accel_y REAL, accel_z REAL, skin_contact INTEGER NOT NULL,
                skin_temp_raw INTEGER, skin_temp_v24_deci_c INTEGER, spo2_red INTEGER, spo2_ir INTEGER,
                spo2_candidate_pct INTEGER, resp_raw INTEGER, source TEXT NOT NULL
            );
            CREATE TABLE raw_history (id INTEGER PRIMARY KEY AUTOINCREMENT, received_at REAL NOT NULL, frame BLOB NOT NULL);
            INSERT INTO ble_samples VALUES (1798540000, 54, '[]', 1.0, 0, 0, 1, 1, 880, NULL, 510, 619, NULL, 3073, 'historical');
            """
            #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
            var stmt: OpaquePointer?
            #expect(sqlite3_prepare_v2(db, "INSERT INTO raw_history (received_at, frame) VALUES (1798540010, ?1);", -1, &stmt, nil) == SQLITE_OK)
            let s = try #require(stmt)
            frameData.withUnsafeBytes { bytes in
                _ = sqlite3_bind_blob(s, 1, bytes.baseAddress, Int32(bytes.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
            #expect(sqlite3_step(s) == SQLITE_DONE)
            sqlite3_finalize(s)
        }
        let store = NoopSQLiteStore(databaseURL: dbURL)
        let fetched = store.fetchSamples(from: 1_798_539_999, to: 1_798_540_001)
        #expect(fetched.count == 1)
        #expect(fetched[0].skinTempV24DeciC == 345)
        #expect(fetched[0].spo2CandidatePct == 98)
    }
}
