import NoopCore
import XCTest

final class AverageLineTests: XCTestCase {
    private func points(_ values: [Double?]) -> [TrendPoint] {
        values.enumerated().map { TrendPoint(date: "d\($0.offset)", value: $0.element) }
    }

    func testMonthGetsAnAverageLine() {
        let month = points((0..<30).map { Double($0 % 2 == 0 ? 6 : 8) })
        XCTAssertEqual(PeriodStats.averageLine(month, unfinished: nil), 7)
    }

    func testMissingDaysDoNotCount() {
        XCTAssertEqual(PeriodStats.averageLine(points([7, nil, 8]), unfinished: nil), 7.5)
    }

    func testDayUnderWayIsLeftOut() {
        XCTAssertEqual(PeriodStats.averageLine(points([8, 6, 1]), unfinished: "d2"), 7)
    }

    func testOneMeasuredDayDrawsNoLine() {
        XCTAssertNil(PeriodStats.averageLine(points([nil, 7, nil]), unfinished: nil))
        XCTAssertNil(PeriodStats.averageLine(points([nil, nil]), unfinished: nil))
        XCTAssertNil(PeriodStats.averageLine([], unfinished: nil))
    }
}
