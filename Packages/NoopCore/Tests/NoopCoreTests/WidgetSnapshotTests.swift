import Foundation
import NoopCore
import XCTest

final class WidgetSnapshotTests: XCTestCase {
    private let updated = Date(timeIntervalSince1970: 1_798_700_000)

    func testRoundTripCoding() throws {
        let snapshot = WidgetSnapshot(recovery: 72, strain: 7.4, sleepPercent: 91, battery: 64, updatedAt: updated)
        let data = try JSONEncoder().encode(snapshot)
        XCTAssertEqual(try JSONDecoder().decode(WidgetSnapshot.self, from: data), snapshot)
    }

    func testMissingValuesStayMissing() throws {
        let snapshot = WidgetSnapshot(recovery: nil, strain: 3.1, sleepPercent: nil, battery: nil, updatedAt: updated)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertNil(decoded.recovery)
        XCTAssertNil(decoded.sleepPercent)
        XCTAssertNil(decoded.battery)
    }

    func testStaleAfterTwelveHours() {
        let snapshot = WidgetSnapshot(recovery: 72, strain: 7.4, sleepPercent: 91, battery: 64, updatedAt: updated)
        XCTAssertFalse(snapshot.isStale(now: updated.addingTimeInterval(11 * 3_600 + 59 * 60)))
        XCTAssertTrue(snapshot.isStale(now: updated.addingTimeInterval(12 * 3_600 + 60)))
    }

    private var paris: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }

    /// 2027-01-05 at `hour`:`minute`, Paris time.
    private func jan5(_ hour: Int, _ minute: Int = 0, day: Int = 5) -> Date {
        paris.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute))!
    }

    func testYesterdaysFiguresAreNotShownAsTodays() {
        // Written at 22:00, read at 8:00: 10 h only, but the day changed.
        let snapshot = WidgetSnapshot(recovery: 72, strain: 7.4, sleepPercent: 91, battery: 64, updatedAt: jan5(22))
        let morning = jan5(8, day: 6)
        XCTAssertTrue(snapshot.isStale(now: morning, calendar: paris))
        let shown = snapshot.shown(at: morning, calendar: paris)
        XCTAssertNil(shown.recovery)
        XCTAssertNil(shown.strain)
        XCTAssertNil(shown.sleepPercent)
        XCTAssertEqual(shown.battery, 64)
        XCTAssertEqual(snapshot.shown(at: jan5(23), calendar: paris), snapshot)
    }

    func testStaleExactlyAfterTwelveHours() {
        let snapshot = WidgetSnapshot(recovery: 72, strain: 7.4, sleepPercent: 91, battery: 64, updatedAt: jan5(8))
        XCTAssertFalse(snapshot.isStale(now: jan5(20), calendar: paris))
        XCTAssertTrue(snapshot.isStale(now: jan5(20).addingTimeInterval(1), calendar: paris))
    }

    func testTimelineChangesAtMidnightAndWhenStale() {
        let morning = WidgetSnapshot(recovery: 72, strain: 7.4, sleepPercent: 91, battery: 64, updatedAt: jan5(8))
        XCTAssertEqual(
            WidgetSnapshot.entryDates(for: morning, now: jan5(9), calendar: paris),
            [jan5(9), jan5(20).addingTimeInterval(1), jan5(0, day: 6)]
        )
        let evening = WidgetSnapshot(recovery: 72, strain: 7.4, sleepPercent: 91, battery: 64, updatedAt: jan5(22))
        XCTAssertEqual(WidgetSnapshot.entryDates(for: evening, now: jan5(23), calendar: paris), [jan5(23), jan5(0, day: 6)])
        XCTAssertEqual(WidgetSnapshot.entryDates(for: evening, now: jan5(1, day: 6), calendar: paris), [jan5(1, day: 6)])
        XCTAssertEqual(WidgetSnapshot.entryDates(for: nil, now: jan5(9), calendar: paris), [jan5(9)])
    }

    func testEveryFigureCountsForAReload() {
        let base = WidgetSnapshot(recovery: 72, strain: 7.4, sleepPercent: 91, battery: 64, updatedAt: updated)
        for changed in [
            WidgetSnapshot(recovery: 72, strain: 7.5, sleepPercent: 91, battery: 64, updatedAt: updated),
            WidgetSnapshot(recovery: 72, strain: 7.4, sleepPercent: nil, battery: 64, updatedAt: updated),
            WidgetSnapshot(recovery: 72, strain: 7.4, sleepPercent: 91, battery: 63, updatedAt: updated),
        ] {
            XCTAssertFalse(base.hasSameFigures(as: changed))
        }
    }

    func testStoreSavesAndLoads() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "widget-test-\(UUID().uuidString)"))
        XCTAssertNil(WidgetSnapshot.load(from: defaults))
        let snapshot = WidgetSnapshot(recovery: 40, strain: nil, sleepPercent: 80, battery: 12, updatedAt: updated)
        snapshot.save(to: defaults)
        XCTAssertEqual(WidgetSnapshot.load(from: defaults), snapshot)
    }

    func testUnchangedFiguresNeedNoReload() {
        let a = WidgetSnapshot(recovery: 72, strain: 7.4, sleepPercent: 91, battery: 64, updatedAt: updated)
        let b = WidgetSnapshot(recovery: 72, strain: 7.4, sleepPercent: 91, battery: 64, updatedAt: updated.addingTimeInterval(30))
        XCTAssertTrue(a.hasSameFigures(as: b))
        XCTAssertFalse(a.hasSameFigures(as: WidgetSnapshot(recovery: 73, strain: 7.4, sleepPercent: 91, battery: 64, updatedAt: updated)))
    }
}
