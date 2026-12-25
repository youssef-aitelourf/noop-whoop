import XCTest
@testable import NoopCore

final class VitalsChartTests: XCTestCase {
    private func entry(_ day: Int, _ kilograms: Double) -> WeightEntry {
        WeightEntry(date: String(format: "2026-12-%02d", day), kilograms: kilograms)
    }

    func testTrendStartsAtTheFirstWeighInAndLagsBehind() {
        let trend = WeightTrend.smoothed([entry(2, 77), entry(1, 75)])
        XCTAssertEqual(trend.map(\.date), ["2026-12-01", "2026-12-02"])
        XCTAssertEqual(trend[0].kilograms, 75)
        XCTAssertEqual(trend[1].kilograms, 75.4, accuracy: 0.0001)
    }

    func testTrendMovesMoreAfterDaysWithoutWeighing() {
        let next = WeightTrend.smoothed([entry(1, 75), entry(2, 77)])[1].kilograms
        let later = WeightTrend.smoothed([entry(1, 75), entry(10, 77)])[1].kilograms
        XCTAssertGreaterThan(later, next)
        XCTAssertLessThan(later, 77)
    }

    func testTrendOfNothingAndOfASteadyWeight() {
        XCTAssertEqual(WeightTrend.smoothed([]), [])
        XCTAssertEqual(WeightTrend.smoothed([entry(1, 70), entry(5, 70)]).map(\.kilograms), [70, 70])
    }

    func testPeriodStatsLeaveMissingDaysOut() {
        let points = [("a", nil), ("b", 40), ("c", nil), ("d", 80)].map { TrendPoint(date: $0.0, value: $0.1) }
        let stats = PeriodStats(points)
        XCTAssertEqual(stats?.count, 2)
        XCTAssertEqual(stats?.missing, 2)
        XCTAssertEqual(stats?.average, 60)
        XCTAssertEqual(stats?.minimum, 40)
        XCTAssertEqual(stats?.maximum, 80)
        XCTAssertEqual(stats?.first, 40)
        XCTAssertEqual(stats?.last, 80)
        XCTAssertNil(PeriodStats([TrendPoint(date: "a", value: nil)]))
    }

    func testAverageLeavesTheUnfinishedDayOut() {
        let points = [("a", 2000), ("b", nil), ("today", 600)].map { TrendPoint(date: $0.0, value: $0.1) }
        let stats = PeriodStats(points, unfinished: "today")
        XCTAssertEqual(stats?.count, 1)
        XCTAssertEqual(stats?.average, 2000)
        XCTAssertEqual(stats?.minimum, 2000)
        XCTAssertEqual(stats?.maximum, 2000)
    }

    func testAverageWithoutAnUnfinishedDayTakesEveryDay() {
        let points = [("a", 40), ("b", 80)].map { TrendPoint(date: $0.0, value: $0.1) }
        XCTAssertEqual(PeriodStats(points, unfinished: nil), PeriodStats(points))
        XCTAssertEqual(PeriodStats(points, unfinished: "later")?.average, 60)
    }

    func testNoAverageWhenOnlyTheUnfinishedDayHasAValue() {
        let points = [("a", nil), ("today", 600)].map { TrendPoint(date: $0.0, value: $0.1) }
        XCTAssertNil(PeriodStats(points, unfinished: "today"))
    }

    func testSelectionFallsBackOnTheLastDayOfAShorterPeriod() {
        let points = ["2026-12-24", "2026-12-25"].map { TrendPoint(date: $0, value: nil) }
        XCTAssertEqual(TrendSeries.selection("2026-12-24", in: points), "2026-12-24")
        XCTAssertEqual(TrendSeries.selection("2026-12-01", in: points), "2026-12-25")
        XCTAssertEqual(TrendSeries.selection("2026-12-01", in: []), "2026-12-01")
    }

    func testFittedScaleKeepsAMargin() {
        let scale = ChartScale.fitted([74, 76])
        XCTAssertLessThan(scale.lowerBound, 74)
        XCTAssertGreaterThan(scale.upperBound, 76)
        let single = ChartScale.fitted([75])
        XCTAssertLessThan(single.lowerBound, 75)
        XCTAssertGreaterThan(single.upperBound, 75)
    }

    func testUsualPosition() {
        XCTAssertEqual(UsualPosition(9, in: 10...20), .below)
        XCTAssertEqual(UsualPosition(10, in: 10...20), .within)
        XCTAssertEqual(UsualPosition(21, in: 10...20), .above)
        let bar = UsualPosition.barPositions(85, usual: 60...70)
        XCTAssertGreaterThan(bar.value, bar.usual.upperBound)
        XCTAssertLessThan(bar.value, 1)
        XCTAssertGreaterThan(bar.usual.lowerBound, 0)
        let flat = UsualPosition.barPositions(50, usual: 50...50)
        XCTAssertEqual(flat.value, 0.5, accuracy: 0.0001)
        let narrow = UsualPosition.barPositions(33.4, usual: 33.4...33.6)
        XCTAssertGreaterThan(narrow.usual.upperBound - narrow.usual.lowerBound, 0.4)
    }

    func testTileRows() {
        XCTAssertEqual(
            VitalsTile.rows([.hrv, .steps, .rhr, .weight, .spo2, .calories]),
            [[.hrv, .steps], [.rhr], [.weight], [.spo2, .calories]]
        )
        XCTAssertEqual(VitalsTile.rows([.hrv, .steps], oneColumn: true), [[.hrv], [.steps]])
        XCTAssertEqual(VitalsTile.rows([]), [])
    }
}
