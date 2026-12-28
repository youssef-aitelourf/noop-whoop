import Foundation
import XCTest
@testable import NoopCore

final class Whoop4StepTests: XCTestCase {
    private let sampleRate = 100.0
    private let minuteAlignedStart: TimeInterval = 1_800_000_000 // divisible by 60

    // MARK: Synthetic frames and signals

    /// A frame whose raw layout is `totalSize` bytes, with 100 three-axis samples at offsets 89/289/489.
    private func frame(
        packetType: UInt8 = 43,
        cmd: UInt8 = 41,
        totalSize: Int = 1296,
        x: [Int16] = Array(repeating: 0, count: 100),
        y: [Int16] = Array(repeating: 0, count: 100),
        z: [Int16] = Array(repeating: 0, count: 100)
    ) -> Data {
        var payload = [UInt8](repeating: 0, count: totalSize - 11)
        func write(_ samples: [Int16], atRawOffset rawOffset: Int) {
            let start = rawOffset - 7 // header 4 bytes + type, seq, cmd
            for (index, sample) in samples.prefix(100).enumerated() {
                let value = UInt16(bitPattern: sample)
                payload[start + 2 * index] = UInt8(value & 0xFF)
                payload[start + 2 * index + 1] = UInt8(value >> 8)
            }
        }
        write(x, atRawOffset: Whoop4RawDataDecoder.accelXOffset)
        write(y, atRawOffset: Whoop4RawDataDecoder.accelYOffset)
        write(z, atRawOffset: Whoop4RawDataDecoder.accelZOffset)
        return Whoop4Frame.encode(packetType: packetType, seq: 1, cmd: cmd, payload: Data(payload))
    }

    private func parsed(_ data: Data) throws -> Whoop4Frame {
        try XCTUnwrap(Whoop4Frame.validateAndParse(data))
    }

    private func walkingMagnitudes(
        duration: Double = 20,
        frequency: Double = 1.6,
        amplitude: Double = 0.3,
        baseline: Double = 1.0
    ) -> [Double] {
        let count = Int(duration * sampleRate)
        return (0..<count).map { index in
            let time = Double(index) / sampleRate
            return baseline + amplitude * sin(2 * .pi * frequency * time)
        }
    }

    private func stream(
        _ magnitudes: [Double],
        blockSize: Int = 100,
        start: TimeInterval,
        counter: inout Whoop4StepCounter
    ) {
        var offset = 0
        var block = 0
        while offset < magnitudes.count {
            let end = min(offset + blockSize, magnitudes.count)
            let slice = Array(magnitudes[offset..<end])
            counter.ingest(magnitudes: slice, at: start + Double(block))
            offset = end
            block += 1
        }
        counter.finish()
    }

    // MARK: Decoding

    func testDecodesRealtimeRawFrameAndRejectsOpticalAndShortFrames() throws {
        var z = [Int16](repeating: 1024, count: 100)
        z[99] = 4096
        let x = [Int16](repeating: 4096, count: 100)
        let y = [Int16](repeating: -2048, count: 100)

        let raw = try parsed(frame(x: x, y: y, z: z))
        XCTAssertEqual(raw.rawFrame.count, 1296)
        XCTAssertEqual(raw.packetType, 43)
        XCTAssertEqual(raw.cmd, 41)

        let magnitudes = try XCTUnwrap(Whoop4RawDataDecoder.decodeAccelMagnitudes(from: raw))
        XCTAssertEqual(magnitudes.count, 100)
        let expected = (1.0 + 0.25 + 0.0625 as Double).squareRoot()
        for index in 0..<99 {
            XCTAssertEqual(magnitudes[index], expected, accuracy: 1e-12)
        }
        XCTAssertEqual(magnitudes[99], (1.0 + 0.25 + 1.0 as Double).squareRoot(), accuracy: 1e-12)

        // Real WHOOP 4.0 straps also emit identical 100 Hz IMU frames with cmd 43 (1928 bytes).
        let rawCmd43 = try parsed(frame(cmd: 43, totalSize: 1928, x: x, y: y, z: z))
        let magnitudes43 = try XCTUnwrap(Whoop4RawDataDecoder.decodeAccelMagnitudes(from: rawCmd43))
        XCTAssertEqual(magnitudes43.count, 100)
        XCTAssertEqual(magnitudes43[0], expected, accuracy: 1e-12)
        XCTAssertEqual(magnitudes43[99], (1.0 + 0.25 + 1.0 as Double).squareRoot(), accuracy: 1e-12)

        // Optical frames (cmd 0) and other types are ignored, never decoded as movement.
        let opticalData = frame(cmd: 0, x: x, y: y, z: z)
        XCTAssertNil(Whoop4RawDataDecoder.decodeAccelMagnitudes(from: try parsed(opticalData)))
        let otherType = frame(packetType: 42, x: x, y: y, z: z)
        XCTAssertNil(Whoop4RawDataDecoder.decodeAccelMagnitudes(from: try parsed(otherType)))

        // Under 1296 bytes is not a realtime raw data frame.
        let short = frame(totalSize: 1295, x: x, y: y, z: z)
        XCTAssertNil(Whoop4RawDataDecoder.decodeAccelMagnitudes(from: try parsed(short)))

        // The counter consumes a valid frame and refuses an optical one.
        var counter = Whoop4StepCounter()
        let start = minuteAlignedStart
        XCTAssertFalse(counter.ingest(frame: try parsed(opticalData), at: start))
        XCTAssertTrue(counter.ingest(frame: raw, at: start))
        counter.finish()
    }

