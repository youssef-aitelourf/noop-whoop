import Foundation
import XCTest
@testable import NoopCore

final class Whoop4BLEAndScorerTests: XCTestCase {

    // MARK: - 1. CRC-8 & IEEE 802.3 CRC-32 Checksums

    /// 0:24 on a new day, still awake: no night yet, so no recovery and no resting HR (no made-up 85 % sleep).
    func testNoRecoveryBeforeTheNight() {
        let profile = WhoopProfile(userId: 77, email: "ble@local", firstName: "Test", lastName: "BLE")
        let body = WhoopBodyMeasurement(heightMeter: 1.79, weightKilogram: 75.0, maxHeartRate: 190)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let midnight = Int64(calendar.startOfDay(for: Date(timeIntervalSince1970: 1_798_800_000)).timeIntervalSince1970)
        let samples = stride(from: midnight, to: midnight + 24 * 60, by: 5).map { t in
            BleSensorSample(
                timestamp: t, heartRate: 66, rrIntervalsMs: [900, 920], accelMagnitudeG: 1.0,
                skinContact: true, source: .historical
            )
        }
        let dataset = LocalBiometricScorer.buildDataset(
            from: samples, profile: profile, bodyMeasurement: body,
            referenceDate: Date(timeIntervalSince1970: TimeInterval(midnight + 24 * 60))
        )
        XCTAssertTrue(dataset.recoveries.isEmpty, "\(dataset.recoveries.compactMap(\.score?.recoveryScore))")
    }

    func testCRC8AndCRC32StandardAndCaptureVectors() {
        // Standard check string "123456789"
        let asciiDigits = Array("123456789".utf8)
        XCTAssertEqual(Whoop4Frame.crc8(asciiDigits), 0xF4, "CRC-8 (poly 0x07, init 0x00) check value must be 0xF4")
        XCTAssertEqual(
            Whoop4Frame.crc32(Data(asciiDigits)),
            0xCBF4_3926,
            "IEEE 802.3 reflected CRC-32 check value must be 0xCBF43926"
        )

        // WHOOP 4.0 capture-verified 2-byte length headers
        XCTAssertEqual(Whoop4Frame.crc8([0x07, 0x00]), 0x6B)
        XCTAssertEqual(Whoop4Frame.crc8([0x08, 0x00]), 0xA8)
        XCTAssertEqual(Whoop4CRC.crc8([0x07, 0x00]), 0x6B)
    }

    // MARK: - 2. Frame Envelope Round-Trip & Corrupted Byte Rejection

    func testFrameEncodeDecodeRoundTripAndCorruptionRejection() throws {
        let encoded = Whoop4Command.toggleRealtimeHR(enabled: true, seq: 0x07)
        // inner = [0x23, 0x07, 0x03, 0x01] (4 bytes) -> length = 8, total = 12 bytes
        XCTAssertEqual(encoded.count, 12)
        XCTAssertEqual(encoded[0], 0xAA)
        XCTAssertEqual(encoded[1], 0x08)
        XCTAssertEqual(encoded[2], 0x00)
        XCTAssertEqual(encoded[3], 0xA8)

        let parsed = try XCTUnwrap(Whoop4Frame.validateAndParse(encoded))
        XCTAssertEqual(parsed.packetType, 0x23)
        XCTAssertEqual(parsed.seq, 0x07)
        XCTAssertEqual(parsed.cmd, 0x03)
        XCTAssertEqual(parsed.payload, Data([0x01]))
        XCTAssertEqual(parsed.rawFrame, encoded)

        // Non-zero startIndex Data slice safety
        let padded = Data([0x99, 0x88]) + encoded
        let slice = padded[2..<padded.count]
        let parsedFromSlice = try XCTUnwrap(Whoop4Frame.validateAndParse(slice))
        XCTAssertEqual(parsedFromSlice, parsed)

        // Corrupted SOF
        var badSOF = encoded
        badSOF[0] = 0xAB
        XCTAssertNil(Whoop4Frame.validateAndParse(badSOF))

        // Corrupted header CRC-8
        var badHeaderCrc = encoded
        badHeaderCrc[3] ^= 0x01
        XCTAssertNil(Whoop4Frame.validateAndParse(badHeaderCrc))

        // Corrupted payload byte (invalidates CRC-32)
        var badPayload = encoded
        badPayload[7] ^= 0xFF
        XCTAssertNil(Whoop4Frame.validateAndParse(badPayload))

        // Truncated frame
        let truncated = encoded.prefix(encoded.count - 1)
        XCTAssertNil(Whoop4Frame.validateAndParse(truncated))

        // Length field < 7 rejected
        let invalidMinLength = Data([0xAA, 0x06, 0x00, Whoop4Frame.crc8([0x06, 0x00]), 0x23, 0x01, 0, 0, 0, 0])
        XCTAssertNil(Whoop4Frame.validateAndParse(invalidMinLength))
    }

    // MARK: - 3. Fragmented BLE MTU Reassembler & Garbage Prefix Recovery

