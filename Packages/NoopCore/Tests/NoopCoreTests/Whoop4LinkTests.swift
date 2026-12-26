import XCTest
@testable import NoopCore

/// The link fixes made before the first real strap. Every frame here is built from the published byte
/// layout: none comes from a person's strap.
final class Whoop4LinkTests: XCTestCase {
    private let night: UInt32 = 1_781_000_000

    private func decode(_ frame: Data) throws -> Whoop4Packet {
        Whoop4Decoder.decode(frame: try XCTUnwrap(Whoop4Frame.validateAndParse(frame)))
    }

    /// A stored record of 84 bytes with the time at byte 11. `fill` receives frame positions.
    private func record(version: UInt8, unix: UInt32, fill: (inout [UInt8]) -> Void = { _ in }) -> Data {
        var frame = [UInt8](repeating: 0, count: 80)
        for i in 0..<4 { frame[11 + i] = UInt8(truncatingIfNeeded: unix >> (8 * UInt32(i))) }
        fill(&frame)
        return Whoop4Frame.encode(packetType: 0x2F, seq: version, cmd: frame[6], payload: Data(frame[7...]))
    }

    private func motionRecord(unix: UInt32, z: Int16 = 16_384) -> Data {
        record(version: 25, unix: unix) {
            $0[77] = UInt8(truncatingIfNeeded: z)
            $0[78] = UInt8(truncatingIfNeeded: z >> 8)
        }
    }