    // MARK: Counting

    func testWalkingSinusoidCountsAbout32StepsInBatchAndStreaming() {
        let magnitudes = walkingMagnitudes(duration: 20, frequency: 1.6, amplitude: 0.3)
        let batch = Whoop4StepCounter.countSteps(in: magnitudes, startTimestamp: minuteAlignedStart)
        XCTAssertEqual(Double(batch.totalSteps), 32, accuracy: 2)
        XCTAssertEqual(batch.stepsByMinute.values.reduce(0, +), batch.totalSteps)

        var counter = Whoop4StepCounter()
        stream(magnitudes, start: minuteAlignedStart, counter: &counter)

        XCTAssertEqual(counter.totalSteps, batch.totalSteps)
        XCTAssertEqual(counter.stepsByMinute, batch.stepsByMinute)
    }

    func testStreamingDecodedFramesMatchesBatchOnSameSamples() throws {
        var frames: [Whoop4Frame] = []
        for block in 0..<20 {
            let z = (0..<100).map { index -> Int16 in
                let time = (Double(block * 100 + index)) / sampleRate
                let value = 1.0 + 0.3 * sin(2 * .pi * 1.6 * time)
                return Int16((value * 4096).rounded())
            }
            frames.append(try parsed(frame(z: z)))
        }

        let batchMagnitudes = Whoop4RawDataDecoder.decodeMagnitudes(from: frames)
        XCTAssertEqual(batchMagnitudes.count, 2000)
        let batch = Whoop4StepCounter.countSteps(in: batchMagnitudes, startTimestamp: minuteAlignedStart)
        XCTAssertEqual(Double(batch.totalSteps), 32, accuracy: 2)

        var counter = Whoop4StepCounter()
        for (block, frame) in frames.enumerated() {
            XCTAssertTrue(counter.ingest(frame: frame, at: minuteAlignedStart + Double(block)))
        }
        counter.finish()

        XCTAssertEqual(counter.totalSteps, batch.totalSteps)
        XCTAssertEqual(counter.stepsByMinute, batch.stepsByMinute)
    }

    func testStationaryNoiseAndIsolatedGesturesCountNothing() {
        let duration = 20.0
        let stationary = (0..<Int(duration * sampleRate)).map { index -> Double in
            let time = Double(index) / sampleRate
            return 1.0
                + 0.003 * sin(2 * .pi * 7.3 * time)
                + 0.002 * sin(2 * .pi * 13.1 * time)
                + 0.0015 * sin(2 * .pi * 2.1 * time)
        }
        XCTAssertEqual(Whoop4StepCounter.countSteps(in: stationary).totalSteps, 0)

        let singleBump = (0..<Int(10 * sampleRate)).map { index -> Double in
            let time = Double(index) / sampleRate
            return 1.0 + 0.5 * exp(-pow((time - 5.0) / 0.05, 2))
        }
        XCTAssertEqual(Whoop4StepCounter.countSteps(in: singleBump).totalSteps, 0)

        var counter = Whoop4StepCounter()
        stream(singleBump, start: minuteAlignedStart, counter: &counter)
        XCTAssertEqual(counter.totalSteps, 0)

        // Two isolated bumps are still not a walk (needs 3 consecutive peaks).
        let doubleBump = (0..<Int(10 * sampleRate)).map { index -> Double in
            let time = Double(index) / sampleRate
            let first = exp(-pow((time - 5.0) / 0.05, 2))
            let second = exp(-pow((time - 5.6) / 0.05, 2))
            return 1.0 + 0.5 * first + 0.5 * second
        }
        XCTAssertEqual(Whoop4StepCounter.countSteps(in: doubleBump).totalSteps, 0)

        // The continuity filter is configurable: a single gesture can be counted when asked.
        XCTAssertEqual(Whoop4StepCounter.countSteps(in: singleBump, minimumConsecutivePeaks: 1).totalSteps, 1)
    }