    func testReassemblerFragmentedMTUAndGarbagePrefixResync() {
        let frame1 = Whoop4Command.getBatteryLevel(seq: 1)
        let frame2 = Whoop4Command.getHelloHarvard(seq: 2)
        let frame3 = Whoop4Command.stopRawR10R11(seq: 3)

        // Build stream with:
        // - random garbage including false 0xAA bytes with bad CRC-8
        // - valid frame1
        // - a frame with valid header CRC-8 but corrupted payload CRC-32 immediately followed by frame2
        // - valid frame3
        var corruptedFrame = Whoop4Command.getDataRange(seq: 99)
        corruptedFrame[5] ^= 0x55 // breaks CRC-32 while header CRC-8 remains valid

        var stream = Data([0x00, 0xFF, 0xAA, 0x12, 0x34, 0x00, 0xAA])
        stream.append(frame1)
        stream.append(corruptedFrame)
        stream.append(frame2)
        stream.append(frame3)

        // Feed in tiny odd-sized MTU fragments (3 bytes at a time)
        var reassembler = Whoop4FrameReassembler()
        var recovered: [Whoop4Frame] = []
        var offset = 0
        while offset < stream.count {
            let end = min(offset + 3, stream.count)
            let chunk = Data(stream[offset..<end])
            recovered.append(contentsOf: reassembler.append(chunk))
            offset = end
        }

        XCTAssertEqual(recovered.count, 3, "Must emit all 3 valid frames and resync past garbage & bad CRC-32")
        XCTAssertEqual(recovered[0].seq, 1)
        XCTAssertEqual(recovered[0].cmd, 26)
        XCTAssertEqual(recovered[1].seq, 2)
        XCTAssertEqual(recovered[1].cmd, 35)
        XCTAssertEqual(recovered[2].seq, 3)
        XCTAssertEqual(recovered[2].cmd, 63)
        XCTAssertEqual(recovered[2].payload, Data([0x00]))

        reassembler.reset()
        XCTAssertTrue(reassembler.append(Data()).isEmpty)
    }

    // MARK: - 4. Handshake Responses (Battery, Hello Harvard Privacy) & History ACK Round-Trip

    func testBatteryHelloHarvardPrivacyAndHistoryAckRoundTrip() throws {
        // 4a. GET_BATTERY_LEVEL (cmd 26): u16le / 10.0 clamped 0...100
        // 845 -> 84.5% (0x034D -> [0x4D, 0x03]), after the request sequence and the result
        let batRaw = Whoop4Frame.encode(
            packetType: 0x24,
            seq: 10,
            cmd: 26,
            payload: Data([0x07, 0x01, 0x4D, 0x03, 0x01])
        )
        let batFrame = try XCTUnwrap(Whoop4Frame.validateAndParse(batRaw))
        if case .batteryLevel(let pct) = Whoop4Decoder.decode(frame: batFrame) {
            XCTAssertEqual(pct, 84.5, accuracy: 0.001)
        } else {
            XCTFail("Expected .batteryLevel")
        }

        // An impossible charge (125 %) is never shown
        let overBatRaw = Whoop4Frame.encode(
            packetType: 0x24,
            seq: 11,
            cmd: 26,
            payload: Data([0x07, 0x01, 0xE2, 0x04])
        )
        let overBatFrame = try XCTUnwrap(Whoop4Frame.validateAndParse(overBatRaw))
        if case .batteryLevel = Whoop4Decoder.decode(frame: overBatFrame) { XCTFail("125 % is not a charge") }

        // 4b. GET_HELLO_HARVARD (cmd 35): 9-byte ASCII serial at body[14..<23] with NUL at body[23];
        // sensitive bytes 24..78 filled with secret marker bytes MUST NEVER be exposed!
        var helloBody = Data(repeating: 0x11, count: 79) // body indices 0...78
        let serialBytes = Array("4H9876543".utf8) // exact 9 ASCII bytes
        XCTAssertEqual(serialBytes.count, 9)
        helloBody.replaceSubrange(14..<23, with: serialBytes)
        helloBody[23] = 0x00 // NUL-terminated at 23
        let secretMarker = Array("SECRET_PRIVATE_STRAP_TAIL_BYTES_24_TO_78".utf8)
        helloBody.replaceSubrange(24..<(24 + secretMarker.count), with: secretMarker)

        var helloPayload = Data([0x07, 0x01]) // request sequence, result
        helloPayload.append(helloBody)

        let helloRaw = Whoop4Frame.encode(packetType: 0x24, seq: 12, cmd: 35, payload: helloPayload)
        let helloFrame = try XCTUnwrap(Whoop4Frame.validateAndParse(helloRaw))
        let helloPacket = Whoop4Decoder.decode(frame: helloFrame)
        XCTAssertEqual(helloPacket, .helloHarvard(serial: "4H9876543"))
        XCTAssertFalse(String(describing: helloPacket).contains("SECRET_PRIVATE"), "Must never leak bytes 24..78")

        // If byte 23 is NOT NUL-terminated, serial must be nil and still NEVER fall back to .commandResponse leaking body
        var nonNulBody = helloBody
        nonNulBody[23] = 0x41 // 'A' instead of 0x00
        let badHelloRaw = Whoop4Frame.encode(packetType: 0x24, seq: 13, cmd: 35, payload: Data([0x07, 0x01]) + nonNulBody)
        let badHelloFrame = try XCTUnwrap(Whoop4Frame.validateAndParse(badHelloRaw))
        let badHelloPacket = Whoop4Decoder.decode(frame: badHelloFrame)
        XCTAssertEqual(badHelloPacket, .helloHarvard(serial: nil))
        XCTAssertFalse(String(describing: badHelloPacket).contains("SECRET_PRIVATE"))

        // 4c. HISTORY_START / HISTORY_END / HISTORY_COMPLETE & exact 8-byte ackBlock8 round-trip
        let startRaw = Whoop4Frame.encode(packetType: 49, seq: 1, cmd: 1)
        XCTAssertEqual(Whoop4Decoder.decode(frame: try XCTUnwrap(Whoop4Frame.validateAndParse(startRaw))), .historyStart)

        let completeRaw = Whoop4Frame.encode(packetType: 56, seq: 2, cmd: 3)
        XCTAssertEqual(Whoop4Decoder.decode(frame: try XCTUnwrap(Whoop4Frame.validateAndParse(completeRaw))), .historyComplete)

        // HISTORY_END: frame[6] == 2, unix at frame[7..<11] (payload[0..<4]), ackBlock8 at frame[17..<25] (payload[10..<18])
        let expectedUnix: UInt32 = 1_765_800_000
        let expectedAck8 = Data([0xDE, 0xAD, 0xBE, 0xEF, 0x12, 0x34, 0x56, 0x78])
        var histEndPayload = Data(repeating: 0x00, count: 20)
        histEndPayload[0] = UInt8(expectedUnix & 0xFF)
        histEndPayload[1] = UInt8((expectedUnix >> 8) & 0xFF)
        histEndPayload[2] = UInt8((expectedUnix >> 16) & 0xFF)
        histEndPayload[3] = UInt8((expectedUnix >> 24) & 0xFF)
        histEndPayload.replaceSubrange(10..<18, with: expectedAck8)

        let histEndRaw = Whoop4Frame.encode(packetType: 56, seq: 9, cmd: 2, payload: histEndPayload)
        let histEndFrame = try XCTUnwrap(Whoop4Frame.validateAndParse(histEndRaw))
        let decodedHistEnd = Whoop4Decoder.decode(frame: histEndFrame)
        XCTAssertEqual(decodedHistEnd, .historyEnd(unix: expectedUnix, ackBlock8: expectedAck8))

        if case .historyEnd(_, let capturedAck8) = decodedHistEnd {
            let ackCmdRaw = Whoop4Command.historicalDataResult(ackBlock8: capturedAck8, seq: 42)
            let ackCmdFrame = try XCTUnwrap(Whoop4Frame.validateAndParse(ackCmdRaw))
            XCTAssertEqual(ackCmdFrame.packetType, 0x23)
            XCTAssertEqual(ackCmdFrame.seq, 42)
            XCTAssertEqual(ackCmdFrame.cmd, 23)
            XCTAssertEqual(ackCmdFrame.payload.count, 9)
            XCTAssertEqual(ackCmdFrame.payload.first, 0x01)
            XCTAssertEqual(Data(ackCmdFrame.payload.dropFirst()), expectedAck8, "Exact 8-byte ackBlock8 must be preserved")
        } else {
            XCTFail("Expected .historyEnd")
        }
    }

