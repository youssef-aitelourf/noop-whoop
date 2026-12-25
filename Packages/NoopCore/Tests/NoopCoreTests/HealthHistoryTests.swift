import Foundation
import XCTest
@testable import NoopCore

final class HealthHistoryTests: XCTestCase {
    private let today = "2026-12-25"

    private func day(_ offset: Int) -> String {
        TrendSeries.points(ending: today, count: offset + 1) { _ in nil }[0].date
    }

    private func session(daysAgo: Int, id: UUID = UUID()) -> ManualSession {
        ManualSession(
            id: id, date: day(daysAgo), sportId: 0,
            start: Date(timeIntervalSince1970: 1_790_000_000 - Double(daysAgo) * 86_400), minutes: 30
        )
    }

    // MARK: Which kinds are read

    func testEveryEnabledKindIsReadFarOnce() {
        var preferences = HealthKitSyncPreferences(isEnabled: true)
        XCTAssertEqual(preferences.pendingLongRead, [.steps, .weight, .workouts, .vitals])
        preferences.markLongRead([.steps, .weight, .workouts, .vitals])
        XCTAssertEqual(preferences.pendingLongRead, [])
    }

    func testAKindTurnedOnLaterGetsItsOwnLongRead() {
        var preferences = HealthKitSyncPreferences(isEnabled: true, syncWorkouts: false)
        preferences.markLongRead(preferences.pendingLongRead)
        preferences.syncWorkouts = true
        XCTAssertEqual(preferences.pendingLongRead, [.workouts])
        XCTAssertFalse(preferences.restricted(to: [.workouts]).syncSteps)
        XCTAssertFalse(preferences.restricted(to: [.workouts]).syncWeight)
        XCTAssertFalse(preferences.restricted(to: [.workouts]).readsVitals)
        XCTAssertTrue(preferences.restricted(to: [.workouts]).syncWorkouts)
    }

    func testAKindTurnedOffIsReadFarAgain() {
        var preferences = HealthKitSyncPreferences(isEnabled: true)
        preferences.markLongRead(preferences.pendingLongRead)
        preferences.syncVitals = false
        preferences.forgetUnreadKinds()
        preferences.syncVitals = true
        XCTAssertEqual(preferences.pendingLongRead, [.vitals])
    }

    func testOldPreferencesDecodeWithEverythingStillToRead() throws {
        let json = #"{"isEnabled":true,"syncWeight":true,"syncSteps":true,"syncNutrition":true,"syncWorkouts":true}"#
        let preferences = try JSONDecoder().decode(HealthKitSyncPreferences.self, from: Data(json.utf8))
        XCTAssertEqual(preferences.pendingLongRead.count, 4)
    }

    // MARK: Merging

    func testLongReadAddsOldDaysAndNeverReplacesOrBringsBack() {
        let typed = session(daysAgo: 400)
        let deleted = session(daysAgo: 500)
        let records = HealthRecords(
            steps: [day(1): 9000],
            weights: [WeightEntry(date: day(600), kilograms: 80)],
            sessions: [typed]
        )
        let imported = HealthKitSnapshot(
            steps: [day(1): 4000, day(700): 5000],
            weights: [WeightEntry(date: day(600), kilograms: 90), WeightEntry(date: day(650), kilograms: 82),
                      WeightEntry(date: day(660), kilograms: 83)],
            workouts: [deleted, session(daysAgo: 400), session(daysAgo: 729)]
        )
        let merged = records.merging(
            imported, kinds: [.steps, .weight, .workouts], removedWeightDays: [day(660)],
            removedWorkouts: [deleted.id], today: today, isLongRead: true
        )
        XCTAssertEqual(merged.steps, [day(1): 9000, day(700): 5000])
        XCTAssertEqual(merged.weights.map(\.kilograms), [82, 80])
        XCTAssertEqual(merged.sessions.count, 2, "The same effort counts once, the deleted one stays out")
    }

    func testKindsNotReadAreLeftAlone() {
        let records = HealthRecords(phoneDays: [day(3): PhoneHealthDay(date: day(3), asleepMinutes: 400)])
        let merged = records.merging(HealthKitSnapshot(), kinds: [.steps], today: today, isLongRead: true)
        XCTAssertEqual(merged, records)
    }

