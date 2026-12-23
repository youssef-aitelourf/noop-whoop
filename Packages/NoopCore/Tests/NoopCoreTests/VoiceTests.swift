import XCTest
@testable import NoopCore

final class VoiceTests: XCTestCase {
    func testWavHeader() {
        let file = WavAudio.file(pcm16: Data([1, 2, 3, 4]), sampleRate: 16_000)
        XCTAssertEqual([UInt8](file), [
            0x52, 0x49, 0x46, 0x46, 40, 0, 0, 0, 0x57, 0x41, 0x56, 0x45,
            0x66, 0x6D, 0x74, 0x20, 16, 0, 0, 0, 1, 0, 1, 0,
            0x80, 0x3E, 0, 0, 0x00, 0x7D, 0, 0, 2, 0, 16, 0,
            0x64, 0x61, 0x74, 0x61, 4, 0, 0, 0, 1, 2, 3, 4,
        ])
    }

    func testLevel() {
        XCTAssertEqual(SpeechLevel.decibels(pcm16: Data()), SpeechLevel.silence)
        XCTAssertEqual(SpeechLevel.decibels(pcm16: Data(count: 320)), SpeechLevel.silence)
        // Half of full scale.
        let half = Data((0..<160).flatMap { _ in [UInt8(0x00), 0x40] })
        XCTAssertEqual(SpeechLevel.decibels(pcm16: half), -6.02, accuracy: 0.01)
        XCTAssertEqual(SpeechLevel.normalized(SpeechLevel.silence), 0)
        XCTAssertEqual(SpeechLevel.normalized(0), 1)
    }

    /// Feeds levels every tenth of a second until the detector stops, and says when and why.
    private func stop(_ level: (Double) -> Float) -> (SpeechEndDetector.Decision, Double) {
        var detector = SpeechEndDetector()
        for step in 1...700 {
            let time = Double(step) / 10
            let decision = detector.hear(level(time), at: time)
            if decision != .listening { return (decision, time) }
        }
        return (.listening, 70)
    }

    /// Words with short pauses, over a room.
    private func talk(_ time: Double, from start: Double, to end: Double, room: Float, voice: Float) -> Float {
        time > start && time <= end && Int(time * 10) % 4 != 0 ? voice : room
    }

    func testNothingSaidStopsAfterFiveSeconds() {
        for room: Float in [-160, -70, -55, -35] {
            let result = stop { _ in room }
            XCTAssertEqual(result.0, .nothingSaid, "\(room)")
            XCTAssertEqual(result.1, 5, accuracy: 0.01)
        }
    }

    func testStopsTwoSecondsAfterSpeech() {
        for (room, voice): (Float, Float) in [(-70, -40), (-60, -25), (-38, -20)] {
            let result = stop { talk($0, from: 1, to: 4, room: room, voice: voice) }
            XCTAssertEqual(result.0, .finished, "\(room)")
            XCTAssertEqual(result.1, 6, accuracy: 0.2)
        }
    }

    func testSpeechAtOnceIsHeard() {
        let result = stop { $0 <= 0.6 ? -28 : -62 }
        XCTAssertEqual(result.0, .finished)
        XCTAssertEqual(result.1, 2.6, accuracy: 0.05)
    }

    func testAKnockIsNotSpeech() {
        XCTAssertEqual(stop { $0 == 1 ? -10 : -65 }.0, .nothingSaid)
    }

    func testAPauseDoesNotStop() {
        let result = stop { max(talk($0, from: 1, to: 2, room: -65, voice: -30), talk($0, from: 3.5, to: 5, room: -65, voice: -30)) }
        XCTAssertEqual(result.1, 7, accuracy: 0.2)
    }

    func testNoiseThatRisesStops() {
        let result = stop { $0 < 3 ? talk($0, from: 1, to: 3, room: -65, voice: -30) : -36 }
        XCTAssertEqual(result.0, .finished)
        XCTAssertLessThan(result.1, 14)
    }

    func testSpeechWithoutEndStopsAtOneMinute() {
        let result = stop { talk($0, from: 1, to: 100, room: -65, voice: -30) }
        XCTAssertEqual(result.0, .tooLong)
        XCTAssertEqual(result.1, 60, accuracy: 0.01)
    }
}
