import XCTest
@testable import NoopCore

final class BatteryLevelTests: XCTestCase {
    func testUnknownReadingHidesButton() {
        XCTAssertNil(BatteryLevel(nil))
        XCTAssertNil(BatteryLevel(.nan))
        XCTAssertNil(BatteryLevel(.infinity))
    }

    func testPercentIsRoundedAndClamped() {
        XCTAssertEqual(BatteryLevel(63.6)?.percent, 64)
        XCTAssertEqual(BatteryLevel(104)?.percent, 100)
        XCTAssertEqual(BatteryLevel(-3)?.percent, 0)
        XCTAssertEqual(BatteryLevel(0)?.percent, 0)
        XCTAssertEqual(BatteryLevel(100)?.percent, 100)
    }

    func testAlertThresholds() {
        XCTAssertEqual(BatteryLevel(0)?.alert, .low)
        XCTAssertEqual(BatteryLevel(15)?.alert, .low)
        XCTAssertEqual(BatteryLevel(15.4)?.alert, .low)
        XCTAssertEqual(BatteryLevel(16)?.alert, .medium)
        XCTAssertEqual(BatteryLevel(30)?.alert, .medium)
        XCTAssertEqual(BatteryLevel(31)?.alert, .normal)
        XCTAssertEqual(BatteryLevel(100)?.alert, .normal)
    }

    func testFillFractionFollowsPercent() {
        XCTAssertEqual(BatteryLevel(64)?.fill, 0.64)
        XCTAssertEqual(BatteryLevel(0)?.fill, 0)
        XCTAssertEqual(BatteryLevel(120)?.fill, 1)
    }
}