    // MARK: - 5. Realtime 0x28, Historical 0x2F v24, and Standard BLE 0x2A37 Decoding

    func testRealtimeHistoricalAndStandardHRDecoders() throws {
        // 5a. Realtime HR (packetType 40 / 0x28):
        // frame[6..<10] = unix u32le, frame[12] = hr, frame[13] = rrCount, frame[14 + 2i] = rr u16le (omitting 0)
        let rtUnix: UInt32 = 1_765_800_500
        let u0 = UInt8(rtUnix & 0xFF)
        let u1 = UInt8((rtUnix >> 8) & 0xFF)
        let u2 = UInt8((rtUnix >> 16) & 0xFF)
        let u3 = UInt8((rtUnix >> 24) & 0xFF)
        // frame[6] is cmd (= u0), payload starts at frame[7]
        var rtPayload = Data([
            u1, u2, u3,       // frame[7..9] -> completes unix u32le
            0x00, 0x00,       // frame[10..11]
            64,               // frame[12] -> HR = 64 bpm
            3,                // frame[13] -> rrCount = 3
            0xAC, 0x03,       // frame[14..15] -> 940 ms
            0x00, 0x00,       // frame[16..17] -> 0 ms (must be omitted!)
            0xBA, 0x03        // frame[18..19] -> 954 ms
        ])
        let rtRaw = Whoop4Frame.encode(packetType: 0x28, seq: 1, cmd: u0, payload: rtPayload)
        rtPayload.removeAll()
        let rtFrame = try XCTUnwrap(Whoop4Frame.validateAndParse(rtRaw))
        if case .realtimeHR(let sample) = Whoop4Decoder.decode(frame: rtFrame) {
            XCTAssertEqual(sample.timestamp, Int64(rtUnix))
            XCTAssertEqual(sample.heartRate, 64)
            XCTAssertEqual(sample.rrIntervalsMs, [940, 954])
            XCTAssertEqual(sample.source, .realtime)
        } else {
            XCTFail("Expected .realtimeHR")
        }

        // 5b. Historical Record (packetType 47 / 0x2F, version frame[5] = 24):
        // Build inner payload so frame offsets match exact specification up to byte 82
        let histUnix: UInt32 = 1_765_790_000
        var fullInner = [UInt8](repeating: 0, count: 80) // frame[4..<84] -> innerEnd = 84
        fullInner[0] = 0x2F // frame[4] packetType 47
        fullInner[1] = 24   // frame[5] version 24
        fullInner[2] = 0x00 // frame[6] cmd

        func writeU16(_ val: UInt16, frameOffset: Int) {
            fullInner[frameOffset - 4] = UInt8(val & 0xFF)
            fullInner[frameOffset - 3] = UInt8((val >> 8) & 0xFF)
        }
        func writeU32(_ val: UInt32, frameOffset: Int) {
            fullInner[frameOffset - 4] = UInt8(val & 0xFF)
            fullInner[frameOffset - 3] = UInt8((val >> 8) & 0xFF)
            fullInner[frameOffset - 2] = UInt8((val >> 16) & 0xFF)
            fullInner[frameOffset - 1] = UInt8((val >> 24) & 0xFF)
        }
        func writeF32(_ val: Float, frameOffset: Int) {
            writeU32(val.bitPattern, frameOffset: frameOffset)
        }

        writeU32(histUnix, frameOffset: 11)
        fullInner[21 - 4] = 52 // HR = 52 bpm at frame[21]
        fullInner[22 - 4] = 3  // rrCount = 3 at frame[22]
        writeU16(1_150, frameOffset: 23)
        writeU16(0, frameOffset: 25)     // zero must be omitted
        writeU16(1_168, frameOffset: 27)
        // 3-4-12 right triangle scaled: (0.6, 0.8, 0.0) -> sqrt(0.36 + 0.64 + 0) = 1.00 g
        writeF32(0.6, frameOffset: 40)
        writeF32(0.8, frameOffset: 44)
        writeF32(0.0, frameOffset: 48)
        fullInner[55 - 4] = 1 // skinContact = true at frame[55]
        writeU16(9_800, frameOffset: 68)  // spo2RawRed
        writeU16(10_000, frameOffset: 70) // spo2RawIr
        writeU16(3_345, frameOffset: 72)  // skinTempRaw
        writeU16(1_440, frameOffset: 80)  // respirationRaw

        let histRaw = Whoop4Frame.encode(
            packetType: fullInner[0],
            seq: fullInner[1],
            cmd: fullInner[2],
            payload: Data(fullInner.dropFirst(3))
        )
        let histFrame = try XCTUnwrap(Whoop4Frame.validateAndParse(histRaw))
        if case .historicalRecord(let rec) = Whoop4Decoder.decode(frame: histFrame) {
            XCTAssertEqual(rec.timestamp, Int64(histUnix))
            XCTAssertEqual(rec.heartRate, 52)
            XCTAssertEqual(rec.rrIntervalsMs, [1_150, 1_168])
            XCTAssertEqual(try XCTUnwrap(rec.accelMagnitudeG), 1.0, accuracy: 0.0001)
            XCTAssertTrue(rec.skinContact)
            XCTAssertEqual(rec.spo2RawRed, 9_800)
            XCTAssertEqual(rec.spo2RawIr, 10_000)
            XCTAssertEqual(rec.skinTempRaw, 3_345)
            XCTAssertEqual(rec.respirationRaw, 1_440)
            XCTAssertEqual(rec.source, .historical)
        } else {
            XCTFail("Expected .historicalRecord")
        }

        // Reject implausible timestamp (< 2020-01-01)
        writeU32(1_200_000_000, frameOffset: 11)
        let oldHistRaw = Whoop4Frame.encode(
            packetType: fullInner[0],
            seq: fullInner[1],
            cmd: fullInner[2],
            payload: Data(fullInner.dropFirst(3))
        )
        let oldHistFrame = try XCTUnwrap(Whoop4Frame.validateAndParse(oldHistRaw))
        XCTAssertEqual(Whoop4Decoder.decode(frame: oldHistFrame), .unreadableHistory(version: 24))

        // 5c. Standard Bluetooth SIG 0x2A37 Heart Rate Measurement
        // Flags: 0x16 = 0b0001_0110 -> 8-bit HR, sensor contact supported & detected (0b11), RR present (bit 4)
        // RR ticks: 1024 -> 1000 ms, 819 -> (819*1000 + 512)/1024 = 800 ms
        let ble2A37_8bit = Data([0x16, 72, 0x00, 0x04, 0x33, 0x03])
        let s8 = try XCTUnwrap(Whoop4Decoder.decodeStandardHRMeasurement(ble2A37_8bit, timestamp: 1_765_800_111))
        XCTAssertEqual(s8.timestamp, 1_765_800_111)
        XCTAssertEqual(s8.heartRate, 72)
        XCTAssertTrue(s8.skinContact)
        XCTAssertEqual(s8.rrIntervalsMs, [1_000, 800])
        XCTAssertEqual(s8.source, .standardHR)

        // Flags: 0x1D = 0b0001_1101 -> 16-bit HR (260 bpm = 0x0104), contact NOT detected (0b10),
        // Energy Expended present (0x1234 skipped!), RR = 512 ticks -> 500 ms
        let ble2A37_16bit = Data([0x1D, 0x04, 0x01, 0x34, 0x12, 0x00, 0x02])
        let s16 = try XCTUnwrap(Whoop4Decoder.decodeStandardHRMeasurement(ble2A37_16bit, timestamp: 1_765_800_222))
        XCTAssertEqual(s16.heartRate, 260)
        XCTAssertFalse(s16.skinContact)
        XCTAssertEqual(s16.rrIntervalsMs, [500])
    }

