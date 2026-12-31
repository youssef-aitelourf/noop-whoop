import NoopCore
import XCTest

final class SleepDebtAlertTests: XCTestCase {
    func testOneHourIsNotYetHigh() {
        XCTAssertFalse(SleepDebtAlert.isHigh(debtMilli: 3_600_000))
    }

    func testMoreThanOneHourIsHigh() {
        XCTAssertTrue(SleepDebtAlert.isHigh(debtMilli: 3_600_001))
    }

    func testNoDebtOrNapSurplusIsNotHigh() {
        XCTAssertFalse(SleepDebtAlert.isHigh(debtMilli: 0))
        XCTAssertFalse(SleepDebtAlert.isHigh(debtMilli: -1_200_000))
    }
}
