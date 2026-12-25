import Foundation
import XCTest
@testable import NoopCore

final class SessionHistoryTests: XCTestCase {
    private func instant(_ text: String) -> Date {
        try! Date(text, strategy: .iso8601)
    }

    private func session(_ date: String, _ start: String, _ minutes: Int, sport: Int = 0) -> ManualSession {
        ManualSession(date: date, sportId: sport, start: instant(start), minutes: minutes)
    }

    private func workout(
        _ id: String, _ start: String, _ end: String, kilojoules: Double? = 1_255.2, sport: Int = 0
    ) -> WhoopWorkout {
        let zones = WhoopZoneDurations(
            zoneZeroMilli: 0, zoneOneMilli: 0, zoneTwoMilli: 0,
            zoneThreeMilli: 0, zoneFourMilli: 0, zoneFiveMilli: 0
        )
        let score = kilojoules.map {
            WhoopWorkoutScore(
                strain: 10, averageHeartRate: 130, maxHeartRate: 170, kilojoules: $0,
                percentRecorded: 100, zoneDurations: zones
            )
        }
        return WhoopWorkout(
            id: id, userId: 1, createdAt: start, updatedAt: start, start: start, end: end,
            timezoneOffset: "+01:00", sportId: sport, scoreState: score == nil ? .pendingScore : .scored, score: score
        )
    }

    private func entries(
        _ sessions: [ManualSession] = [], _ workouts: [(date: String, workout: WhoopWorkout)] = [],
        merges: Bool = true, kilograms: Double? = 80
    ) -> [SessionEntry] {
        SessionHistory.entries(sessions: sessions, workouts: workouts, merges: merges) { _ in kilograms }
    }

    func testDailyMinutesCountAWorkoutRecordedTwiceOnce() {
        let all = entries(
            [
                session("2026-12-24", "2026-12-24T10:00:00Z", 60),
                session("2026-12-24", "2026-12-24T18:00:00Z", 20),
            ],
            [("2026-12-24", workout("w", "2026-12-24T10:00:00Z", "2026-12-24T11:00:00Z"))]
        )
        let points = SessionHistory.points(all, ending: "2026-12-25", count: 3)
        XCTAssertEqual(points.map(\.date), ["2026-12-23", "2026-12-24", "2026-12-25"])
        // A rest day has no value rather than zero minutes.
        XCTAssertEqual(points.map(\.value), [nil, 80, nil])
        let span = DaySpan(start: points[0].date, end: points[2].date)
        XCTAssertEqual(all.within(span).count, 2)
        XCTAssertEqual(all.within(span).minutes, 80)
    }

    func testSessionsOutsideThePeriodAreNotTotalled() {
        let all = entries([session("2026-12-01", "2026-12-01T10:00:00Z", 30)])
        let span = DaySpan(start: "2026-12-19", end: "2026-12-25")
        XCTAssertEqual(all.within(span), [])
        XCTAssertNil(all.within(span).kilocalories)
    }

    func testSessionsPageOpensOnTheLatestDayWithOne() {
        let all = entries([
            session("2026-12-20", "2026-12-20T10:00:00Z", 30),
            session("2026-12-22", "2026-12-22T10:00:00Z", 30),
        ])
        XCTAssertEqual(SessionHistory.openingDay(all, today: "2026-12-25"), "2026-12-22")
        // Seven days, today included.
        XCTAssertEqual(SessionHistory.openingDay(all, today: "2026-12-28"), "2026-12-22")
        XCTAssertEqual(SessionHistory.openingDay(all, today: "2026-12-29"), "2026-12-29")
        XCTAssertEqual(SessionHistory.openingDay([], today: "2026-12-25"), "2026-12-25")
    }

    func testWeeksStartOnMonday() {
        XCTAssertEqual(SessionHistory.monday(of: "2026-12-21"), "2026-12-21")
        XCTAssertEqual(SessionHistory.monday(of: "2026-12-23"), "2026-12-21")
        XCTAssertEqual(SessionHistory.monday(of: "2026-12-27"), "2026-12-21")
        XCTAssertEqual(SessionHistory.monday(of: "2026-12-20"), "2026-12-14")
    }

    func testWeekAcrossTheNewYear() {
        let all = entries([
            session("2026-12-31", "2026-12-31T10:00:00Z", 30),
            session("2027-01-02", "2027-01-02T10:00:00Z", 45),
        ])
        let weeks = SessionHistory.weeks(all, today: "2027-01-05")
        XCTAssertEqual(weeks.map(\.monday), ["2026-12-28"])
        XCTAssertEqual(weeks.first?.sunday, "2027-01-03")
        XCTAssertEqual(weeks.first?.relation, .previous)
        XCTAssertEqual(weeks.first?.minutes, 75)
        XCTAssertEqual(weeks.first?.entries.map(\.date), ["2027-01-02", "2026-12-31"])
    }