    func testPhoneDaysAreKeptTwoYears() {
        let records = HealthRecords(phoneDays: [
            day(729): PhoneHealthDay(date: day(729), asleepMinutes: 1),
            day(730): PhoneHealthDay(date: day(730), asleepMinutes: 2),
            day(200): PhoneHealthDay(date: day(200), asleepMinutes: 3),
            day(2): PhoneHealthDay(date: day(2), asleepMinutes: 4),
        ])
        let imported = HealthKitSnapshot(vitals: [day(1): PhoneHealthDay(date: day(1), asleepMinutes: 5)])
        let merged = records.merging(imported, kinds: [.vitals], today: today, isLongRead: false)
        XCTAssertEqual(Set(merged.phoneDays.keys), [day(729), day(200), day(1)])
    }

    func testLongReadKeepsTheRecentDaysOfTheLaterSync() {
        let records = HealthRecords(phoneDays: [
            day(2): PhoneHealthDay(date: day(2), asleepMinutes: 420),
            day(100): PhoneHealthDay(date: day(100), asleepMinutes: 1),
        ])
        let imported = HealthKitSnapshot(vitals: [
            day(2): PhoneHealthDay(date: day(2), asleepMinutes: 100),
            day(100): PhoneHealthDay(date: day(100), asleepMinutes: 300),
            day(5): PhoneHealthDay(date: day(5), asleepMinutes: 310),
        ])
        let merged = records.merging(imported, kinds: [.vitals], today: today, isLongRead: true)
        XCTAssertEqual(merged.phoneDays.mapValues(\.asleepMinutes), [day(2): 420, day(5): 310, day(100): 300])
    }

    // MARK: Deletions over two years

    func testTwoYearsOfDeletionsAreRemembered() {
        var preferences = HealthKitSyncPreferences(isEnabled: true, lastSyncedAt: Date(timeIntervalSince1970: 0))
        let ids = (0..<1460).map { _ in UUID() }
        for id in ids { preferences.markWorkoutRemoved(id) }
        for offset in 0..<730 { preferences.markWeightRemoved(on: day(offset)) }
        XCTAssertEqual(preferences.removedWorkouts?.count, 1460)
        XCTAssertEqual(preferences.removedWeightDays?.count, 730)
    }

    // MARK: What the coach is sent

    func testOldHistoryDoesNotChangeWhatTheCoachIsSent() {
        let today = LocalDay.today
        func day(_ offset: Int) -> String {
            TrendSeries.points(ending: today, count: offset + 1) { _ in nil }[0].date
        }
        func session(_ offset: Int) -> ManualSession {
            ManualSession(date: day(offset), sportId: 0, start: Date(timeIntervalSince1970: 1_790_000_000), minutes: 30)
        }
        let recent = CoachPhoneData(
            days: [day(0): PhoneHealthDay(date: day(0), asleepMinutes: 420)], steps: [day(0): 5000],
            weights: [WeightEntry(date: day(3), kilograms: 75)], sessions: [session(0)]
        )
        var long = recent
        for offset in [90, 200, 729] {
            long.days[day(offset)] = PhoneHealthDay(date: day(offset), asleepMinutes: 111)
            long.steps[day(offset)] = 111
            long.weights.insert(WeightEntry(date: day(offset), kilograms: 111), at: 0)
            long.sessions.append(session(offset))
        }
        let short = recent.recent(today: today)
        let limited = long.recent(today: today)
        XCTAssertEqual(limited.days, short.days)
        XCTAssertEqual(limited.steps, short.steps)
        XCTAssertEqual(limited.weights, short.weights)
        XCTAssertEqual(limited.sessions.map(\.date), short.sessions.map(\.date))

        let snapshot = NoopAnalyticsEngine.buildSnapshot(dataset: .noWhoopData(), journal: [:], scenario: .balanced)
        let service = NoopCoachService()
        XCTAssertEqual(
            service.buildSystemPrompt(snapshot: snapshot, selectedDate: today, phone: limited),
            service.buildSystemPrompt(snapshot: snapshot, selectedDate: today, phone: short)
        )

        // Without any recent weigh-in, an old one is not brought in either.
        var onlyOld = CoachPhoneData()
        onlyOld.weights = [WeightEntry(date: day(400), kilograms: 111)]
        XCTAssertEqual(onlyOld.recent(today: today).weights, [])
    }
}