    private func withStore(_ body: (NoopSQLiteStore) throws -> Void) rethrows {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("noop-link-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(NoopSQLiteStore(databaseURL: folder.appendingPathComponent("t.sqlite3")))
    }

    // MARK: Command replies

    func testBatteryIsTheRealCharge() throws {
        for percent in [5.0, 42.5, 80, 99, 100] {
            let tenths = UInt16(percent * 10)
            let reply = Whoop4Frame.encode(
                packetType: 0x24, seq: 90, cmd: 26,
                payload: Data([7, 1, UInt8(tenths & 0xFF), UInt8(tenths >> 8), 0, 0])
            )
            XCTAssertEqual(try decode(reply), .batteryLevel(percent: percent))
        }
    }

    func testReplyCarriesTheRequestItAnswers() throws {
        let reply = Whoop4Frame.encode(packetType: 0x24, seq: 90, cmd: 34, payload: Data([7, 1, 0xAB, 0xCD]))
        XCTAssertEqual(try decode(reply), .commandResponse(cmd: 34, originSeq: 7, result: 1, body: Data([0xAB, 0xCD])))
        let short = Whoop4Frame.encode(packetType: 0x24, seq: 90, cmd: 26, payload: Data([7]))
        XCTAssertEqual(try decode(short), .commandResponse(cmd: 26, originSeq: 7, result: 0, body: Data()))
    }

    // MARK: Clock

    func testClockIsSentInBothForms() throws {
        let modern = try XCTUnwrap(Whoop4Frame.validateAndParse(Whoop4Command.setClock(unix: 0x01020304, legacy: false, seq: 3)))
        let legacy = try XCTUnwrap(Whoop4Frame.validateAndParse(Whoop4Command.setClock(unix: 0x01020304, legacy: true, seq: 4)))
        XCTAssertEqual(modern.cmd, 10)
        XCTAssertEqual(modern.payload, Data([4, 3, 2, 1, 0, 0, 0, 0]))
        XCTAssertEqual(legacy.payload, Data([4, 3, 2, 1, 0, 0, 0, 0, 0]))
    }

    func testLiveMeasureUsesThePhoneTimeWhenTheStrapIsWrong() {
        XCTAssertEqual(Whoop4LiveClock.timestamp(strap: 1_000, now: 1_060), 1_000)
        XCTAssertEqual(Whoop4LiveClock.timestamp(strap: 31_536_000, now: 1_781_000_000), 1_781_000_000)
        XCTAssertEqual(Whoop4LiveClock.timestamp(strap: 1_781_009_000, now: 1_781_000_000), 1_781_000_000)
    }

    // MARK: Record versions

    func testVersion25GivesTimeAndMovement() throws {
        guard case .historicalRecord(let sample) = try decode(motionRecord(unix: night, z: -16_384)) else {
            return XCTFail("version 25 must be read")
        }
        XCTAssertEqual(sample.timestamp, Int64(night))
        XCTAssertEqual(sample.heartRate, 0)
        XCTAssertEqual(try XCTUnwrap(sample.accelMagnitudeG), 1, accuracy: 0.001)
    }

    func testOlderVersionsGiveTheHeartOnly() throws {
        for version: UInt8 in [5, 7, 9] {
            let frame = record(version: version, unix: night) {
                $0[21] = 51; $0[22] = 1; $0[23] = 0x7E; $0[24] = 0x04; $0[72] = 9
            }
            guard case .historicalRecord(let sample) = try decode(frame) else { return XCTFail("version \(version)") }
            XCTAssertEqual(sample.heartRate, 51)
            XCTAssertEqual(sample.rrIntervalsMs, [1_150])
            XCTAssertNil(sample.skinTempRaw)
            XCTAssertNil(sample.accelMagnitudeG)
        }
    }

    func testWhatCannotBeReadIsNamedNotDropped() throws {
        XCTAssertEqual(try decode(record(version: 31, unix: night)), .unreadableHistory(version: 31))
        XCTAssertEqual(try decode(record(version: 24, unix: 1_000)), .unreadableHistory(version: 24))
        XCTAssertEqual(try decode(motionRecord(unix: night, z: 200)), .unreadableHistory(version: 25))
        let short = Whoop4Frame.encode(packetType: 0x2F, seq: 25, cmd: 0, payload: Data(repeating: 0, count: 6))
        XCTAssertEqual(try decode(short), .unreadableHistory(version: 25))
    }

    // MARK: Store

    func testMovementNeverErasesTheLiveHeart() throws {
        try withStore { store in
            for order in [false, true].enumerated() {
                let second = Int64(night) + Int64(order.offset)
                let live = BleSensorSample(timestamp: second, heartRate: 54, rrIntervalsMs: [1_110], source: .realtime)
                let moved = BleSensorSample(timestamp: second, heartRate: 0, accelMagnitudeG: 0.98, source: .historical)
                try store.upsertSamples(order.element ? [moved] : [live])
                try store.upsertSamples(order.element ? [live] : [moved])
                let saved = try XCTUnwrap(store.fetchSamples(referenceDate: Date(timeIntervalSince1970: Double(night))).last)
                XCTAssertEqual(saved.heartRate, 54)
                XCTAssertEqual(saved.rrIntervalsMs, [1_110])
                XCTAssertEqual(saved.accelMagnitudeG, 0.98)
            }
        }
    }

    func testABatchKeepsItsRawFrames() throws {
        try withStore { store in
            let frames = [record(version: 31, unix: night), motionRecord(unix: night)]
            try store.commitHistoryBatch(samples: [], rawFrames: frames, trimCursor: 9)
            XCTAssertEqual(store.rawHistoryFrames(), frames)
            XCTAssertEqual(store.totalSampleCount(), 0)
        }
    }

    func testRawFramesAreKeptTwoWeeks() throws {
        try withStore { store in
            let now = Date(timeIntervalSince1970: Double(night))
            for (index, days) in [20.0, 15, 13, 0].enumerated() {
                try store.commitHistoryBatch(
                    samples: [], rawFrames: [Data([UInt8(index)])], trimCursor: 0, at: now.addingTimeInterval(-days * 86_400)
                )
            }
            try store.pruneRawHistory(now: now)
            XCTAssertEqual(store.rawHistoryFrames(), [Data([2]), Data([3])])
            try store.pruneRawHistory(now: now.addingTimeInterval(30 * 86_400))
            XCTAssertEqual(store.rawHistoryFrames(), [])
            try store.pruneRawHistory(now: now)
        }
    }

    // MARK: Reading the memory again

    func testMemoryIsReadEveryQuarterOfAnHour() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var schedule = Whoop4SyncSchedule()
        XCTAssertTrue(schedule.isDue(at: start))
        schedule.started(at: start)
        schedule.finished(records: 12)
        XCTAssertFalse(schedule.isDue(at: start.addingTimeInterval(899)))
        XCTAssertTrue(schedule.isDue(at: start.addingTimeInterval(900)))
        XCTAssertFalse(schedule.isDue(at: start.addingTimeInterval(60), reopened: true))
        XCTAssertTrue(schedule.isDue(at: start.addingTimeInterval(90), reopened: true))
        XCTAssertTrue(schedule.isDue(at: start.addingTimeInterval(-5)))
    }

