import Foundation
import XCTest
@testable import NoopCore

final class TrendPeriodTests: XCTestCase {
    private let today = "2026-12-25"

    private func spans(_ period: TrendPeriod, ending: String) -> [String] {
        period.spans(ending: ending).map { "\($0.start) \($0.end)" }
    }

    // MARK: Grouping

    func testBarsOfEachPeriod() {
        XCTAssertEqual(TrendPeriod.allCases.map { $0.spans(ending: today).count }, [7, 14, 30, 13, 26, 12])
        XCTAssertEqual(TrendPeriod.quarter.start(ending: today), "2026-09-26")
        XCTAssertEqual(TrendPeriod.halfYear.start(ending: today), "2026-06-27")
        XCTAssertEqual(spans(.quarter, ending: today).last, "2026-12-19 2026-12-25")
        XCTAssertEqual(TrendPeriod.week.start(ending: "2026-03-03"), "2026-02-25")
    }

    func testAYearIsTwelveCalendarMonthsTheLastOneUnfinished() {
        let months = spans(.year, ending: today)
        XCTAssertEqual(months.first, "2026-01-01 2026-01-31")
        XCTAssertEqual(months.last, "2026-12-01 2026-12-25")
        XCTAssertEqual(spans(.year, ending: "2027-01-02").first, "2026-02-01 2026-02-28")
    }

    func testLeapDay() {
        XCTAssertEqual(spans(.year, ending: "2028-02-29").last, "2028-02-01 2028-02-29")
        XCTAssertEqual(spans(.year, ending: "2028-02-29").first, "2027-03-01 2027-03-31")
        XCTAssertEqual(TrendPeriod.week.spans(ending: "2028-03-02").map(\.start)[3], "2028-02-28")
        XCTAssertEqual(TrendPeriod.week.spans(ending: "2028-03-02").map(\.start)[4], "2028-02-29")
    }

    func testBarAveragesTheDaysWithAValueOnly() {
        let values = ["2026-12-19": 2000.0, "2026-12-21": 3000, "2026-12-25": 500]
        let bar = TrendBar.bars(.quarter, ending: today, leavingOut: today) { values[$0] }.last
        XCTAssertEqual(bar?.value, 2500, "Neither the missing days nor the unfinished one")
        XCTAssertEqual(bar?.measuredDays, 2)
        XCTAssertEqual(bar?.total, 5000)
    }

    func testSessionsAddUpAndAnEmptyBarStaysWithoutValue() {
        let values = ["2026-12-19": 30.0, "2026-12-21": 45]
        let bars = TrendBar.bars(.quarter, ending: today, summed: true) { values[$0] }
        XCTAssertEqual(bars.last?.value, 75)
        XCTAssertNil(bars.first?.value)
        XCTAssertEqual(bars.first?.measuredDays, 0)
    }

    func testTheUnfinishedDayKeepsItsBarAmongDays() {
        let bars = TrendBar.bars(.week, ending: today, leavingOut: today) { $0 == self.today ? 800 : nil }
        XCTAssertEqual(bars.last?.value, 800)
    }

    private func browse(_ period: TrendPeriod, opening: String? = nil) -> TrendBrowse {
        TrendBrowse(period: period, opening: opening ?? today, today: today)
    }

    // MARK: Changing the length

    func testChangingTheLengthKeepsTheSelectedDay() {
        var browse = browse(.month)
        browse.selected = "2026-12-22"
        browse.change(to: .week, today: today)
        XCTAssertEqual(browse.end, today, "Still in the current period")

        browse = self.browse(.month)
        browse.selected = "2026-12-01"
        browse.change(to: .week, today: today)
        XCTAssertEqual(browse.end, "2026-12-01", "Out of the current week: it ends on the day")
        XCTAssertEqual(browse.selected, "2026-12-01")
    }

    func testAPastPeriodEndsOnTheSelectedBarWhenTheLengthChanges() {
        var browse = browse(.week, opening: "2026-12-10")
        browse.change(to: .quarter, today: today)
        XCTAssertEqual(browse.end, "2026-12-10")
        browse.change(to: .year, today: today)
        XCTAssertEqual(browse.end, "2026-12-25", "The month of the day, not beyond today")

        browse = self.browse(.week, opening: "2026-09-10")
        browse.change(to: .year, today: today)
        XCTAssertEqual(browse.end, "2026-09-30")
        XCTAssertEqual(browse.barKey, "2026-09-30")
    }

    func testTheSelectedBarHoldsTheSelectedDay() {
        var browse = browse(.quarter)
        browse.selected = "2026-12-13"
        XCTAssertEqual(browse.barKey, "2026-12-18")
    }

    func testDayByDayOpensTheDaysOfTheBar() {
        var browse = browse(.quarter)
        browse.selected = "2026-12-13"
        browse.showDays { $0 == "2026-12-14" ? 1 : nil }
        XCTAssertEqual(browse.period, .week)
        XCTAssertEqual(browse.span, DaySpan(start: "2026-12-12", end: "2026-12-18"))
        XCTAssertEqual(browse.selected, "2026-12-14")

        browse = self.browse(.year)
        browse.selected = "2026-02-03"
        browse.showDays { _ in nil }
        XCTAssertEqual(browse.period, .month)
        XCTAssertEqual(browse.span, DaySpan(start: "2026-01-30", end: "2026-02-28"))
        XCTAssertEqual(browse.selected, "2026-02-28")
    }

    func testDaysStayWholeThroughDaylightSaving() {
        // Keys are calendar dates: the change of hour of March and October adds or removes none.
        XCTAssertEqual(TrendPeriod.week.spans(ending: "2026-04-01").map(\.start).first, "2026-03-26")
        XCTAssertEqual(TrendPeriod.month.spans(ending: "2026-11-15").count, 30)
        XCTAssertEqual(Set(TrendPeriod.month.spans(ending: "2026-11-15").map(\.start)).count, 30)
    }
}