    // MARK: - 6. NoopSQLiteStore WAL Transactional Upsert, Deduplication & Memory CRUD

    func testSQLiteStoreWALUpsertDeduplicationAndCoachMemoryCRUD() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noop-sqlite-\(UUID().uuidString)")
        let dbURL = tempDir.appendingPathComponent("noop_test.sqlite3")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let refDate = Date(timeIntervalSince1970: 1_765_800_000)
        let baseTs = Int64(refDate.timeIntervalSince1970) - 3_600

        do {
            let store = NoopSQLiteStore(databaseURL: dbURL)
            XCTAssertEqual(store.totalSampleCount(), 0)

            let batch1 = [
                BleSensorSample(timestamp: baseTs + 2, heartRate: 62, rrIntervalsMs: [960], source: .realtime),
                BleSensorSample(timestamp: baseTs + 1, heartRate: 60, rrIntervalsMs: [995, 1_002], source: .realtime),
                // Old sample 45 days back (should be stored in totalSampleCount, filtered out by daysBack: 35)
                BleSensorSample(timestamp: baseTs - 45 * 86_400, heartRate: 58, rrIntervalsMs: [1_030], source: .historical),
            ]
            let written1 = try store.upsertSamples(batch1)
            XCTAssertEqual(written1, 3)
            XCTAssertEqual(store.totalSampleCount(), 3)

            // Upsert same timestamp (baseTs + 1) with richer historical sensor data -> deduplicates primary key
            let upgradeSample = BleSensorSample(
                timestamp: baseTs + 1,
                heartRate: 61,
                rrIntervalsMs: [990, 1_005],
                accelMagnitudeG: 1.02,
                skinContact: true,
                skinTempRaw: 3_340,
                spo2RawRed: 9_750,
                spo2RawIr: 10_000,
                respirationRaw: 1_450,
                source: .historical
            )
            let written2 = try store.upsertSamples([upgradeSample])
            XCTAssertEqual(written2, 1)
            XCTAssertEqual(store.totalSampleCount(), 3, "Primary key timestamp must deduplicate on upsert")

            let recent = store.fetchSamples(daysBack: 35, referenceDate: refDate)
            XCTAssertEqual(recent.count, 2, "45-day-old sample must be excluded by daysBack=35")
            XCTAssertEqual(recent[0].timestamp, baseTs + 1, "Samples must be sorted ascending by timestamp")
            XCTAssertEqual(recent[1].timestamp, baseTs + 2)
            XCTAssertEqual(recent[0].heartRate, 61)
            XCTAssertEqual(recent[0].rrIntervalsMs, [990, 1_005])
            XCTAssertEqual(try XCTUnwrap(recent[0].accelMagnitudeG), 1.02, accuracy: 0.0001)
            XCTAssertEqual(recent[0].skinTempRaw, 3_340)
            XCTAssertEqual(recent[0].source, .historical)

            try store.recordHistorySyncCursor(trimCursor: UInt32(baseTs + 2), recordsCommitted: 2)

            // Coach Memory CRUD
            let itemOlder = CoachMemoryItem(
                id: "mem-1",
                category: .goal,
                content: "Marathon sub-3h15 au printemps",
                createdAt: Date(timeIntervalSince1970: 1_765_700_000)
            )
            let itemNewer = CoachMemoryItem(
                id: "mem-2",
                category: .injury,
                content: "Tendon d'Achille droit sensible après piste",
                createdAt: Date(timeIntervalSince1970: 1_765_750_000)
            )
            try store.saveMemoryItem(itemOlder)
            try store.saveMemoryItem(itemNewer)

            let loaded = store.loadMemory()
            XCTAssertEqual(loaded.map(\.id), ["mem-2", "mem-1"], "Memory must be sorted newest first")
            XCTAssertEqual(loaded[0].category, .injury)

            try store.deleteMemoryItem(id: "mem-1")
            XCTAssertEqual(store.loadMemory().map(\.id), ["mem-2"])
        }

