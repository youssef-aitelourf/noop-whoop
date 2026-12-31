import Foundation
import NoopCore
import XCTest

final class InsightTimingTests: XCTestCase {
    private let paris = TimeZone(identifier: "Europe/Paris")!

    private func at(_ day: String, _ hour: Int, _ minute: Int) -> Date {
        LocalDay.date(day, minutes: hour * 60 + minute, timeZone: paris)!
    }

    private func utc(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    private func choose(_ moment: DayMoment?, _ happened: Date?, now: Date, isToday: Bool = true) -> InsightChoice? {
        InsightTiming.choose(lastMoment: moment, happenedAt: happened, now: now, isToday: isToday, timeZone: paris)
    }

    func testBreakfastAt1019IsStaleAt1602() {
        XCTAssertEqual(choose(.breakfast, at("2027-01-05", 10, 19), now: at("2027-01-05", 16, 2)), .live(.day))
    }

    func testLiveCardWithoutFiguresKeepsTheMoment() {
        // Strap only, no steps and no meals: the afternoon has nothing to show, waking up stays.
        XCTAssertEqual(
            InsightTiming.choose(
                lastMoment: .wake, happenedAt: at("2027-01-05", 7, 30), now: at("2027-01-05", 14, 0),
                isToday: true, timeZone: paris, hasFigures: { _ in false }
            ),
            .moment(.wake)
        )
    }

    func testFreshMomentStays() {
        XCTAssertEqual(choose(.lunch, at("2027-01-05", 15, 0), now: at("2027-01-05", 16, 2)), .moment(.lunch))
    }

    func testPastDayKeepsMoment() {
        XCTAssertEqual(
            choose(.breakfast, at("2027-01-04", 8, 0), now: at("2027-01-05", 16, 2), isToday: false), .moment(.breakfast)
        )
    }

    func testEveningAfter18() {
        XCTAssertEqual(choose(.lunch, at("2027-01-05", 12, 30), now: at("2027-01-05", 18, 0)), .live(.evening))
    }

    func testPeriodLimits() {
        XCTAssertEqual(DayPeriod(minutes: 10 * 60 + 59), .morning)
        XCTAssertEqual(DayPeriod(minutes: 11 * 60), .day)
        XCTAssertEqual(DayPeriod(minutes: 17 * 60 + 59), .day)
        XCTAssertEqual(DayPeriod(minutes: 18 * 60), .evening)
    }

    func testDSTDayCountsRealHours() {
        // 31/10/2027: 1:30 summer time, then 2:45 and 3:30 winter time (2 h 15 and 3 h later).
        let moment = utc("2027-10-30T23:30:00Z")
        XCTAssertEqual(choose(.wake, moment, now: utc("2027-10-31T01:45:00Z")), .moment(.wake))
        XCTAssertEqual(choose(.wake, moment, now: utc("2027-10-31T02:30:00Z")), .live(.morning))
    }

    func testNoMomentNoData() {
        XCTAssertNil(choose(nil, nil, now: at("2027-01-05", 16, 2)))
    }

    func testMomentWithoutTimeStays() {
        XCTAssertEqual(choose(.lunch, nil, now: at("2027-01-05", 16, 2)), .moment(.lunch))
    }

    func testLivePeriodsShowTheFiguresOfTheirTimeOfDay() {
        XCTAssertEqual(DayPeriod.morning.factsMoment, .morning)
        XCTAssertEqual(DayPeriod.day.factsMoment, .afternoon)
        XCTAssertEqual(DayPeriod.evening.factsMoment, .evening)
    }
}