    func testStepsAreCountedPerMinuteAndAggregatedByLocalDay() {
        let magnitudes = walkingMagnitudes(duration: 20, frequency: 1.6, amplitude: 0.3)
        let start = minuteAlignedStart + 55 // crosses the minute boundary at +60 s
        let result = Whoop4StepCounter.countSteps(in: magnitudes, startTimestamp: start)
        XCTAssertEqual(result.stepsByMinute.count, 2)
        XCTAssertEqual(result.stepsByMinute[Int((start + 5.0) / 60.0)].map { $0 > 0 }, true)
        XCTAssertEqual(result.stepsByMinute[Int((start + 10.0) / 60.0)].map { $0 > 0 }, true)
        XCTAssertEqual(result.stepsByMinute.values.reduce(0, +), result.totalSteps)

        let utc = TimeZone(secondsFromGMT: 0)!
        let days = Whoop4StepCounter.stepsByDay(
            fromMinuteCounts: [0: 10, 720: 20, 1439: 5, 1440: 7],
            timeZone: utc
        )
        XCTAssertEqual(days, ["1970-01-01": 35, "1970-01-02": 7])
    }

    func testThresholdIsClamped() {
        XCTAssertEqual(Whoop4StepCounter(thresholdG: 0.001).thresholdG, 0.03, accuracy: 1e-12)
        XCTAssertEqual(Whoop4StepCounter(thresholdG: 9).thresholdG, 0.25, accuracy: 1e-12)
        XCTAssertEqual(Whoop4StepCounter(thresholdG: 0.07).thresholdG, 0.07, accuracy: 1e-12)
        XCTAssertEqual(Whoop4StepCounter(minimumConsecutivePeaks: 0).minimumConsecutivePeaks, 1)
    }

    // MARK: Merge iPhone / WHOOP

    func testMergerGivesPriorityToPhonePerMinuteWithoutDoubleCounting() {
        let merged = StepMerger.mergeMinutes(
            phoneByMinute: [100: 20, 101: 15, 102: 0],
            strapByMinute: [100: 10, 101: 0, 102: 12, 103: 8]
        )
        // Minute 100: phone 20 (not 30). Minute 101: phone 15. Minute 102: strap 12. Minute 103: strap 8.
        XCTAssertEqual(merged.total, 55)
        XCTAssertEqual(merged.phoneSteps, 35)
        XCTAssertEqual(merged.strapAddedSteps, 20)
        XCTAssertEqual(merged.source, .merged)
    }

    func testMergerSourcesAndEmptyCases() {
        let phoneOnly = StepMerger.mergeMinutes(phoneByMinute: [10: 5], strapByMinute: [10: 9])
        XCTAssertEqual(phoneOnly, MergedDaySteps(total: 5, phoneSteps: 5, strapAddedSteps: 0, source: .phone))

        let strapOnly = StepMerger.mergeMinutes(phoneByMinute: [10: 0], strapByMinute: [10: 9, 11: 4])
        XCTAssertEqual(strapOnly, MergedDaySteps(total: 13, phoneSteps: 0, strapAddedSteps: 13, source: .strap))

        let none = StepMerger.mergeMinutes(phoneByMinute: [:], strapByMinute: [:])
        XCTAssertEqual(none, MergedDaySteps(total: 0, phoneSteps: 0, strapAddedSteps: 0, source: .none))
        XCTAssertTrue(none.isEmpty)

        let zeros = StepMerger.mergeMinutes(phoneByMinute: [1: 0], strapByMinute: [1: -4])
        XCTAssertEqual(zeros, MergedDaySteps(total: 0, phoneSteps: 0, strapAddedSteps: 0, source: .none))
    }