        // Re-open fresh NoopSQLiteStore instance on same WAL file to verify durable disk persistence
        let reopened = NoopSQLiteStore(databaseURL: dbURL)
        XCTAssertEqual(reopened.totalSampleCount(), 3)
        XCTAssertEqual(reopened.loadMemory().count, 1)
    }

    // MARK: - 7. LocalBiometricScorer: rMSSD, Logarithmic Strain & Multi-Day Dataset Reconstruction

    func testRMSSDArtifactRejectionAndMinimumDiffs() throws {
        // Fewer than 10 valid diffs -> nil
        XCTAssertNil(LocalBiometricScorer.computeRMSSD(rrIntervalsMs: [800, 810, 805, 815, 800]))

        // Out-of-bounds (<300 or >2000) and ectopic (>20% jump: 1450 vs 1000) must be filtered out!
        // Alternating 1000 and 1040 has |diff| = 40 ms -> pure rMSSD = 40.0 ms
        let cleanSequence: [Int] = [
            150, // <300 ignored
            1_000, 1_040, 1_000, 1_040, 1_000, 1_040,
            1_480, // +42% ectopic spike -> both adjacent transitions (>20%) rejected!
            1_000, 1_040, 1_000, 1_040, 1_000, 1_040, 1_000,
            2_600  // >2000 ignored
        ]
        let rmssd = try XCTUnwrap(LocalBiometricScorer.computeRMSSD(rrIntervalsMs: cleanSequence))
        XCTAssertEqual(rmssd, 40.0, accuracy: 0.01)
    }

    func testRMSSDOutOfRangeRRBreaksBeatContiguity() throws {
        // Out-of-range RR (> 2000 ms) between every beat breaks every pair -> must return nil, never bridge.
        let brokenPairs = [
            1_000, 2_500, 1_040, 2_500, 1_000, 2_500, 1_040, 2_500,
            1_000, 2_500, 1_040, 2_500, 1_000, 2_500, 1_040, 2_500,
            1_000, 2_500, 1_040, 2_500, 1_000, 2_500, 1_040
        ]
        XCTAssertNil(LocalBiometricScorer.computeRMSSD(rrIntervalsMs: brokenPairs))

        // 10 valid consecutive diffs of 20 ms, then an out-of-range 2_500 ms before 1_150 ms.
        // Without contiguity, (1_000, 1_150) would pass the 20% check and pull rMSSD up from 20 ms to ~49 ms.
        let bridgedTrap = [
            1_000, 1_020, 1_000, 1_020, 1_000, 1_020, 1_000, 1_020, 1_000, 1_020, 1_000,
            2_500,
            1_150
        ]
        let rmssd = try XCTUnwrap(LocalBiometricScorer.computeRMSSD(rrIntervalsMs: bridgedTrap))
        XCTAssertEqual(rmssd, 20.0, accuracy: 0.01)
    }

    func testSleepDebtDecaysAfterShortNightFollowedByBaselineNights() throws {
        let profile = WhoopProfile(userId: 77, email: "ble@local", firstName: "Youssef", lastName: "BLE")
        let body = WhoopBodyMeasurement(heightMeter: 1.79, weightKilogram: 75.0, maxHeartRate: 190)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        let refDayStart = calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 0, minute: 0, second: 0))!
        let refDate = refDayStart.addingTimeInterval(20 * 3_600)

        var samples: [BleSensorSample] = []
        // Day -3: short 5h night (01:00 -> 06:00). Days -2, -1, 0: normal 7h40 baseline nights (23:00 -> 06:40).
        for dayOffset in -3...0 {
            let dayStart = calendar.date(byAdding: .day, value: dayOffset, to: refDayStart)!
            let dayUnix = Int64(dayStart.timeIntervalSince1970)
            let onsetOffset: Int64 = (dayOffset == -3) ? 1 * 3_600 : -1 * 3_600
            let wakeOffset: Int64 = (dayOffset == -3) ? 6 * 3_600 : 6 * 3_600 + 40 * 60

            var t = dayUnix + onsetOffset
            while t < dayUnix + wakeOffset {
                samples.append(
                    BleSensorSample(
                        timestamp: t,
                        heartRate: 52,
                        rrIntervalsMs: [1_120, 1_190],
                        accelMagnitudeG: 1.00,
                        skinContact: true,
                        source: .historical
                    )
                )
                t += 60
            }
        }

        let dataset = LocalBiometricScorer.buildDataset(
            from: samples,
            profile: profile,
            bodyMeasurement: body,
            referenceDate: refDate
        )

        XCTAssertEqual(dataset.sleeps.count, 4)
        let debtDay0 = try XCTUnwrap(dataset.sleeps[0].score?.sleepNeeded.needFromSleepDebtMilli)
        let debtDay1 = try XCTUnwrap(dataset.sleeps[1].score?.sleepNeeded.needFromSleepDebtMilli)
        let debtDay2 = try XCTUnwrap(dataset.sleeps[2].score?.sleepNeeded.needFromSleepDebtMilli)
        let debtDay3 = try XCTUnwrap(dataset.sleeps[3].score?.sleepNeeded.needFromSleepDebtMilli)

        XCTAssertEqual(debtDay0, 0)
        XCTAssertGreaterThan(debtDay1, 3_600_000, "Short night must create substantial sleep debt")
        XCTAssertLessThan(debtDay2, Int(Double(debtDay1) * 0.60), "Baseline sleep must decay debt (~0.55x), never runaway")
        XCTAssertLessThan(debtDay3, Int(Double(debtDay2) * 0.60), "Subsequent baseline sleep must keep decaying debt")
    }

    func testLogarithmicStrainAndZoneDurations() {
        let maxHR = 200

        // Empty safe handling
        let empty = LocalBiometricScorer.computeStrain(heartRates: [], maxHeartRate: maxHR)
        XCTAssertEqual(empty.strain, 0.0)
        XCTAssertEqual(empty.zones.totalMilli, 0)

        // 1 sample in each of Z0..Z5 at 60s interval -> 60_000 ms in every zone
        // Z0: 80 (<100), Z1: 110 (100-119), Z2: 130 (120-139), Z3: 150 (140-159), Z4: 170 (160-179), Z5: 190 (>=180)
        let onePerZone = LocalBiometricScorer.computeStrain(
            heartRates: [80, 110, 130, 150, 170, 190],
            maxHeartRate: maxHR,
            sampleIntervalSeconds: 60.0
        )
        XCTAssertEqual(onePerZone.zones.zoneZeroMilli, 60_000)
        XCTAssertEqual(onePerZone.zones.zoneOneMilli, 60_000)
        XCTAssertEqual(onePerZone.zones.zoneTwoMilli, 60_000)
        XCTAssertEqual(onePerZone.zones.zoneThreeMilli, 60_000)
        XCTAssertEqual(onePerZone.zones.zoneFourMilli, 60_000)
        XCTAssertEqual(onePerZone.zones.zoneFiveMilli, 60_000)

        // Logarithmic diminishing returns & strict monotonicity
        let run30Min = LocalBiometricScorer.computeStrain(
            heartRates: Array(repeating: 156, count: 30),
            maxHeartRate: maxHR,
            sampleIntervalSeconds: 60.0
        )
        let run60Min = LocalBiometricScorer.computeStrain(
            heartRates: Array(repeating: 156, count: 60),
            maxHeartRate: maxHR,
            sampleIntervalSeconds: 60.0
        )
        let hiit60Min = LocalBiometricScorer.computeStrain(
            heartRates: Array(repeating: 186, count: 60),
            maxHeartRate: maxHR,
            sampleIntervalSeconds: 60.0
        )

        XCTAssertGreaterThan(run30Min.strain, 6.0)
        XCTAssertGreaterThan(run60Min.strain, run30Min.strain)
        XCTAssertLessThan(run60Min.strain, run30Min.strain * 2.0, "WHOOP strain must scale logarithmically (sub-additive)")
        XCTAssertGreaterThan(hiit60Min.strain, run60Min.strain, "Higher HR zones must yield higher strain")
        XCTAssertLessThanOrEqual(hiit60Min.strain, 21.0)
    }

    func testMultiDayAndSparseDatasetReconstruction() throws {
        let profile = WhoopProfile(userId: 77, email: "ble@local", firstName: "Youssef", lastName: "BLE")
        let body = WhoopBodyMeasurement(heightMeter: 1.79, weightKilogram: 75.0, maxHeartRate: 190)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        let refDayStart = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 0, minute: 0, second: 0))!
        let refDate = refDayStart.addingTimeInterval(20 * 3_600)

        // 1. Empty & sparse single-day safety (no NaNs, no crashes)
        let emptyDS = LocalBiometricScorer.buildDataset(
            from: [],
            profile: profile,
            bodyMeasurement: body,
            referenceDate: refDate
        )
        XCTAssertEqual(emptyDS.source, .bluetooth)
        XCTAssertTrue(emptyDS.cycles.isEmpty)

        let sparseSample = BleSensorSample(
            timestamp: Int64(refDayStart.addingTimeInterval(14 * 3_600).timeIntervalSince1970),
            heartRate: 68,
            rrIntervalsMs: [880, 892],
            source: .realtime
        )
        let sparseDS = LocalBiometricScorer.buildDataset(
            from: [sparseSample],
            profile: profile,
            bodyMeasurement: body,
            referenceDate: refDate
        )
        XCTAssertEqual(sparseDS.cycles.count, 1)
        XCTAssertFalse(try XCTUnwrap(sparseDS.cycles.first?.score?.strain).isNaN)

        // 2. Multi-day physiological simulation (6 days at 60-second cadence):
        //    - Days 0..3: baseline sleep (23:00 -> 06:30, RHR ~52 bpm, HRV ~70 ms)
        //    - Day 4: peak recovery night (22:45 -> 07:00, RHR ~47 bpm, HRV ~105 ms) + 40-min afternoon run (HR 156 bpm >= 62% of 190)
        //    - Day 5 (today): fatigued night (00:30 -> 06:00, RHR ~61 bpm, HRV ~32 ms) + brief 5-min HR spike (must NOT trigger >=10m workout!)
        var samples: [BleSensorSample] = []

        for dayOffset in -5...0 {
            let dayStart = calendar.date(byAdding: .day, value: dayOffset, to: refDayStart)!
            let dayUnix = Int64(dayStart.timeIntervalSince1970)

            let sleepOnsetOffsetSec: Int64
            let sleepWakeOffsetSec: Int64
            let sleepBaseHR: Int
            let rrHalfSwing: Int

            if dayOffset == -1 {
                // Day 4: Super-recovered night
                sleepOnsetOffsetSec = -75 * 60 // 22:45
                sleepWakeOffsetSec = 7 * 3_600 // 07:00
                sleepBaseHR = 47
                rrHalfSwing = 52 // |diff| = 104 ms -> rMSSD ~ 104 ms
            } else if dayOffset == 0 {
                // Day 5: Fatigued / overreached night
                sleepOnsetOffsetSec = 30 * 60  // 00:30
                sleepWakeOffsetSec = 6 * 3_600 // 06:00
                sleepBaseHR = 61
                rrHalfSwing = 16 // |diff| = 32 ms -> rMSSD ~ 32 ms
            } else {
                // Days 0..3: Stable baseline nights
                sleepOnsetOffsetSec = -60 * 60 // 23:00
                sleepWakeOffsetSec = 6 * 3_600 + 30 * 60 // 06:30
                sleepBaseHR = 52
                rrHalfSwing = 35 // |diff| = 70 ms -> rMSSD ~ 70 ms
            }

            // Generate overnight sleep samples every 60s
            let meanRR = max(700, min(1_400, 60_000 / sleepBaseHR))
            var t = dayUnix + sleepOnsetOffsetSec
            var stepIdx = 0
            while t < dayUnix + sleepWakeOffsetSec {
                let phaseMod = (stepIdx % 90)
                let hrMod = phaseMod < 35 ? 0 : (phaseMod > 60 ? 4 : 2)
                samples.append(
                    BleSensorSample(
                        timestamp: t,
                        heartRate: sleepBaseHR + hrMod,
                        rrIntervalsMs: [meanRR - rrHalfSwing, meanRR + rrHalfSwing],
                        accelMagnitudeG: 1.00,
                        skinContact: true,
                        skinTempRaw: 3_340,
                        spo2RawRed: 9_750,
                        spo2RawIr: 10_000,
                        respirationRaw: 1_440,
                        source: .historical
                    )
                )
                t += 60
                stepIdx += 1
            }

            // Daytime resting/light samples (09:00 -> 19:00)
            var dt = dayUnix + 9 * 3_600
            while dt < dayUnix + 19 * 3_600 {
                var hr = 68
                var accel = 1.03

                // Day 4 (-1): 40-minute sustained run from 17:00 to 17:40 (HR 156 >= 118 threshold)
                if dayOffset == -1 && dt >= dayUnix + 17 * 3_600 && dt < dayUnix + 17 * 3_600 + 40 * 60 {
                    hr = 156
                    accel = (dt % 120 == 0) ? 1.55 : 0.75
                }

                // Day 5 (0): 5-minute stair climb spike from 12:00 to 12:05 (< 10 min -> must NOT be a workout)
                if dayOffset == 0 && dt >= dayUnix + 12 * 3_600 && dt < dayUnix + 12 * 3_600 + 5 * 60 {
                    hr = 148
                }

                samples.append(
                    BleSensorSample(
                        timestamp: dt,
                        heartRate: hr,
                        rrIntervalsMs: [60_000 / hr],
                        accelMagnitudeG: accel,
                        skinContact: true,
                        source: .historical
                    )
                )
                dt += 60
            }
        }

        let dataset = LocalBiometricScorer.buildDataset(
            from: samples,
            profile: profile,
            bodyMeasurement: body,
            referenceDate: refDate
        )

        XCTAssertEqual(dataset.source, .bluetooth)
        XCTAssertEqual(dataset.cycles.count, 6)
        XCTAssertEqual(dataset.sleeps.count, 6)
        XCTAssertEqual(dataset.recoveries.count, 6)
        XCTAssertEqual(dataset.workouts.count, 1, "Only the 40-min bout (>=10 min) should be scored as a workout")

        let workout = try XCTUnwrap(dataset.workouts.first)
        let wScore = try XCTUnwrap(workout.score)
        XCTAssertGreaterThan(wScore.strain, 10.0)
        XCTAssertEqual(wScore.averageHeartRate, 156)
        XCTAssertGreaterThanOrEqual(wScore.zoneDurations.totalMilli, 40 * 60 * 1_000)

        // Breathing, oxygen and temperature are uncalibrated on this strap: no figure rather than a wrong one.
        XCTAssertTrue(dataset.sleeps.allSatisfy { $0.score?.respiratoryRate == nil })
        XCTAssertTrue(dataset.recoveries.allSatisfy { $0.score?.spo2Percentage == nil })
        XCTAssertTrue(dataset.recoveries.allSatisfy { $0.score?.skinTempCelsius == nil })

        // Verify sleep stage durations sum cleanly to totalInBedTimeMilli
        for sleep in dataset.sleeps {
            let st = try XCTUnwrap(sleep.score?.stageSummary)
            let stageSum = st.totalAwakeTimeMilli
                + st.totalNoDataTimeMilli
                + st.totalLightSleepTimeMilli
                + st.totalSlowWaveSleepTimeMilli
                + st.totalRemSleepTimeMilli
            XCTAssertEqual(stageSum, st.totalInBedTimeMilli)
            XCTAssertGreaterThan(st.totalSlowWaveSleepTimeMilli, 0)
            XCTAssertGreaterThan(st.totalRemSleepTimeMilli, 0)
        }

        // Personalized 21-day z-score recovery: super-recovered Day 4 must score much higher than fatigued Day 5!
        let recDay4 = try XCTUnwrap(dataset.recoveries[4].score)
        let recDay5 = try XCTUnwrap(dataset.recoveries[5].score)
        XCTAssertGreaterThan(try XCTUnwrap(recDay4.hrvRmssdMilli), 95.0)
        XCTAssertLessThan(try XCTUnwrap(recDay5.hrvRmssdMilli), 40.0)
        XCTAssertLessThan(recDay4.restingHeartRate, recDay5.restingHeartRate)
        XCTAssertGreaterThan(recDay4.recoveryScore, 75.0, "High HRV + low RHR relative to baseline must score Green")
        XCTAssertLessThan(recDay5.recoveryScore, 40.0, "Suppressed HRV + elevated RHR must score low Yellow/Red")

        // Verify full compatibility with NoopAnalyticsEngine & CoachTelemetryBuilder
        let snapshot = NoopAnalyticsEngine.buildSnapshot(dataset: dataset, journal: [:], scenario: .balanced)
        XCTAssertEqual(snapshot.mode, .bluetooth)
        XCTAssertEqual(snapshot.days.count, 6)
        let telemetry = CoachTelemetryBuilder.build(
            snapshot: snapshot,
            selectedDate: snapshot.latestDay.date,
            athleteMemory: []
        )
        XCTAssertEqual(telemetry.dataMode, .bluetooth)
        XCTAssertNotNil(telemetry.hrvZScore)
        XCTAssertNotNil(telemetry.rhrZScore)
    }

    func testSleepIgnoresEveningSittingBlipPreservesMotionlessRemAndRealBathroomTrip() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let midnight = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 0, minute: 0))!
        let refDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12, minute: 0))!
        let dayStart = Int64(midnight.timeIntervalSince1970)
        let profile = WhoopProfile(userId: 1, email: "test@noop.local", firstName: "Test", lastName: "User")
        let body = WhoopBodyMeasurement(heightMeter: 1.78, weightKilogram: 75.0, maxHeartRate: 191)

        var samples: [BleSensorSample] = []
        // 20:30 -> 23:45 awake evening (with a brief 3-min calm sitting blip at 21:06)
        for minuteOffset in -210 ..< -15 {
            let base = dayStart + Int64(minuteOffset * 60)
            let isCalmBlip = (-174 ... -172).contains(minuteOffset) // 21:06-21:08
            let hr = isCalmBlip ? 64 : 84
            for sec in stride(from: 0, to: 60, by: 10) {
                let g = isCalmBlip ? 0.954 : (sec % 20 == 0 ? 1.09 : 0.93)
                samples.append(BleSensorSample(
                    timestamp: base + Int64(sec),
                    heartRate: hr,
                    rrIntervalsMs: [Int(60_000 / hr)],
                    accelMagnitudeG: g,
                    skinContact: true,
                    source: .historical
                ))
            }
        }

        // 23:45 -> 06:45 actual sleep (7h), with:
        // - WHOOP 4.0 static gravity offset (~0.954 g when completely motionless)
        // - 03:45 -> 03:47 (3 min) real bathroom trip (HR 92, high movement SD)
        // - 05:15 -> 05:30 (15 min) motionless REM (HR 66, sd_g ~ 0.0002)
        for minuteOffset in -15 ..< 405 {
            let base = dayStart + Int64(minuteOffset * 60)
            let isBathroom = (225 ... 227).contains(minuteOffset)
            let isMotionlessRem = (315 ..< 330).contains(minuteOffset)
            let hr = isBathroom ? 92 : (isMotionlessRem ? 66 : 53)
            for sec in stride(from: 0, to: 60, by: 10) {
                let g: Double
                if isBathroom {
                    g = sec % 20 == 0 ? 1.12 : 0.90
                } else {
                    g = 0.954 + (sec % 20 == 0 ? 0.0002 : -0.0002)
                }
                samples.append(BleSensorSample(
                    timestamp: base + Int64(sec),
                    heartRate: hr,
                    rrIntervalsMs: [Int(60_000 / hr)],
                    accelMagnitudeG: g,
                    skinContact: true,
                    source: .historical
                ))
            }
        }

        let dataset = LocalBiometricScorer.buildDataset(
            from: samples,
            profile: profile,
            bodyMeasurement: body,
            referenceDate: refDate
        )
        let sleep = try XCTUnwrap(dataset.sleeps.last)
        let score = try XCTUnwrap(sleep.score)
        let summary = score.stageSummary

        // Sleep must NOT start at 21:06; it must start near 23:45 (after 23:30)
        let iso = ISO8601DateFormatter()
        let sleepStart = try XCTUnwrap(iso.date(from: sleep.start))
        let cutoff2330 = cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 23, minute: 30))!
        XCTAssertGreaterThanOrEqual(sleepStart, cutoff2330, "Brief 21:06 sitting blip must not anchor sleep start")

        // Real 3-min bathroom trip must be detected, while motionless REM must NOT inflate awake time
        XCTAssertGreaterThanOrEqual(summary.disturbanceCount, 1)
        XCTAssertLessThanOrEqual(summary.disturbanceCount, 3)
        XCTAssertLessThan(summary.totalAwakeTimeMilli, 15 * 60 * 1_000, "Motionless REM must not be classified as awake")
        XCTAssertGreaterThan(summary.totalRemSleepTimeMilli, 10 * 60 * 1_000, "Motionless REM must be preserved as REM")
    }
}
