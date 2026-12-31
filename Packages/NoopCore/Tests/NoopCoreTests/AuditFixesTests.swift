import Foundation
import SQLite3
import Testing
@testable import NoopCore

@Suite("Audit Fixes — Battery Event, Strain Target, Coach Today Context, NoData, Backfill, Banister")
struct AuditFixesTests {

    @Test("Decodes WHOOP 4.0 proprietary EVENT #3 (BATTERY_LEVEL) to accurate percent")
    func decodesWhoop4BatteryLevelEvent() throws {
        // Real WHOOP 4.0 EVENT #3 payload layout: 10 header bytes + u16le tenths at payload offset 10 (frame byte 17)
        // 0x03C9 LE = 969 -> 96.9%
        var payload = Data([0x00, 0xB7, 0x06, 0x34, 0x6B, 0xF0, 0x03, 0x14, 0x00, 0x02])
        payload.append(contentsOf: [0xC9, 0x03, 0x00, 0x00, 0x03, 0x11, 0x00, 0x00, 0x01, 0x01])
        let wire = Whoop4Frame.encode(packetType: 0x30, seq: 0x22, cmd: 3, payload: payload)
        let frame = try #require(Whoop4Frame.validateAndParse(wire))
        let packet = Whoop4Decoder.decode(frame: frame)
        #expect(packet == .batteryLevel(percent: 96.9))
    }

    @Test("Clamps WHOOP 4.0 EVENT #3 battery tenths slightly above 1000 to 100.0%")
    func clampsBatteryEventOver1000() throws {
        var payload = Data(repeating: 0, count: 12)
        // 1015 tenths -> clamped to 100.0
        payload[10] = UInt8(1015 & 0xFF)
        payload[11] = UInt8(1015 >> 8)
        let wire = Whoop4Frame.encode(packetType: 0x30, seq: 1, cmd: 3, payload: payload)
        let frame = try #require(Whoop4Frame.validateAndParse(wire))
        #expect(Whoop4Decoder.decode(frame: frame) == .batteryLevel(percent: 100.0))
    }

    @Test("Non-battery WHOOP 4.0 events stay .event")
    func ignoresOtherEventNumbers() throws {
        let payload = Data(repeating: 0x11, count: 16)
        let wire = Whoop4Frame.encode(packetType: 0x30, seq: 2, cmd: 12, payload: payload)
        let frame = try #require(Whoop4Frame.validateAndParse(wire))
        #expect(Whoop4Decoder.decode(frame: frame) == .event(number: 12, raw: payload))
    }

    @Test("Real-data Coach prompt always includes today's steps, stepGoal, and metrics even when viewing yesterday")
    func coachRealDataIncludesTodayWhenViewingYesterday() {
        let profile = WhoopProfile(userId: 1, email: "", firstName: "Alex", lastName: "")
        let body = WhoopBodyMeasurement(heightMeter: 1.78, weightKilogram: 72, maxHeartRate: 199)
        let cycleYesterday = WhoopCycle(
            id: 1, userId: 1, createdAt: "2026-12-28T07:00:00Z", updatedAt: "2026-12-28T23:00:00Z",
            start: "2026-12-28T07:00:00Z", end: "2026-12-28T23:59:00Z", timezoneOffset: "+01:00",
            scoreState: .scored,
            score: WhoopCycleScore(strain: 9.6, kilojoules: 10_000, averageHeartRate: 78, maxHeartRate: 173)
        )
        let recYesterday = WhoopRecovery(
            cycleId: 1, sleepId: "s1", userId: 1, createdAt: "2026-12-28T07:00:00Z", updatedAt: "2026-12-28T07:00:00Z",
            scoreState: .scored,
            score: WhoopRecoveryScore(userCalibrating: false, recoveryScore: 67, restingHeartRate: 62, hrvRmssdMilli: 84.2, spo2Percentage: nil, skinTempCelsius: nil)
        )
        let cycleToday = WhoopCycle(
            id: 2, userId: 1, createdAt: "2026-12-29T07:00:00Z", updatedAt: "2026-12-29T19:00:00Z",
            start: "2026-12-29T07:00:00Z", end: nil, timezoneOffset: "+01:00",
            scoreState: .scored,
            score: WhoopCycleScore(strain: 12.8, kilojoules: 14_000, averageHeartRate: 79, maxHeartRate: 145)
        )
        let recToday = WhoopRecovery(
            cycleId: 2, sleepId: "s2", userId: 1, createdAt: "2026-12-29T07:00:00Z", updatedAt: "2026-12-29T07:00:00Z",
            scoreState: .scored,
            score: WhoopRecoveryScore(userCalibrating: false, recoveryScore: 47, restingHeartRate: 51, hrvRmssdMilli: 43.0, spo2Percentage: nil, skinTempCelsius: nil)
        )
        let dataset = WhoopDataset(
            source: .bluetooth, scenario: nil, generatedAt: "2026-12-29T19:00:00Z",
            profile: profile, bodyMeasurement: body,
            cycles: [cycleYesterday, cycleToday],
            recoveries: [recYesterday, recToday],
            sleeps: [], workouts: []
        )
        let snapshot = NoopAnalyticsEngine.buildSnapshot(dataset: dataset, journal: [:], scenario: .balanced)
        let phone = CoachPhoneData(
            steps: ["2026-12-28": 11_169, "2026-12-29": 14_897],
            stepGoal: 10_000
        )

        let prompt = AppLanguage.$override.withValue(.english) {
            NoopCoachService().buildSystemPrompt(
                snapshot: snapshot,
                selectedDate: "2026-12-28",
                phone: phone,
                today: "2026-12-29"
            )
        }

        #expect(prompt.contains("=== SELECTED DAY (2026-12-28) ==="))
        #expect(prompt.contains("=== TODAY (2026-12-29) ==="))
        #expect(prompt.contains("14897 (daily goal: 10000)"))
        #expect(prompt.contains("Strain: 12.8 / 21"))
        #expect(prompt.contains("Recovery: 47%"))
        #expect(prompt.contains("Strain target: 11.0–14.0"))
        #expect(prompt.contains("Strain target: 7.5–10.5"))
    }