    func testMergeDayTotalPrefersMinuteDetailThenPhoneTotalThenStrap() {
        // Minute detail available: same as the per-minute merge.
        let byMinute = StepMerger.mergeDayTotal(
            phoneDayTotal: 999,
            phoneByMinute: [100: 20, 101: 15],
            strapByMinute: [100: 10, 102: 12]
        )
        XCTAssertEqual(byMinute, MergedDaySteps(total: 47, phoneSteps: 35, strapAddedSteps: 12, source: .merged))

        // No minute detail, phone day total present: the phone wins alone, WHOOP adds nothing.
        let phoneDay = StepMerger.mergeDayTotal(
            phoneDayTotal: 8_000,
            phoneByMinute: nil,
            strapByMinute: [100: 10, 101: 20]
        )
        XCTAssertEqual(phoneDay, MergedDaySteps(total: 8_000, phoneSteps: 8_000, strapAddedSteps: 0, source: .phone))

        // An empty minute table is not detail: the day total is used.
        let emptyDetail = StepMerger.mergeDayTotal(
            phoneDayTotal: 1_200,
            phoneByMinute: [:],
            strapByMinute: [100: 30]
        )
        XCTAssertEqual(emptyDetail, MergedDaySteps(total: 1_200, phoneSteps: 1_200, strapAddedSteps: 0, source: .phone))

        // Phone absent or zero: the WHOOP fills the day.
        let strapDay = StepMerger.mergeDayTotal(
            phoneDayTotal: nil,
            phoneByMinute: nil,
            strapByMinute: [100: 10, 101: 20]
        )
        XCTAssertEqual(strapDay, MergedDaySteps(total: 30, phoneSteps: 0, strapAddedSteps: 30, source: .strap))

        let zeroPhone = StepMerger.mergeDayTotal(
            phoneDayTotal: 0,
            phoneByMinute: [100: 0],
            strapByMinute: [100: 7]
        )
        XCTAssertEqual(zeroPhone, MergedDaySteps(total: 7, phoneSteps: 0, strapAddedSteps: 7, source: .strap))

        // Neither has anything: explicit zero, never invented.
        let nothing = StepMerger.mergeDayTotal(phoneDayTotal: nil, phoneByMinute: nil, strapByMinute: [:])
        XCTAssertEqual(nothing, MergedDaySteps(total: 0, phoneSteps: 0, strapAddedSteps: 0, source: .none))
    }

    // MARK: Calibration

    func testCalibrationSessionDifferenceAndCoding() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let end = start.addingTimeInterval(180)
        let session = StepCalibrationSession(
            startedAt: start,
            endedAt: end,
            phoneSteps: 400,
            strapSteps: 401,
            thresholdUsedG: 0.07,
            recommendedThresholdG: 0.065
        )
        XCTAssertEqual(session.stepDifference, 1)
        XCTAssertEqual(try XCTUnwrap(session.percentDifference), 0.25, accuracy: 1e-9)

        let noReference = StepCalibrationSession(
            startedAt: start, endedAt: end, phoneSteps: 0, strapSteps: 5, thresholdUsedG: 0.07
        )
        XCTAssertNil(noReference.percentDifference)

