import Foundation
import NoopCore
import XCTest

final class LocalDayDSTTests: XCTestCase {
    private let paris = TimeZone(identifier: "Europe/Paris")!

    private func utc(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    func testSpringForwardKeepsWallClock() {
        XCTAssertEqual(LocalDay.date("2027-03-28", minutes: 8 * 60, timeZone: paris), utc("2027-03-28T06:00:00Z"))
    }

    func testFallBackKeepsWallClock() {
        XCTAssertEqual(LocalDay.date("2027-10-31", minutes: 8 * 60, timeZone: paris), utc("2027-10-31T07:00:00Z"))
    }

    func testOrdinaryDayAndNextDayMinutes() {
        XCTAssertEqual(LocalDay.date("2027-01-15", minutes: 8 * 60, timeZone: paris), utc("2027-01-15T07:00:00Z"))
        // Past midnight: the next day's wall clock, across the change of time too.
        XCTAssertEqual(LocalDay.date("2027-03-27", minutes: 24 * 60 + 8 * 60, timeZone: paris), utc("2027-03-28T06:00:00Z"))
    }

    func testNotADay() {
        XCTAssertNil(LocalDay.date("2027-03", minutes: 0, timeZone: paris))
    }
}
