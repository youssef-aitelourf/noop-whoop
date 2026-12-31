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