        let encoded = try JSONEncoder().encode(session)
        let decoded = try JSONDecoder().decode(StepCalibrationSession.self, from: encoded)
        XCTAssertEqual(decoded, session)
        XCTAssertEqual(decoded.id, session.id)
    }

    func testRecommendThresholdConvergesTowardPhoneReference() throws {
        // 1.6 Hz walk: strong peaks for 12.5 s, then weaker ones (0.085 g) for the rest.
        let signal = (0..<2000).map { index -> Double in
            let time = Double(index) / sampleRate
            let amplitude = time < 12.5 ? 0.30 : 0.085
            return 1.0 + amplitude * sin(2 * .pi * 1.6 * time)
        }
        let lowThresholdSteps = Whoop4StepCounter.countSteps(in: signal, thresholdG: 0.06).totalSteps
        let highThresholdSteps = Whoop4StepCounter.countSteps(in: signal, thresholdG: 0.11).totalSteps
        XCTAssertGreaterThanOrEqual(lowThresholdSteps, 30)
        XCTAssertLessThan(highThresholdSteps, lowThresholdSteps)

        // Phone saw the full walk: the recommendation must recover the matching count.
        let lowRecommended = try XCTUnwrap(
            StepCalibration.recommendThreshold(
                for: signal,
                referencePhoneSteps: lowThresholdSteps,
                currentThresholdG: 0.07
            )
        )
        XCTAssertEqual(StepCalibration.thresholdGrid.contains(lowRecommended), true)
        XCTAssertEqual(
            Whoop4StepCounter.countSteps(in: signal, thresholdG: lowRecommended).totalSteps,
            lowThresholdSteps
        )

        // Phone missed the weak steps: the recommendation moves up and stops counting them.
        let highRecommended = try XCTUnwrap(
            StepCalibration.recommendThreshold(
                for: signal,
                referencePhoneSteps: highThresholdSteps,
                currentThresholdG: 0.07
            )
        )
        XCTAssertEqual(StepCalibration.thresholdGrid.contains(highRecommended), true)
        XCTAssertEqual(
            Whoop4StepCounter.countSteps(in: signal, thresholdG: highRecommended).totalSteps,
            highThresholdSteps
        )
        XCTAssertNotEqual(lowRecommended, highRecommended)
    }

    func testRecommendThresholdNeedsEnoughReferenceSteps() {
        let signal = walkingMagnitudes(duration: 20)
        XCTAssertNil(
            StepCalibration.recommendThreshold(for: signal, referencePhoneSteps: 19, currentThresholdG: 0.07)
        )
        XCTAssertNil(
            StepCalibration.recommendThreshold(for: signal, referencePhoneSteps: 0, currentThresholdG: 0.07)
        )
        XCTAssertNil(
            StepCalibration.recommendThreshold(for: [], referencePhoneSteps: 100, currentThresholdG: 0.07)
        )
        // Flat stationary signal with 0 detected strap steps must never fabricate a threshold.
        let flatSignal = [Double](repeating: 1.0, count: 2_000)
        XCTAssertNil(
            StepCalibration.recommendThreshold(for: flatSignal, referencePhoneSteps: 100, currentThresholdG: 0.07)
        )
        XCTAssertNotNil(
            StepCalibration.recommendThreshold(for: signal, referencePhoneSteps: 20, currentThresholdG: 0.07)
        )
    }

    func testCombineRecommendedThresholdWeightsRecentValidSessions() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func session(_ offset: TimeInterval, phone: Int, recommended: Double?) -> StepCalibrationSession {
            StepCalibrationSession(
                startedAt: start.addingTimeInterval(offset),
                endedAt: start.addingTimeInterval(offset + 180),
                phoneSteps: phone,
                strapSteps: phone,
                thresholdUsedG: 0.07,
                recommendedThresholdG: recommended
            )
        }
        let sessions = [
            session(0, phone: 100, recommended: 0.080),
            session(200, phone: 300, recommended: 0.090),
            session(400, phone: 100, recommended: 0.120),
            session(600, phone: 500, recommended: nil),
        ]
        let combined = StepCalibration.combineRecommendedThreshold(sessions: sessions)
        let expected = (0.080 * 100 + 0.090 * 300 + 0.120 * 100) / 500.0
        XCTAssertEqual(combined, expected, accuracy: 1e-9)

        XCTAssertEqual(StepCalibration.combineRecommendedThreshold(sessions: []), 0.07, accuracy: 1e-12)
        XCTAssertEqual(
            StepCalibration.combineRecommendedThreshold(
                sessions: [session(0, phone: 500, recommended: nil)],
                fallback: 0.065
            ),
            0.065,
            accuracy: 1e-12
        )
    }

    func testFinishClearsRawTailBeforeResumingStreamAfterGap() {
        let walkA = walkingMagnitudes(duration: 10, frequency: 1.6, amplitude: 0.3, baseline: 1.0)
        let walkB = walkingMagnitudes(duration: 10, frequency: 1.6, amplitude: 0.3, baseline: 1.0)

        // Independent batch counts for each segment.
        let startA = minuteAlignedStart
        let startB = minuteAlignedStart + 60 // 50 s gap after walkA
        let expectedA = Whoop4StepCounter.countSteps(in: walkA, startTimestamp: startA)
        let expectedB = Whoop4StepCounter.countSteps(in: walkB, startTimestamp: startB)

        // Streaming with a finish() at the BLE gap must isolate walkB from walkA's rawTail.
        var counter = Whoop4StepCounter()
        stream(walkA, start: startA, counter: &counter)
        XCTAssertEqual(counter.totalSteps, expectedA.totalSteps)

        stream(walkB, start: startB, counter: &counter)
        XCTAssertEqual(counter.totalSteps, expectedA.totalSteps + expectedB.totalSteps)
        XCTAssertEqual(counter.stepsByMinute[Int(startA / 60.0)], expectedA.totalSteps)
        XCTAssertEqual(counter.stepsByMinute[Int(startB / 60.0)], expectedB.totalSteps)

        // Resuming with a flat 1.0 g signal after a high-baseline segment + finish() must count 0 spurious steps.
        var gapCounter = Whoop4StepCounter(minimumConsecutivePeaks: 1)
        gapCounter.ingest(magnitudes: [Double](repeating: 3.0, count: 200), at: startA)
        gapCounter.finish()
        XCTAssertEqual(gapCounter.totalSteps, 0)

        gapCounter.ingest(magnitudes: [Double](repeating: 1.0, count: 500), at: startA + 10)
        gapCounter.finish()
        XCTAssertEqual(gapCounter.totalSteps, 0)
    }
}
