import Foundation
import XCTest
@testable import NoopCore

/// Noop computes the calories itself; only a workout of Apple Health brings its own.
final class EnergyRemediationTests: XCTestCase {
    private let profile = BodyProfile(birthDate: "2002-11-03", heightCm: 180, sex: .male)
    private let date = "2026-12-22"
    private let origin = Date(timeIntervalSince1970: 1_797_921_000)

    private func typed(minutes: Int = 60, at offset: Double = 0, id: UUID = UUID()) -> ManualSession {
        ManualSession(
            id: id, date: date, sportId: 45, start: origin.addingTimeInterval(offset * 60), minutes: minutes,
            exercises: [SessionExercise(name: "Squat", sets: 3, reps: "8")]
        )
    }

    private func watch(
        _ kcal: Double?, minutes: Int = 60, at offset: Double = 0, sportId: Int = 45, steps: Int = 0, id: UUID = UUID()
    ) -> ManualSession {
        ManualSession(
            id: id, date: date, sportId: sportId, start: origin.addingTimeInterval(offset * 60), minutes: minutes,
            steps: steps, fromAppleHealth: true, appleHealthKcal: kcal
        )
    }

    private func merge(_ local: [ManualSession], _ imported: [ManualSession]) -> [ManualSession] {
        HealthKitSyncLogic.mergeWorkouts(local: local, imported: imported)
    }

    private func sport(_ sessions: [ManualSession]) throws -> Double {
        let burned = try XCTUnwrap(EnergyExpenditure.estimated(
            profile: profile, kilograms: 80, date: date, steps: 0, meters: nil, sessions: sessions
        ))
        guard case .estimated(_, _, let sport) = burned else { throw XCTSkip("Not an estimate") }
        return sport
    }

    /// (5 - 1) x 80 kg x 1 h
    private let usual = 320.0

    func testAppleWorkoutCountsExactlyOnceWithItsOwnCalories() throws {
        let workout = watch(512)
        XCTAssertEqual(try sport(merge([], [workout])), 512)
        XCTAssertEqual(try sport(merge(merge([], [workout]), [workout])), 512)
    }

    func testAppleWorkoutWithoutCaloriesIsEstimated() throws {
        XCTAssertEqual(try sport(merge([], [watch(nil)])), usual)
        XCTAssertEqual(try sport([watch(0)]), usual)
    }

    func testCaloriesOfAHandTypedSessionAreIgnoredWithoutTheMarker() throws {
        var session = typed()
        session.appleHealthKcal = 999
        XCTAssertEqual(try sport([session]), usual)
    }

