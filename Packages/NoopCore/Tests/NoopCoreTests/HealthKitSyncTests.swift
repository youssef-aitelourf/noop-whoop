import Foundation
import XCTest
@testable import NoopCore

final class HealthKitSyncTests: XCTestCase {
    func testMergeWeightsKeepsLocalDayAndImportsMissingValidDays() {
        let local = [
            WeightEntry(date: "2026-12-20", kilograms: 74.2),
            WeightEntry(date: "2026-12-22", kilograms: 73.8),
        ]
        let imported = [
            WeightEntry(date: "2026-12-19", kilograms: 74.54),
            WeightEntry(date: "2026-12-20", kilograms: 75.0), // local wins
            WeightEntry(date: "2026-12-21", kilograms: 74.0),
            WeightEntry(date: "2026-12-23", kilograms: 5.0),  // out of validRange, ignored
        ]

        let merged = HealthKitSyncLogic.mergeWeights(local: local, imported: imported)
        XCTAssertEqual(merged, [
            WeightEntry(date: "2026-12-19", kilograms: 74.5),
            WeightEntry(date: "2026-12-20", kilograms: 74.2),
            WeightEntry(date: "2026-12-21", kilograms: 74.0),
            WeightEntry(date: "2026-12-22", kilograms: 73.8),
        ])
    }

    func testMergeStepsAndMetersNeverOverwritesDownward() {
        let localSteps = ["2026-12-20": 8500, "2026-12-21": 4000]
        let importedSteps = ["2026-12-20": 6000, "2026-12-21": 11200, "2026-12-22": 9300, "2026-12-19": 0]

        XCTAssertEqual(
            HealthKitSyncLogic.mergeSteps(local: localSteps, imported: importedSteps),
            ["2026-12-20": 8500, "2026-12-21": 11200, "2026-12-22": 9300]
        )

        let localMeters = ["2026-12-20": 6200.0]
        let importedMeters = ["2026-12-20": 5100.0, "2026-12-21": 8400.0, "2026-12-19": -10.0]

        XCTAssertEqual(
            HealthKitSyncLogic.mergeMeters(local: localMeters, imported: importedMeters),
            ["2026-12-20": 6200.0, "2026-12-21": 8400.0]
        )
    }

    private func session(_ sportId: Int, at minute: Double, minutes: Int, id: UUID = UUID()) -> ManualSession {
        ManualSession(
            id: id, date: "2026-12-22", sportId: sportId,
            start: Date(timeIntervalSince1970: 1_700_000_000 + minute * 60), minutes: minutes
        )
    }

    /// Marked as also recorded by Apple Health.
    private func recorded(_ session: ManualSession) -> ManualSession {
        var session = session
        session.fromAppleHealth = true
        return session
    }

    func testMergeWorkoutsAddsNewOnesAndKeepsEditedOnes() {
        let manual = session(45, at: 0, minutes: 50)
        let edited = session(0, at: 200, minutes: 30)
        let sameFromHealth = session(0, at: 200, minutes: 35, id: edited.id)
        let new = session(63, at: 100, minutes: 20)
        let empty = session(63, at: 400, minutes: 0)

        XCTAssertEqual(
            HealthKitSyncLogic.mergeWorkouts(local: [manual, edited], imported: [sameFromHealth, new, empty]),
            [manual, new, recorded(edited)]
        )
    }

    func testTheSameEffortCountsOnce() {
        let manual = session(0, at: 0, minutes: 60)
        let sameRun = session(0, at: 5, minutes: 52)
        let rightAfter = session(44, at: 58, minutes: 20)
        let rightAfterFromStrap = session(44, at: 59, minutes: 20)

        XCTAssertEqual(
            HealthKitSyncLogic.mergeWorkouts(local: [manual], imported: [sameRun, rightAfter, rightAfterFromStrap]),
            [recorded(manual), recorded(rightAfter)]
        )
    }

    func testWhatWasDeletedInNoopDoesNotComeBack() throws {
        let workout = session(0, at: 0, minutes: 30)
        let weight = WeightEntry(date: "2026-12-21", kilograms: 74)

        var never = HealthKitSyncPreferences()
        never.markWeightRemoved(on: weight.date)
        XCTAssertNil(never.removedWeightDays, "Nothing to remember before the first sync")

        var preferences = HealthKitSyncPreferences(isEnabled: true, lastSyncedAt: Date(timeIntervalSince1970: 0))
        preferences.markWeightRemoved(on: weight.date)
        preferences.markWorkoutRemoved(workout.id)
        preferences = try JSONDecoder().decode(
            HealthKitSyncPreferences.self, from: JSONEncoder().encode(preferences)
        )
        XCTAssertEqual(HealthKitSyncLogic.mergeWeights(
            local: [], imported: [weight], removed: preferences.removedWeightDays ?? []
        ), [])
        XCTAssertEqual(HealthKitSyncLogic.mergeWorkouts(
            local: [], imported: [workout], removed: preferences.removedWorkouts ?? []
        ), [])

        preferences.markWeightKept(on: weight.date)
        XCTAssertEqual(preferences.removedWeightDays, [])
    }

    func testNutritionPayloadProducesDeterministicSyncIdentifiers() {
        let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let eaten = Date(timeIntervalSince1970: 1_700_020_000)
        let entry = NutritionEntry(
            id: id,
            date: "2026-12-22",
            meal: .lunch,
            eatenAt: eaten,
            foodId: "ciqual:36018",
            foodName: "Poulet grillé",
            brand: nil,
            source: .ciqual,
            quantity: 150,
            portionLabel: "g",
            grams: 150,
            nutrients: Nutrients(kcal: 248, protein: 46.5, netCarbs: 0, fat: 5.4, alcohol: 0),
            per100: Nutrients(kcal: 165, protein: 31, netCarbs: 0, fat: 3.6, alcohol: 0)
        )

        let payload = HealthKitSyncLogic.nutritionPayload(for: entry)
        XCTAssertEqual(payload.entryId, "11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(payload.syncIdentifier(nutrient: "kcal"), "noop-entry-11111111-2222-3333-4444-555555555555-kcal")
        XCTAssertEqual(payload.kcal, 248)
        XCTAssertEqual(payload.proteinGrams, 46.5)
        XCTAssertEqual(payload.carbsGrams, 0)
        XCTAssertEqual(payload.fatGrams, 5.4)
    }

    func testPersistedStateDecodesLegacyJSONWithoutHealthKitField() throws {
        let legacy = PersistedNoopState()
        let encoded = try JSONEncoder().encode(legacy)
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        obj.removeValue(forKey: "healthKit")
        let stripped = try JSONSerialization.data(withJSONObject: obj)
        let decoded = try JSONDecoder().decode(PersistedNoopState.self, from: stripped)
        XCTAssertNil(decoded.healthKit)
    }
}