    func testAnEmptyMemoryIsReadLessOften() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var schedule = Whoop4SyncSchedule()
        schedule.started(at: start)
        for _ in 0..<3 { schedule.finished(records: 0) }
        XCTAssertFalse(schedule.isDue(at: start.addingTimeInterval(900)))
        XCTAssertTrue(schedule.isDue(at: start.addingTimeInterval(3_600)))
        schedule.finished(records: 1)
        XCTAssertTrue(schedule.isDue(at: start.addingTimeInterval(900)))
    }

    func testPairingStopsAfterSeveralRefusals() {
        var retry = Whoop4PairingRetry()
        XCTAssertEqual((0..<5).map { _ in retry.refused() }, [30, 60, 120, 300, nil])
        retry.reset()
        XCTAssertEqual(retry.refused(), 30)
    }

    // MARK: HRV

    /// Nights from 23:00 to 07:00, one sample a minute.
    private func nights(_ heartRates: [Int], intervals: Bool) throws -> WhoopDataset {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let reference = Date(timeIntervalSince1970: 1_781_200_000)
        let today = calendar.startOfDay(for: reference)
        var samples: [BleSensorSample] = []
        for (index, heartRate) in heartRates.enumerated() {
            let day = try XCTUnwrap(calendar.date(byAdding: .day, value: index - heartRates.count + 1, to: today))
            let start = Int64(day.timeIntervalSince1970) - 3_600
            for minute in 0..<480 {
                let interval = 60_000 / heartRate
                samples.append(BleSensorSample(
                    timestamp: start + Int64(minute * 60), heartRate: heartRate,
                    rrIntervalsMs: intervals ? [interval - 20, interval + 20] : [],
                    accelMagnitudeG: 1, source: .historical
                ))
            }
        }
        return LocalBiometricScorer.buildDataset(
            from: samples,
            profile: WhoopProfile(userId: 1, email: "test@example.com", firstName: "A", lastName: "B"),
            bodyMeasurement: WhoopBodyMeasurement(heightMeter: 1.8, weightKilogram: 75, maxHeartRate: 190),
            referenceDate: today.addingTimeInterval(12 * 3_600)
        )
    }

    func testANightWithoutBeatIntervalsHasNoHRV() throws {
        let dataset = try nights([55, 55, 55, 55, 65], intervals: false)
        let scores = dataset.recoveries.compactMap(\.score)
        XCTAssertEqual(scores.count, 5)
        XCTAssertTrue(scores.allSatisfy { $0.hrvRmssdMilli == nil })
        XCTAssertEqual(scores.last?.restingHeartRate, 65)
        // The resting heart rate still counts.
        XCTAssertLessThan(scores[4].recoveryScore, scores[3].recoveryScore)

        let snapshot = NoopAnalyticsEngine.buildSnapshot(dataset: dataset, journal: [:], scenario: .balanced)
        XCTAssertNil(VitalsReader.value(.hrv, in: snapshot.latestDay))
        XCTAssertFalse(snapshot.healthMonitor.contains { $0.kind == .hrv })
        XCTAssertEqual(snapshot.baselines.avgHrv, 0)

        let saved = try JSONDecoder().decode(WhoopDataset.self, from: JSONEncoder().encode(dataset))
        XCTAssertEqual(saved.recoveries, dataset.recoveries)
    }

    func testANightWithBeatIntervalsHasItsMeasuredHRV() throws {
        let hrv = try XCTUnwrap(nights([55], intervals: true).recoveries.first?.score?.hrvRmssdMilli)
        XCTAssertEqual(hrv, 40, accuracy: 0.5)
    }
}