    @Test("pageLine lets general questions cover the whole day instead of locking to Nutrition")
    func pageLineAllowsHolisticAnswers() {
        let frLine = AppLanguage.$override.withValue(.french) { NoopCoachService.pageLine(.nutrition) }
        #expect(frLine.contains("Nutrition"))
        #expect(frLine.contains("ensemble de la journée"))
        #expect(!frLine.contains("si elle est vague, elle porte sur cette page"))

        let enLine = AppLanguage.$override.withValue(.english) { NoopCoachService.pageLine(.nutrition) }
        #expect(enLine.contains("Nutrition"))
        #expect(enLine.contains("whole day"))
    }

    @Test("SleepStagerV2Port reports nocturnal off-wrist gap as noData instead of fabricating Light sleep")
    func sleepStagerV2ReportsNocturnalOffWristAsNoData() throws {
        // 2026-12-29 00:00:00 UTC
        let dayStart: Int64 = 1_798_502_400
        let nightStart = dayStart - 30 * 60       // 23:30
        let nightEnd = dayStart + 6 * 3600 + 30 * 60 // 06:30 (7h total)
        let gapStart = dayStart + 3 * 3600        // 03:00
        let gapEnd = gapStart + 18 * 60           // 03:18 (18 min off-wrist)

        func makeNightSamples(cutout: Bool) -> [BleSensorSample] {
            var out: [BleSensorSample] = []
            out.reserveCapacity(Int(nightEnd - nightStart))
            for ts in stride(from: nightStart, to: nightEnd, by: 1) {
                let isOffWrist = cutout && ts >= gapStart && ts < gapEnd
                let hr = 52 + Int(sin(Double(ts - nightStart) / 900.0) * 3.0)
                out.append(BleSensorSample(
                    timestamp: ts,
                    heartRate: hr,
                    rrIntervalsMs: [1100],
                    accelMagnitudeG: 1.0,
                    accelX: 0.01,
                    accelY: 0.02,
                    accelZ: 0.999,
                    skinContact: !isOffWrist,
                    source: .historical
                ))
            }
            return out
        }

        let intact = try #require(SleepStagerV2Port.detectPrimarySleep(
            in: makeNightSamples(cutout: false),
            dayStartUnix: dayStart,
            maxUserHR: 199
        ))
        let withGap = try #require(SleepStagerV2Port.detectPrimarySleep(
            in: makeNightSamples(cutout: true).filter(\.skinContact),
            dayStartUnix: dayStart,
            maxUserHR: 199
        ))

        #expect(intact.stageSummary.totalNoDataTimeMilli == 0)
        // 18 min off-wrist gap must be reported as ~18 min noData (not absorbed into Light sleep)
        #expect(withGap.stageSummary.totalNoDataTimeMilli >= 16 * 60_000)
        #expect(withGap.stageSummary.totalNoDataTimeMilli <= 20 * 60_000)
        // Exact time accounting: asleep + awake + noData == inBed
        let sumMilli = withGap.stageSummary.totalAsleepMilli
            + withGap.stageSummary.totalAwakeTimeMilli
            + withGap.stageSummary.totalNoDataTimeMilli
        #expect(sumMilli == withGap.stageSummary.totalInBedTimeMilli)
        // Asleep time drops by at least 15 minutes compared to the intact night
        #expect(intact.stageSummary.totalAsleepMilli - withGap.stageSummary.totalAsleepMilli >= 15 * 60_000)
        // No segment may span across the middle of the off-wrist gap
        let gapMid = (gapStart + gapEnd) / 2
        let spansGap = withGap.stageSegments.contains { $0.startUnix < gapMid && $0.endUnix > gapMid }
        #expect(!spansGap)
    }

    @Test("NoopSQLiteStore paginates 3D accel backfill cleanly across > 2000 raw_history rows")
    func sqliteBackfillPaginatesBeyondBatchSize() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("noop-backfill-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let dbURL = tmpDir.appendingPathComponent("legacy.sqlite")

        // Create a legacy v1 schema WITHOUT accel_x/accel_y/accel_z and insert 2,050 raw v24 frames
        var rawDB: OpaquePointer?
        #expect(sqlite3_open_v2(dbURL.path, &rawDB, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK)
        let handle = try #require(rawDB)
        let legacySQL = """
        CREATE TABLE ble_samples (
            timestamp INTEGER PRIMARY KEY, heart_rate INTEGER NOT NULL, rr_json TEXT NOT NULL,
            accel_g REAL, skin_contact INTEGER NOT NULL, skin_temp_raw INTEGER,
            spo2_red INTEGER, spo2_ir INTEGER, resp_raw INTEGER, source TEXT NOT NULL
        );
        CREATE TABLE raw_history (
            id INTEGER PRIMARY KEY AUTOINCREMENT, received_at REAL NOT NULL, frame BLOB NOT NULL
        );
        """
        #expect(sqlite3_exec(handle, legacySQL, nil, nil, nil) == SQLITE_OK)
        #expect(sqlite3_exec(handle, "BEGIN IMMEDIATE;", nil, nil, nil) == SQLITE_OK)

        var insertStmt: OpaquePointer?
        #expect(sqlite3_prepare_v2(handle, "INSERT INTO raw_history (received_at, frame) VALUES (?, ?);", -1, &insertStmt, nil) == SQLITE_OK)
        let stmt = try #require(insertStmt)
        let baseTs: UInt32 = 1_798_500_000
        let totalRows = 2_050

        for i in 0..<totalRows {
            let ts = baseTs + UInt32(i)
            var payload = Data(repeating: 0, count: 80)
            // v24 historical payload: ts at payload offset 4 (frame byte 11), HR at 14 (frame 21),
            // gravity floats at 33..44 (frame 40..51), skin_contact at 48 (frame 55)
            payload[4] = UInt8(ts & 0xFF)
            payload[5] = UInt8((ts >> 8) & 0xFF)
            payload[6] = UInt8((ts >> 16) & 0xFF)
            payload[7] = UInt8((ts >> 24) & 0xFF)
            payload[14] = 62
            var gx: Float = 0.12
            var gy: Float = -0.34
            var gz: Float = 0.93
            withUnsafeBytes(of: &gx) { payload.replaceSubrange(33..<37, with: $0) }
            withUnsafeBytes(of: &gy) { payload.replaceSubrange(37..<41, with: $0) }
            withUnsafeBytes(of: &gz) { payload.replaceSubrange(41..<45, with: $0) }
            payload[48] = 1
            let wire = Whoop4Frame.encode(packetType: 0x2F, seq: 24, cmd: UInt8(i & 0xFF), payload: payload)

            sqlite3_reset(stmt)
            sqlite3_bind_double(stmt, 1, Double(ts))
            wire.withUnsafeBytes { buf in
                _ = sqlite3_bind_blob(stmt, 2, buf.baseAddress, Int32(wire.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
            #expect(sqlite3_step(stmt) == SQLITE_DONE)
        }
        sqlite3_finalize(stmt)
        #expect(sqlite3_exec(handle, "COMMIT;", nil, nil, nil) == SQLITE_OK)
        sqlite3_close_v2(handle)

        // Open with NoopSQLiteStore -> triggers migration + paginated 2,000-row backfill
        let store = NoopSQLiteStore(databaseURL: dbURL)
        let loaded = store.fetchSamples(from: Int64(baseTs) - 1, to: Int64(baseTs) + Int64(totalRows) + 1)
        #expect(loaded.count == totalRows)
        #expect(loaded.first?.accelX != nil)
        #expect(loaded.last?.accelZ != nil)
        if let lastX = loaded.last?.accelX, let lastZ = loaded.last?.accelZ {
            #expect(abs(lastX - 0.12) < 0.002)
            #expect(abs(lastZ - 0.93) < 0.002)
        }
    }

    @Test("Detected workout strain uses unified Banister scale and never exceeds daily Banister cycle strain")
    func workoutStrainMatchesBanisterScale() throws {
        // 2026-12-29 08:00..12:00 UTC with a 35-minute hard running bout at 10:00..10:35
        let dayStart: Int64 = 1_798_502_400
        let startTs = dayStart + 8 * 3600
        let endTs = dayStart + 12 * 3600
        let workoutStart = dayStart + 10 * 3600
        let workoutEnd = workoutStart + 35 * 60

        var samples: [BleSensorSample] = []
        samples.reserveCapacity(Int(endTs - startTs))
        for ts in stride(from: startTs, to: endTs, by: 1) {
            let inWorkout = ts >= workoutStart && ts < workoutEnd
            let hr = inWorkout ? 162 : 68
            let osc = inWorkout ? (ts % 2 == 0 ? 0.35 : -0.35) : 0.0
            samples.append(BleSensorSample(
                timestamp: ts,
                heartRate: hr,
                rrIntervalsMs: [inWorkout ? 370 : 880],
                accelMagnitudeG: 1.0 + abs(osc),
                accelX: osc,
                accelY: 0.0,
                accelZ: 1.0,
                skinContact: true,
                source: .historical
            ))
        }

        let dataset = LocalBiometricScorer.buildDataset(
            from: samples,
            profile: WhoopProfile(userId: 1, email: "", firstName: "Alex", lastName: ""),
            bodyMeasurement: WhoopBodyMeasurement(heightMeter: 1.78, weightKilogram: 72, maxHeartRate: 199),
            referenceDate: Date(timeIntervalSince1970: TimeInterval(endTs))
        )
        let workout = try #require(dataset.workouts.first)
        let workoutStrain = try #require(workout.score?.strain)
        let cycleStrain = try #require(dataset.cycles.first?.score?.strain)

        let workoutBout = samples.filter { $0.timestamp >= workoutStart && $0.timestamp < workoutEnd }
        let expectedBanister = try #require(BanisterStrain.computeWhoopScale(
            samples: workoutBout,
            maxHeartRate: 199.0,
            restingHeartRate: 56.0
        ))
        #expect(abs(workoutStrain - expectedBanister) <= 0.2)
        #expect(workoutStrain <= cycleStrain)
    }

    @Test("Coach asksAboutToday and visual/local fallback never label yesterday's figures as today")
    func coachVisualAndLocalFallbackRespectTodayVsSelectedDate() async {
        #expect(NoopCoachService.asksAboutToday("Où j'en suis aujourd'hui ?"))
        #expect(NoopCoachService.asksAboutToday("How am I doing today?"))
        #expect(!NoopCoachService.asksAboutToday("Comment était ma nuit d'hier ?"))
        #expect(!NoopCoachService.asksAboutToday("What happened yesterday?"))

        // Visual instructions warn the LLM when visualData.date != today
        let yesterdayVisuals = CoachVisualData(
            series: [.recovery: [TrendPoint(date: "2026-12-28", value: 67)]],
            date: "2026-12-28"
        )
        let instructions = AppLanguage.$override.withValue(.english) {
            CoachAnswerStyle.instructions(yesterdayVisuals, today: "2026-12-29")
        }
        #expect(instructions.contains("2026-12-28"))
        #expect(instructions.contains("2026-12-29"))

        // Local engine resolves "aujourd'hui" to today (2026-12-29) even when selectedDate is 2026-12-28,
        // and withholds mismatched visuals when visualData.date is 2026-12-28.
        let profile = WhoopProfile(userId: 1, email: "", firstName: "Alex", lastName: "")
        let body = WhoopBodyMeasurement(heightMeter: 1.78, weightKilogram: 72, maxHeartRate: 199)
        let recYesterday = WhoopRecovery(
            cycleId: 1, sleepId: "s1", userId: 1, createdAt: "2026-12-28T07:00:00Z", updatedAt: "2026-12-28T07:00:00Z",
            scoreState: .scored,
            score: WhoopRecoveryScore(userCalibrating: false, recoveryScore: 85, restingHeartRate: 52, hrvRmssdMilli: 80.0, spo2Percentage: nil, skinTempCelsius: nil)
        )
        let recToday = WhoopRecovery(
            cycleId: 2, sleepId: "s2", userId: 1, createdAt: "2026-12-29T07:00:00Z", updatedAt: "2026-12-29T07:00:00Z",
            scoreState: .scored,
            score: WhoopRecoveryScore(userCalibrating: false, recoveryScore: 25, restingHeartRate: 62, hrvRmssdMilli: 35.0, spo2Percentage: nil, skinTempCelsius: nil)
        )
        let dataset = WhoopDataset(
            source: .bluetooth, scenario: nil, generatedAt: "2026-12-29T19:00:00Z",
            profile: profile, bodyMeasurement: body,
            cycles: [], recoveries: [recYesterday, recToday], sleeps: [], workouts: []
        )
        let snapshot = NoopAnalyticsEngine.buildSnapshot(dataset: dataset, journal: [:], scenario: .balanced)
        let nutrition = CoachNutritionContext(
            today: "2026-12-29", targets: nil, days: [], todayEntries: [], burnedToday: nil, weightKilograms: nil
        )

        let reply = await NoopCoachService().reply(
            userMessage: "How am I doing today?",
            history: [],
            snapshot: snapshot,
            selectedDate: "2026-12-28",
            apiKey: nil,
            nutrition: nutrition,
            phone: CoachPhoneData(steps: ["2026-12-29": 12_000]),
            visualData: yesterdayVisuals
        )
        // Must NOT attach 2026-12-28 visual cards onto a reply answering about 2026-12-29
        #expect(reply.visuals == nil)
        // Must reflect today's red recovery (25%), not yesterday's green recovery (85%)
        #expect(reply.content.lowercased().contains("rest") || reply.content.lowercased().contains("recover") || reply.content.lowercased().contains("light"))
    }

    @Test("EVENT #3 rejects truncated and out-of-range battery payloads instead of emitting bogus percent")
    func batteryEventRejectsTruncatedAndOutOfRangePayloads() throws {
        // Too short (< 12 bytes) -> stays raw .event
        let shortPayload = Data(repeating: 0x05, count: 10)
        let shortFrame = try #require(Whoop4Frame.validateAndParse(
            Whoop4Frame.encode(packetType: 0x30, seq: 1, cmd: 3, payload: shortPayload)
        ))
        #expect(Whoop4Decoder.decode(frame: shortFrame) == .event(number: 3, raw: shortPayload))

        // Zero tenths -> stays raw .event
        let zeroPayload = Data(repeating: 0, count: 12)
        let zeroFrame = try #require(Whoop4Frame.validateAndParse(
            Whoop4Frame.encode(packetType: 0x30, seq: 2, cmd: 3, payload: zeroPayload)
        ))
        #expect(Whoop4Decoder.decode(frame: zeroFrame) == .event(number: 3, raw: zeroPayload))

        // Way above 1050 tenths (2000 = 200%) -> stays raw .event
        var highPayload = Data(repeating: 0, count: 12)
        highPayload[10] = UInt8(2000 & 0xFF)
        highPayload[11] = UInt8(2000 >> 8)
        let highFrame = try #require(Whoop4Frame.validateAndParse(
            Whoop4Frame.encode(packetType: 0x30, seq: 3, cmd: 3, payload: highPayload)
        ))
        #expect(Whoop4Decoder.decode(frame: highFrame) == .event(number: 3, raw: highPayload))
    }

    @Test("BleSensorSample.at(_:) preserves 3D gravity axes when retiming live samples")
    func bleSensorSampleAtPreserves3DGravity() {
        let original = BleSensorSample(
            timestamp: 1_798_500_000,
            heartRate: 64,
            rrIntervalsMs: [940],
            accelMagnitudeG: 1.01,
            accelX: 0.11,
            accelY: -0.22,
            accelZ: 0.97,
            skinContact: true,
            source: .realtime
        )
        let retimed = original.at(1_798_500_042)
        #expect(retimed.timestamp == 1_798_500_042)
        #expect(retimed.accelX == 0.11)
        #expect(retimed.accelY == -0.22)
        #expect(retimed.accelZ == 0.97)
        #expect(retimed.heartRate == 64)
        #expect(retimed.rrIntervalsMs == [940])
    }

    @Test("BleSensorSample.at(_:) keeps the strap's own sleep state")
    func bleSensorSampleAtKeepsStrapSleepState() {
        let original = BleSensorSample(timestamp: 1_798_500_000, heartRate: 52, strapSleepState: 2, source: .historical)
        #expect(original.at(1_798_500_042).strapSleepState == 2)
    }

    @Test("NoopAnalyticsEngine.strainTarget covers all 5 recalibrated recovery tiers and boundaries")
    func strainTargetCoversAllRecoveryBoundaries() {
        let cases: [(Double, Double, Double)] = [
            (100.0, 13.0, 16.0),
            (85.0, 13.0, 16.0),
            (84.9, 11.0, 14.0),
            (67.0, 11.0, 14.0),
            (66.9, 9.5, 12.5),
            (50.0, 9.5, 12.5),
            (49.9, 7.5, 10.5),
            (34.0, 7.5, 10.5),
            (33.9, 0.0, 7.5),
            (0.0, 0.0, 7.5),
        ]
        for (recovery, expMin, expMax) in cases {
            let target = NoopAnalyticsEngine.strainTarget(for: recovery)
            #expect(target.min == expMin)
            #expect(target.max == expMax)
        }
    }

    @Test("BanisterStrain guards insufficient data, invalid HR reserve, caps gaps and max strain at 21.0")
    func banisterStrainEdgeCasesAndGapCap() throws {
        let baseTs: Int64 = 1_798_500_000
        // Too few samples / too short span -> nil
        let short = (0..<15).map { i in
            BleSensorSample(timestamp: baseTs + Int64(i * 10), heartRate: 140, source: .historical)
        }
        #expect(BanisterStrain.computeWhoopScale(samples: short, maxHeartRate: 199, restingHeartRate: 55) == nil)

        // Invalid HR reserve (maxHR <= RHR + 10) -> nil
        let validCount = (0..<650).map { i in
            BleSensorSample(timestamp: baseTs + Int64(i), heartRate: 140, source: .historical)
        }
        #expect(BanisterStrain.computeWhoopScale(samples: validCount, maxHeartRate: 65, restingHeartRate: 55) == nil)

        // HR <= RHR everywhere -> 0.0
        let belowRest = (0..<650).map { i in
            BleSensorSample(timestamp: baseTs + Int64(i), heartRate: 50, source: .historical)
        }
        #expect(BanisterStrain.computeWhoopScale(samples: belowRest, maxHeartRate: 199, restingHeartRate: 55) == 0.0)

        // Large 4-hour gap between two 20-sample clusters must be capped at maxSampleGapMin (2 min),
        // not treated as 4 hours of sustained 160 bpm effort
        var gapped: [BleSensorSample] = []
        for i in 0..<20 {
            gapped.append(BleSensorSample(timestamp: baseTs + Int64(i * 5), heartRate: 160, source: .historical))
        }
        for i in 0..<20 {
            gapped.append(BleSensorSample(timestamp: baseTs + 4 * 3600 + Int64(i * 5), heartRate: 160, source: .historical))
        }
        let gappedStrain = try #require(BanisterStrain.computeWhoopScale(samples: gapped, maxHeartRate: 199, restingHeartRate: 55))
        #expect(gappedStrain > 0.0)
        #expect(gappedStrain < 6.0)

        // Extreme sustained max HR over 12h must stay finite and capped <= 21.0
        let extreme = (0..<43_200).map { i in
            BleSensorSample(timestamp: baseTs + Int64(i), heartRate: 199, source: .historical)
        }
        let extremeStrain = try #require(BanisterStrain.computeWhoopScale(samples: extreme, maxHeartRate: 199, restingHeartRate: 55))
        #expect(extremeStrain.isFinite)
        #expect(extremeStrain <= 21.0)
        #expect(extremeStrain >= 18.0)

        // Female coefficient produces valid finite strain
        let femaleStrain = try #require(BanisterStrain.computeWhoopScale(samples: validCount, maxHeartRate: 199, restingHeartRate: 55, isFemale: true))
        #expect(femaleStrain.isFinite && femaleStrain > 0.0 && femaleStrain <= 21.0)
    }

    @Test("SleepStagerV2Port preserves high-HR short wake, rejects short pre-midnight nap, and does not bridge >20m gap")
    func sleepStagerV2EdgeCasesAndFallback() throws {
        let dayStart: Int64 = 1_798_502_400 // 2026-12-29 00:00:00 UTC

        // 1. Pre-midnight nap only (20:30 -> 22:30 = 2h < 3h minPreMidnightSec) must be rejected
        let napStart = dayStart - 3 * 3600 - 30 * 60
        let napEnd = dayStart - 1 * 3600 - 30 * 60
        let napSamples = (napStart..<napEnd).map { ts in
            BleSensorSample(
                timestamp: ts, heartRate: 52, rrIntervalsMs: [1150],
                accelMagnitudeG: 1.0, accelX: 0.01, accelY: 0.02, accelZ: 0.999,
                skinContact: true, source: .historical
            )
        }
        #expect(SleepStagerV2Port.detectPrimarySleep(in: napSamples, dayStartUnix: dayStart, maxUserHR: 199) == nil)

        // 2. High-HR short wake (60 s with HR 88 >= RHR + 20 and large 3D motion) must stay .awake (not smoothed)
        let nStart = dayStart
        let nEnd = dayStart + 6 * 3600
        let wakeStart = dayStart + 3 * 3600
        let wakeEnd = wakeStart + 60
        var highHRWakeSamples: [BleSensorSample] = []
        highHRWakeSamples.reserveCapacity(Int(nEnd - nStart))
        for ts in nStart..<nEnd {
            let isWake = ts >= wakeStart && ts < wakeEnd
            let hr = isWake ? 92 : (50 + Int(sin(Double(ts - nStart) / 600.0) * 2.0))
            let ax = isWake ? (ts % 2 == 0 ? 0.65 : -0.55) : 0.01
            let ay = isWake ? 0.45 : 0.02
            let az = isWake ? 0.60 : 0.999
            highHRWakeSamples.append(BleSensorSample(
                timestamp: ts, heartRate: hr, rrIntervalsMs: [60_000 / hr],
                accelMagnitudeG: 1.0, accelX: ax, accelY: ay, accelZ: az,
                skinContact: true, source: .historical
            ))
        }
        let highHRRes = try #require(SleepStagerV2Port.detectPrimarySleep(
            in: highHRWakeSamples, dayStartUnix: dayStart, maxUserHR: 199
        ))
        let keptWakeNear3am = highHRRes.stageSegments.contains { seg in
            seg.stage == .awake && seg.startUnix <= wakeEnd + 30 && seg.endUnix >= wakeStart - 30
        }
        #expect(keptWakeNear3am)

        // 3. Off-wrist gap > 20 min (30 min gap at 03:00..03:30) must NOT be bridged into one 6h episode
        let longGapStart = dayStart + 3 * 3600
        let longGapEnd = longGapStart + 30 * 60
        let splitSamples = (nStart..<nEnd).compactMap { ts -> BleSensorSample? in
            if ts >= longGapStart && ts < longGapEnd { return nil }
            return BleSensorSample(
                timestamp: ts, heartRate: 51, rrIntervalsMs: [1170],
                accelMagnitudeG: 1.0, accelX: 0.01, accelY: 0.02, accelZ: 0.999,
                skinContact: true, source: .historical
            )
        }
        let splitRes = try #require(SleepStagerV2Port.detectPrimarySleep(
            in: splitSamples, dayStartUnix: dayStart, maxUserHR: 199
        ))
        // Must pick one of the ~3h halves, never bridge across the 30-min gap into a 6h span
        #expect(splitRes.endUnix - splitRes.startUnix <= 4 * 3600)

        // 4. Insufficient 3D coverage (< 50%) returns nil from SleepStagerV2Port so 1D fallback runs
        let mixedSamples = (nStart..<nEnd).map { ts in
            let has3D = (ts % 4 == 0) // only 25% 3D coverage
            return BleSensorSample(
                timestamp: ts, heartRate: 52, rrIntervalsMs: [1150],
                accelMagnitudeG: 1.0,
                accelX: has3D ? 0.01 : nil, accelY: has3D ? 0.02 : nil, accelZ: has3D ? 0.999 : nil,
                skinContact: true, source: .historical
            )
        }
        #expect(!SleepStagerV2Port.hasSufficient3DGravity(mixedSamples))
        #expect(SleepStagerV2Port.detectPrimarySleep(in: mixedSamples, dayStartUnix: dayStart, maxUserHR: 199) == nil)
    }

    @Test("NoopSQLiteStore 3D backfill skips corrupt raw_history frames and is idempotent on reopen")
    func sqliteBackfillSkipsCorruptFramesAndIsIdempotent() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("noop-backfill-corrupt-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let dbURL = tmpDir.appendingPathComponent("corrupt.sqlite")

        var rawDB: OpaquePointer?
        #expect(sqlite3_open_v2(dbURL.path, &rawDB, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK)
        let handle = try #require(rawDB)
        let legacySQL = """
        CREATE TABLE ble_samples (
            timestamp INTEGER PRIMARY KEY, heart_rate INTEGER NOT NULL, rr_json TEXT NOT NULL,
            accel_g REAL, skin_contact INTEGER NOT NULL, skin_temp_raw INTEGER,
            spo2_red INTEGER, spo2_ir INTEGER, resp_raw INTEGER, source TEXT NOT NULL
        );
        CREATE TABLE raw_history (
            id INTEGER PRIMARY KEY AUTOINCREMENT, received_at REAL NOT NULL, frame BLOB NOT NULL
        );
        """
        #expect(sqlite3_exec(handle, legacySQL, nil, nil, nil) == SQLITE_OK)

        var stmtPtr: OpaquePointer?
        #expect(sqlite3_prepare_v2(handle, "INSERT INTO raw_history (received_at, frame) VALUES (?, ?);", -1, &stmtPtr, nil) == SQLITE_OK)
        let stmt = try #require(stmtPtr)

        let baseTs: UInt32 = 1_798_510_000
        func insertRaw(_ ts: Double, _ data: Data) {
            sqlite3_reset(stmt)
            sqlite3_bind_double(stmt, 1, ts)
            data.withUnsafeBytes { buf in
                _ = sqlite3_bind_blob(stmt, 2, buf.baseAddress, Int32(data.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
            #expect(sqlite3_step(stmt) == SQLITE_DONE)
        }

        // Insert garbage frame, valid v24 frame, and another garbage frame
        insertRaw(Double(baseTs), Data([0xDE, 0xAD, 0xBE, 0xEF]))
        var payload = Data(repeating: 0, count: 80)
        payload[4] = UInt8(baseTs & 0xFF)
        payload[5] = UInt8((baseTs >> 8) & 0xFF)
        payload[6] = UInt8((baseTs >> 16) & 0xFF)
        payload[7] = UInt8((baseTs >> 24) & 0xFF)
        payload[14] = 59
        var gx: Float = 0.25, gy: Float = -0.15, gz: Float = 0.95
        withUnsafeBytes(of: &gx) { payload.replaceSubrange(33..<37, with: $0) }
        withUnsafeBytes(of: &gy) { payload.replaceSubrange(37..<41, with: $0) }
        withUnsafeBytes(of: &gz) { payload.replaceSubrange(41..<45, with: $0) }
        payload[48] = 1
        insertRaw(Double(baseTs + 1), Whoop4Frame.encode(packetType: 0x2F, seq: 24, cmd: 1, payload: payload))
        insertRaw(Double(baseTs + 2), Data([0xAA, 0x01, 0x02]))

        sqlite3_finalize(stmt)
        sqlite3_close_v2(handle)

        let store1 = NoopSQLiteStore(databaseURL: dbURL)
        let firstLoad = store1.fetchSamples(from: Int64(baseTs) - 10, to: Int64(baseTs) + 10)
        #expect(firstLoad.count == 1)
        #expect(abs((firstLoad.first?.accelX ?? 0) - 0.25) < 0.002)

        // Reopen existing migrated DB -> idempotent, zero duplicate or lost rows
        let store2 = NoopSQLiteStore(databaseURL: dbURL)
        let secondLoad = store2.fetchSamples(from: Int64(baseTs) - 10, to: Int64(baseTs) + 10)
        #expect(secondLoad.count == 1)
        #expect(abs((secondLoad.first?.accelZ ?? 0) - 0.95) < 0.002)
    }

    @Test("Coach FR prompt, empty today omission, and local fallback attach visuals only when dates match")
    func coachFrenchPromptEmptyTodayAndMatchingVisuals() async {
        let profile = WhoopProfile(userId: 1, email: "", firstName: "Alex", lastName: "")
        let body = WhoopBodyMeasurement(heightMeter: 1.78, weightKilogram: 72, maxHeartRate: 199)
        let recYesterday = WhoopRecovery(
            cycleId: 1, sleepId: "s1", userId: 1, createdAt: "2026-12-28T07:00:00Z", updatedAt: "2026-12-28T07:00:00Z",
            scoreState: .scored,
            score: WhoopRecoveryScore(userCalibrating: false, recoveryScore: 86, restingHeartRate: 51, hrvRmssdMilli: 85.0, spo2Percentage: nil, skinTempCelsius: nil)
        )
        let recToday = WhoopRecovery(
            cycleId: 2, sleepId: "s2", userId: 1, createdAt: "2026-12-29T07:00:00Z", updatedAt: "2026-12-29T07:00:00Z",
            scoreState: .scored,
            score: WhoopRecoveryScore(userCalibrating: false, recoveryScore: 22, restingHeartRate: 63, hrvRmssdMilli: 32.0, spo2Percentage: nil, skinTempCelsius: nil)
        )

        // 1. French prompt with today data includes both FR headers and step goal
        let fullDataset = WhoopDataset(
            source: .bluetooth, scenario: nil, generatedAt: "2026-12-29T19:00:00Z",
            profile: profile, bodyMeasurement: body,
            cycles: [], recoveries: [recYesterday, recToday], sleeps: [], workouts: []
        )
        let fullSnapshot = NoopAnalyticsEngine.buildSnapshot(dataset: fullDataset, journal: [:], scenario: .balanced)
        let phone = CoachPhoneData(steps: ["2026-12-29": 9_400], stepGoal: 10_000)
        let frPrompt = AppLanguage.$override.withValue(.french) {
            NoopCoachService().buildSystemPrompt(
                snapshot: fullSnapshot, selectedDate: "2026-12-28", phone: phone, today: "2026-12-29"
            )
        }
        #expect(frPrompt.contains("=== JOURNÉE SÉLECTIONNÉE (2026-12-28) ==="))
        #expect(frPrompt.contains("=== AUJOURD'HUI (2026-12-29) ==="))
        #expect(frPrompt.contains("9400"))
        #expect(frPrompt.contains("10000"))

        // 2. When today has zero measurements, no empty TODAY block is emitted
        let yesterdayOnlyDataset = WhoopDataset(
            source: .bluetooth, scenario: nil, generatedAt: "2026-12-28T23:00:00Z",
            profile: profile, bodyMeasurement: body,
            cycles: [], recoveries: [recYesterday], sleeps: [], workouts: []
        )
        let yesterdayOnlySnapshot = NoopAnalyticsEngine.buildSnapshot(dataset: yesterdayOnlyDataset, journal: [:], scenario: .balanced)
        let promptNoToday = AppLanguage.$override.withValue(.french) {
            NoopCoachService().buildSystemPrompt(
                snapshot: yesterdayOnlySnapshot, selectedDate: "2026-12-28", phone: CoachPhoneData(), today: "2026-12-29"
            )
        }
        #expect(!promptNoToday.contains("=== AUJOURD'HUI (2026-12-29) ==="))

        // 3. Local fallback with matching today visuals (as produced by AppState.sendCoachMessage) attaches visuals!
        let todayVisuals = CoachVisualData(
            series: [.recovery: [TrendPoint(date: "2026-12-29", value: 22)]],
            date: "2026-12-29"
        )
        let nutrition = CoachNutritionContext(
            today: "2026-12-29", targets: nil, days: [], todayEntries: [], burnedToday: nil, weightKilograms: nil
        )
        let todayReply = await NoopCoachService().reply(
            userMessage: "Où j'en suis aujourd'hui ?",
            history: [],
            snapshot: fullSnapshot,
            selectedDate: "2026-12-28",
            apiKey: nil,
            nutrition: nutrition,
            phone: phone,
            visualData: todayVisuals
        )
        #expect(todayReply.visuals != nil)

        // 4. Local fallback asking about the selected past day (without "today") uses yesterday's green recovery + yesterday visuals
        let yesterdayVisuals = CoachVisualData(
            series: [.recovery: [TrendPoint(date: "2026-12-28", value: 86)]],
            date: "2026-12-28"
        )
        let pastReply = await NoopCoachService().reply(
            userMessage: "Comment était ma journée d'hier ?",
            history: [],
            snapshot: fullSnapshot,
            selectedDate: "2026-12-28",
            apiKey: nil,
            nutrition: nutrition,
            phone: phone,
            visualData: yesterdayVisuals
        )
        #expect(pastReply.visuals != nil)
        #expect(pastReply.visuals?.first == .figures([CoachVisual.Reading(metric: .recovery, value: 86, range: nil)]))
    }
}
