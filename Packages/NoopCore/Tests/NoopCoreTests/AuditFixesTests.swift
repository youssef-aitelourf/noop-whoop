import Foundation
import Testing
@testable import NoopCore

@Suite("Audit Fixes — Battery Event, Strain Target, Coach Today Context")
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
}
