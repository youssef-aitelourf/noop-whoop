import Foundation
import XCTest
@testable import NoopCore

final class AuditShiftLeftTests: XCTestCase {
    private let profile = BodyProfile(birthDate: "2002-11-03", heightCm: 180, sex: .male)
    private let yesterday = "2026-12-22"

    // MARK: EnergyExpenditure.resolve (Apple Health + manual sessions)

    func testManualSessionAddedOnTopOfAppleHealthWithoutDoubleCountingSteps() throws {
        let session = ManualSession(
            date: yesterday,
            sportId: 45, // Musculation (MET 5 -> 4 * 84.5 * 70/60 = 394.33 kcal)
            start: Date(timeIntervalSince1970: 1_797_921_000),
            minutes: 70,
            steps: 1788,
            fromAppleHealth: nil
        )
        let health = EnergyBurned.measured(sport: 320, rest: 1850)
        let estimated = EnergyExpenditure.estimated(
            profile: profile, kilograms: 84.5, date: yesterday,
            steps: 9148, meters: 6450, sessions: [session]
        )

        let resolved = try XCTUnwrap(EnergyExpenditure.resolve(
            whoop: nil, health: health, estimated: estimated,
            sessions: [session], kilograms: 84.5, heightCm: 180
        ))

        guard case .estimated(let resting, let steps, let sport) = resolved else {
            return XCTFail("Expected .estimated combining Apple Health + manual session, got \(resolved)")
        }
        XCTAssertEqual(resting, 1850, accuracy: 0.1)
        XCTAssertEqual(sport, 394.33, accuracy: 0.5)
        // Walking energy of 1788 steps (~56.3 kcal) is deducted from Apple Health active (320 -> ~263.7).
        XCTAssertLessThan(steps, 320)
        XCTAssertGreaterThan(steps, 250)
        XCTAssertGreaterThan(resolved.total, health.total + 300)
    }

    func testAppleHealthWorkoutIsNotDoubleCountedOnTopOfAppleHealth() throws {
        let hkWorkout = ManualSession(
            date: yesterday, sportId: 45, start: Date(), minutes: 60, steps: 0, fromAppleHealth: true
        )
        let health = EnergyBurned.measured(sport: 450, rest: 1850)
        let resolved = try XCTUnwrap(EnergyExpenditure.resolve(
            whoop: nil, health: health, estimated: nil,
            sessions: [hkWorkout], kilograms: 84.5, heightCm: 180
        ))
        XCTAssertEqual(resolved, health)
    }

    func testWhoopMeasuredTakesPriorityOverManualSessionsAndAppleHealth() throws {
        let manual = ManualSession(date: yesterday, sportId: 45, start: Date(), minutes: 60, steps: 0)
        let whoop = EnergyBurned.measured(sport: 500, rest: 1900)
        let health = EnergyBurned.measured(sport: 300, rest: 1850)
        let resolved = try XCTUnwrap(EnergyExpenditure.resolve(
            whoop: whoop, health: health, estimated: nil,
            sessions: [manual], kilograms: 84.5, heightCm: 180
        ))
        XCTAssertEqual(resolved, whoop)
    }

    func testEstimatedEnergyCountsMetersEvenWhenStepsAreZero() throws {
        let est = try XCTUnwrap(EnergyExpenditure.estimated(
            profile: profile, kilograms: 80, date: yesterday,
            steps: 0, meters: 5000, sessions: []
        ))
        guard case .estimated(_, let stepsKcal, _) = est else { return XCTFail() }
        // 0.5 * 80 kg * 5 km = 200 kcal
        XCTAssertEqual(stepsKcal, 200, accuracy: 0.1)
    }

    // MARK: NumericInput (no thousands separators, French & English decimals)

    func testNumericInputFormatsWithoutGroupingSeparators() {
        let fr = Locale(identifier: "fr_FR")
        let en = Locale(identifier: "en_US")

        let frFormatted = NumericInput.format(1250, maxDecimals: 1, locale: fr)
        XCTAssertEqual(frFormatted, "1250")
        XCTAssertEqual(NumericInput.parse(frFormatted), 1250)

        let enFormatted = NumericInput.format(1250.5, maxDecimals: 1, locale: en)
        XCTAssertEqual(enFormatted, "1250.5")
        XCTAssertEqual(NumericInput.parse(enFormatted), 1250.5)

        // Preserves decimals instead of rounding to 0 decimals
        XCTAssertEqual(NumericInput.format(35.5, maxDecimals: 1, locale: fr), "35,5")
        XCTAssertEqual(NumericInput.parse("35,5"), 35.5)
        // Still tolerates narrow no-break spaces if pasted
        XCTAssertEqual(NumericInput.parse("1\u{202F}250,5"), 1250.5)
        XCTAssertNil(NumericInput.parse("   "))
    }

    // MARK: NoopPersistence corrupt file preservation

    func testCorruptStateFileIsPreservedBeforeFallback() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let stateURL = dir.appendingPathComponent("state.json")
        try Data("{corrupt json".utf8).write(to: stateURL)

        let persistence = NoopPersistence(fileURL: stateURL)
        let loaded = persistence.loadState()
        XCTAssertEqual(loaded, PersistedNoopState())

        let contents = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(contents.contains { $0.hasPrefix("state.corrupt-") }, "Expected corrupt backup in \(contents)")
    }
}
