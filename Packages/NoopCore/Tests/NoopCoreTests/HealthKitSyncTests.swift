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

    func testMergeWorkoutsDeduplicatesByUUIDAndPreservesManualSessions() {
        let manualId = UUID()
        let hkId = UUID()
        let t1 = Date(timeIntervalSince1970: 1_700_000_000)
        let t2 = Date(timeIntervalSince1970: 1_700_010_000)

        let manual = ManualSession(id: manualId, date: "2026-12-22", sportId: 45, start: t1, minutes: 50)
        let hkOld = ManualSession(id: hkId, date: "2026-12-22", sportId: 0, start: t2, minutes: 30)
        let hkUpdated = ManualSession(id: hkId, date: "2026-12-22", sportId: 0, start: t2, minutes: 35)
        let hkZero = ManualSession(id: UUID(), date: "2026-12-22", sportId: 63, start: t2, minutes: 0)

        let merged = HealthKitSyncLogic.mergeWorkouts(local: [manual, hkOld], imported: [hkUpdated, hkZero])
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[0], manual)
        XCTAssertEqual(merged[1], hkUpdated)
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