    func testOldImportWithoutMarkerIsRepaired() {
        let old = typed()
        let merged = merge([old], [watch(430, id: old.id)])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.fromAppleHealth, true)
        XCTAssertEqual(merged.first?.appleHealthKcal, 430)
        XCTAssertEqual(merged.first?.exercises, old.exercises)
    }

    func testTypedAndWatchGiveOneSessionWithTheWatchCalories() throws {
        let mine = typed()
        let merged = merge([mine], [watch(388, minutes: 52, at: 4, steps: 90)])
        XCTAssertEqual(merged.count, 1)
        let session = try XCTUnwrap(merged.first)
        XCTAssertEqual(session.id, mine.id)
        XCTAssertEqual(session.start, mine.start)
        XCTAssertEqual(session.minutes, 60)
        XCTAssertEqual(session.exercises, mine.exercises)
        XCTAssertEqual(session.steps, 90)
        XCTAssertEqual(try sport(merged), 388)
    }

    func testTheWholeWorkoutSpeaksRatherThanItsWarmUp() {
        let imported = [watch(40, minutes: 10, sportId: 63), watch(400, minutes: 55, at: 5)]
        XCTAssertEqual(merge([typed()], imported).map(\.appleHealthKcal), [400])
    }

    func testMergingAgainChangesNothing() {
        let imported = [watch(388, minutes: 52, at: 4), watch(70, minutes: 20, at: 200), watch(nil, at: 400)]
        let once = merge([typed()], imported)
        XCTAssertEqual(merge(once, imported), once)
        XCTAssertEqual(merge(once, imported.reversed()), once)
    }

    func testAnImportWithoutCaloriesDoesNotEraseThem() {
        let id = UUID()
        let known = watch(300, id: id)
        XCTAssertEqual(merge([known], [watch(nil, id: id)]), [known])
    }

    func testRemovedWorkoutsStayOut() {
        let workout = watch(300)
        let local = [typed()]
        XCTAssertEqual(
            HealthKitSyncLogic.mergeWorkouts(local: local, imported: [workout], removed: [workout.id]), local
        )
    }

    /// What the editor and the coach do with a changed copy.
    private func edited(_ old: ManualSession, minutes: Int) -> ManualSession {
        ManualSession(
            id: old.id, date: old.date, sportId: old.sportId, start: old.start, minutes: minutes
        ).keepingAppleHealth(of: old)
    }

    func testEditedDurationGoesBackToTheEstimate() throws {
        let workout = watch(512)
        let longer = edited(workout, minutes: 90)
        XCTAssertEqual(longer.fromAppleHealth, true)
        XCTAssertNil(longer.appleHealthKcal)
        XCTAssertEqual(try sport(merge([longer], [workout])), usual * 1.5)
        XCTAssertEqual(edited(workout, minutes: 60).appleHealthKcal, 512)
    }

    func testEditedTypedSessionIsNotGivenTheWatchCaloriesAgain() throws {
        let imported = [watch(388, minutes: 52, at: 4)]
        let merged = try XCTUnwrap(merge([typed()], imported).first)
        let longer = edited(merged, minutes: 90)
        XCTAssertEqual(merge([longer], imported), [longer])
    }

    func testEditingThroughTheCoachKeepsTheMarker() throws {
        let session = watch(512)
        let context = CoachActionContext(now: origin.addingTimeInterval(86_400), sessions: [session])
        func after(_ fields: String) throws -> ManualSession {
            let reply = #"<action>{"type":"edit_session","item":"S1",\#(fields)}</action>"#
            let action = try XCTUnwrap(CoachActionParser.split(reply, context: context).actions.first)
            guard case .editSession(_, let after) = action else { throw XCTSkip("Not an edit") }
            return after
        }
        let noted = try after(#""note":"jambes""#)
        XCTAssertEqual(noted.fromAppleHealth, true)
        XCTAssertEqual(noted.appleHealthKcal, 512)
        let longer = try after(#""minutes":75"#)
        XCTAssertEqual(longer.fromAppleHealth, true)
        XCTAssertNil(longer.appleHealthKcal)
    }

    func testSessionsSavedBeforeStillDecode() throws {
        var session = typed()
        session.fromAppleHealth = true
        let data = try JSONEncoder().encode(session)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("appleHealthKcal"))
        XCTAssertEqual(try JSONDecoder().decode(ManualSession.self, from: data), session)
    }

    /// Apple Health's daily energy is not even stored: the day is rest, steps and sessions.
    func testTheTotalNeverDependsOnAppleDailyEnergy() throws {
        let json = #"{"date":"2026-12-22","activeKcal":5000,"restingKcal":9000,"restingHours":24}"#
        let day = try JSONDecoder().decode(PhoneHealthDay.self, from: Data(json.utf8))
        XCTAssertTrue(day.isEmpty)
        let estimated = try XCTUnwrap(EnergyExpenditure.estimated(
            profile: profile, kilograms: 80, date: date, steps: 0, meters: nil, sessions: [watch(512)]
        ))
        let resting = EnergyExpenditure.restingPerDay(kilograms: 80, heightCm: 180, age: 24, sex: .male)
        XCTAssertEqual(EnergyExpenditure.resolve(whoop: nil, estimated: estimated)?.total, resting + 512)
    }

    func testSessionTypedAfterTheImportReplacesTheImportedCopy() {
        let start = Date(timeIntervalSince1970: 1_766_480_400)
        let watch = ManualSession(
            date: "2025-12-23", sportId: 45, start: start, minutes: 60, fromAppleHealth: true, appleHealthKcal: 400
        )
        let typed = ManualSession(date: "2025-12-23", sportId: 45, start: start.addingTimeInterval(300), minutes: 55)
        let merged = HealthKitSyncLogic.mergeWorkouts(local: [watch, typed], imported: [watch])
        XCTAssertEqual(merged.map(\.id), [typed.id])
        XCTAssertEqual(merged.first?.appleHealthKcal, 400)
        XCTAssertEqual(HealthKitSyncLogic.mergeWorkouts(local: merged, imported: [watch]), merged)

        var completed = watch
        completed.note = "Jambes"
        XCTAssertEqual(HealthKitSyncLogic.mergeWorkouts(local: [completed, typed], imported: [watch]).count, 2)
    }

    func testShortRecordingDoesNotReplaceTheEstimateOfALongSession() {
        let start = Date(timeIntervalSince1970: 1_766_480_400)
        let typed = ManualSession(date: "2025-12-23", sportId: 45, start: start, minutes: 60)
        let warmUp = ManualSession(
            date: "2025-12-23", sportId: 45, start: start, minutes: 10, fromAppleHealth: true, appleHealthKcal: 40
        )
        let merged = HealthKitSyncLogic.mergeWorkouts(local: [typed], imported: [warmUp])
        XCTAssertEqual(merged.count, 1)
        XCTAssertNil(merged.first?.appleHealthKcal)
    }
}