    func testWeekOfADaylightSavingChangeHasSevenDays() {
        // Europe moves its clocks on Sunday 29 March 2026.
        let all = entries([session("2026-03-29", "2026-03-29T01:30:00Z", 30)])
        let week = SessionHistory.week(containing: "2026-03-29", in: all, today: "2026-03-30")
        XCTAssertEqual(week.days.map(\.date), [
            "2026-03-23", "2026-03-24", "2026-03-25", "2026-03-26", "2026-03-27", "2026-03-28", "2026-03-29",
        ])
        XCTAssertEqual(week.days.map(\.minutes), [0, 0, 0, 0, 0, 0, 30])
        XCTAssertEqual(week.relation, .previous)
    }

    func testEmptyWeek() {
        let all = entries([session("2026-12-01", "2026-12-01T10:00:00Z", 30)])
        let week = SessionHistory.week(containing: "2026-12-23", in: all, today: "2026-12-23")
        XCTAssertTrue(week.entries.isEmpty)
        XCTAssertEqual(week.minutes, 0)
        XCTAssertNil(week.kilocalories)
        XCTAssertEqual(week.relation, .current)
        XCTAssertEqual(week.days.count, 7)
    }

    func testSameEffortCountsOnceWithWhoopFiguresAndTypedExercises() {
        var typed = session("2026-12-22", "2026-12-22T18:10:00Z", 60, sport: 45)
        typed.exercises = [SessionExercise(name: "Squat", sets: 3)]
        let all = entries(
            [typed],
            [("2026-12-22", workout("w", "2026-12-22T18:00:00.000Z", "2026-12-22T19:00:00.000Z"))]
        )
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all[0].id, "w")
        XCTAssertEqual(all[0].minutes, 60)
        XCTAssertEqual(all[0].kilocalories!, 300, accuracy: 0.01)
        XCTAssertEqual(all[0].sessions.first?.exercises?.first?.name, "Squat")
    }

    func testLessThanHalfOverlapStaysTwoSessions() {
        let all = entries(
            [session("2026-12-22", "2026-12-22T18:40:00Z", 60)],
            [("2026-12-22", workout("w", "2026-12-22T18:00:00Z", "2026-12-22T19:00:00Z"))]
        )
        XCTAssertEqual(all.count, 2)
    }

    func testTwoTypedPartsOfOneWorkoutAreBothAttached() {
        let all = entries(
            [session("2026-12-22", "2026-12-22T18:00:00Z", 20), session("2026-12-22", "2026-12-22T18:20:00Z", 40)],
            [("2026-12-22", workout("w", "2026-12-22T18:00:00Z", "2026-12-22T19:00:00Z"))]
        )
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all[0].sessions.count, 2)
    }

    func testExampleWorkoutsNeverAbsorbATypedSession() {
        let all = entries(
            [session("2026-12-22", "2026-12-22T18:00:00Z", 60)],
            [("2026-12-22", workout("w", "2026-12-22T18:00:00Z", "2026-12-22T19:00:00Z"))],
            merges: false
        )
        XCTAssertEqual(all.count, 2)
    }

    func testFutureSessionsAreKeptInTheirOwnWeek() {
        let all = entries([
            session("2026-12-30", "2026-12-30T10:00:00Z", 30),
            session("2026-12-22", "2026-12-22T10:00:00Z", 30),
        ])
        let weeks = SessionHistory.weeks(all, today: "2026-12-23")
        XCTAssertEqual(weeks.map(\.monday), ["2026-12-28", "2026-12-21"])
        XCTAssertEqual(weeks.map(\.relation), [.other, .current])
    }

    func testMissingWeightGivesNoCalories() {
        let all = entries([session("2026-12-22", "2026-12-22T10:00:00Z", 30)], kilograms: nil)
        XCTAssertNil(all[0].kilocalories)
        XCTAssertNil(SessionHistory.weeks(all, today: "2026-12-23")[0].kilocalories)
    }

    func testWorkoutWithoutScoreIsPending() {
        let all = entries(
            [], [("2026-12-22", workout("w", "2026-12-22T18:00:00Z", "2026-12-22T18:30:00Z", kilojoules: nil))]
        )
        XCTAssertTrue(all[0].isScorePending)
        XCTAssertNil(all[0].kilocalories)
        XCTAssertEqual(all[0].minutes, 30)
    }
}
