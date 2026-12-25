import XCTest
@testable import NoopCore

/// Made-up weigh-ins.
final class WeightAccountTests: XCTestCase {
    private func entry(_ date: String, _ kilograms: Double) -> WeightEntry {
        WeightEntry(date: date, kilograms: kilograms)
    }

    func testOnlyDaysTheIPhoneLacksComeFromTheAccount() {
        let phone = [entry("2025-02-04", 80)]
        let account = [entry("2025-02-05", 72), entry("2025-02-03", 70), entry("2025-02-04", 71)]
        XCTAssertEqual(
            WeightLog.accountAdditions(account, to: phone, removed: []),
            [entry("2025-02-03", 70), entry("2025-02-05", 72)]
        )
        XCTAssertEqual(WeightLog.accountAdditions(phone, to: phone, removed: []), [])
    }

    func testADayDeletedOnTheIPhoneDoesNotComeBack() {
        let account = [entry("2025-02-03", 70), entry("2025-02-04", 71)]
        XCTAssertEqual(
            WeightLog.accountAdditions(account, to: [], removed: ["2025-02-03"]),
            [entry("2025-02-04", 71)]
        )
    }

    func testWhatTheAccountSendsIsChecked() {
        let account = [
            entry("2025-02-31", 70), entry("03/02/2025", 70), entry("2025-2-003", 70),
            entry("2025-02-03", 12), entry("2025-02-04", 301),
            entry("2025-02-05", 70), entry("2025-02-05", 71),
        ]
        XCTAssertEqual(WeightLog.accountAdditions(account, to: [], removed: []), [entry("2025-02-05", 71)])
    }

    func testTheAccountIsReadWhenNewerThanWhatWasSentOrWhenUnknown() {
        let sent = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(WeightLog.mustReadAccount(updatedAt: sent, lastSent: nil))
        XCTAssertTrue(WeightLog.mustReadAccount(updatedAt: sent + 1, lastSent: sent))
        XCTAssertFalse(WeightLog.mustReadAccount(updatedAt: sent, lastSent: sent))
        XCTAssertFalse(WeightLog.mustReadAccount(updatedAt: sent - 1, lastSent: sent))
        // The server holds whole seconds: our own copy never looks newer.
        XCTAssertFalse(WeightLog.mustReadAccount(updatedAt: sent, lastSent: sent + 0.7))
        XCTAssertFalse(WeightLog.mustReadAccount(updatedAt: sent + 0.7, lastSent: sent))
    }
}
