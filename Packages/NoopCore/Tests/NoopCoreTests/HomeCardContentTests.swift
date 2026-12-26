import XCTest
@testable import NoopCore

@MainActor
final class HomeCardContentTests: XCTestCase {
    private struct Source: HomeCardSource {
        var today = "2026-12-26"
        var values: [String: Double] = [:]
        var parts: [String: Double] = [:]

        func cardFigure(_ card: HomeCard, on date: String) -> Double? { values[date] }
        func cardDays(_ card: HomeCard, count: Int, ending date: String) -> [TrendPoint] {
            TrendSeries.points(ending: date, count: count) { values[$0] }
        }
        func cardGoal(_ card: HomeCard, on date: String) -> Double? { nil }
        func cardUsual(_ card: HomeCard, ending date: String) -> ClosedRange<Double>? { 40...60 }
        func cardTarget(_ card: HomeCard, on date: String) -> ClosedRange<Double>? { nil }
        func cardShare(_ card: HomeCard, on date: String) -> Double? { nil }
        func cardMeasuredOn(_ card: HomeCard, on date: String) -> String? { nil }
        func cardParts(_ card: HomeCard, on date: String) -> [HomeCardContent.Part] {
            card == .macros ? [.init(.protein, value: parts[date], goal: 140)] : []
        }
    }

    private let week = [
        "2026-12-20": 10.0, "2026-12-21": 20, "2026-12-22": 30, "2026-12-23": 40,
        "2026-12-24": 50, "2026-12-25": 60, "2026-12-26": 700,
    ]

    func testSmallCarriesThreeDaysAndNoAverage() {
        for card in HomeCard.allCases {
            let content = HomeCardContent(card, .small, "2026-12-26", Source(values: week))
            XCTAssertLessThanOrEqual(content.days.count, 3, card.rawValue)
            XCTAssertNil(content.average, card.rawValue)
            XCTAssertEqual(content.averagedDays, 0)
        }
        XCTAssertEqual(
            HomeCardContent(.hrv, .small, "2026-12-26", Source(values: week)).days.map(\.date),
            ["2026-12-24", "2026-12-25", "2026-12-26"]
        )
    }

    func testLargeAveragesTheSevenDays() {
        let content = HomeCardContent(.hrv, .large, "2026-12-26", Source(values: week))
        XCTAssertEqual(content.days.count, 7)
        XCTAssertEqual(content.figure, 700)
        XCTAssertEqual(content.average, 130)
        XCTAssertEqual(content.averagedDays, 7)
        XCTAssertFalse(content.averageLeavesOutToday)
        XCTAssertEqual(content.usual, 40...60)
    }

    func testTheDayUnderWayStaysOutOfTheAverageOfARunningTotal() {
        let content = HomeCardContent(.steps, .large, "2026-12-26", Source(values: week))
        XCTAssertEqual(content.average, 35)
        XCTAssertEqual(content.averagedDays, 6)
        XCTAssertTrue(content.averageLeavesOutToday)
        // Once the day is over, it counts.
        let later = HomeCardContent(.steps, .large, "2026-12-26", Source(today: "2026-12-27", values: week))
        XCTAssertEqual(later.average, 130)
        XCTAssertFalse(later.averageLeavesOutToday)
    }

    func testMissingDaysStayEmptyAndOneDayMakesNoAverage() {
        let content = HomeCardContent(.hrv, .large, "2026-12-26", Source(values: ["2026-12-23": 50]))
        XCTAssertNil(content.figure)
        XCTAssertEqual(content.days.compactMap(\.value), [50])
        XCTAssertNil(content.average)
        let two = HomeCardContent(.hrv, .large, "2026-12-26", Source(values: ["2026-12-23": 50, "2026-12-25": 70]))
        XCTAssertEqual(two.average, 60)
        XCTAssertEqual(two.averagedDays, 2)
    }

    func testSessionsAddUpTheirDays() {
        let source = Source(values: ["2026-12-22": 90, "2026-12-24": 40, "2026-12-26": 60])
        XCTAssertEqual(HomeCardContent(.sessions, .small, "2026-12-26", source).figure, 100)
        XCTAssertEqual(HomeCardContent(.sessions, .large, "2026-12-26", source).figure, 190)
        XCTAssertNil(HomeCardContent(.sessions, .large, "2026-12-26", source).average)
        XCTAssertNil(HomeCardContent(.sessions, .small, "2026-12-26", Source()).figure)
    }

    func testPartsAreAveragedOnTheSameDays() {
        let source = Source(parts: ["2026-12-24": 100, "2026-12-25": 120, "2026-12-26": 30])
        // The days of the card decide which parts are read: today is left out.
        let large = HomeCardContent(.macros, .large, "2026-12-26", source)
        XCTAssertEqual(large.part(.protein)?.value, 30)
        XCTAssertEqual(large.part(.protein)?.goal, 140)
        XCTAssertEqual(large.part(.protein)?.average, 110)
        XCTAssertNil(HomeCardContent(.macros, .small, "2026-12-26", source).part(.protein)?.average)
    }

    func testItGoesThroughAFile() throws {
        let content = HomeCardContent(.macros, .large, "2026-12-26", Source(values: week, parts: week))
        let data = try JSONEncoder().encode(content)
        XCTAssertEqual(try JSONDecoder().decode(HomeCardContent.self, from: data), content)
    }
}
