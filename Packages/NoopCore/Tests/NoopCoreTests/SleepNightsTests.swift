import Foundation
import XCTest
@testable import NoopCore

final class SleepNightsTests: XCTestCase {
    func testAMissingNightHasNoValueRatherThanZero() {
        let phone = [
            "2026-12-24": PhoneHealthDay(date: "2026-12-24", asleepMinutes: 420),
            "2026-12-25": PhoneHealthDay(date: "2026-12-25", restingHeartRate: 55),
        ]
        let nights = PhoneSleep.minutes(whoop: [NoopAnalyticsEngine.emptyDay(date: "2026-12-23", journal: [:])], phone: phone)
        XCTAssertEqual(nights, ["2026-12-24": 420])
    }

    func testTheStrapWinsOverAppleHealth() throws {
        let dataset = SyntheticWhoopGenerator.generate(scenario: .balanced, seed: 1).dataset
        let day = NoopAnalyticsEngine.buildSnapshot(dataset: dataset, journal: [:], scenario: .balanced).latestDay
        XCTAssertGreaterThan(day.sleepDurationMilli, 0)
        let phone = [day.date: PhoneHealthDay(date: day.date, asleepMinutes: 1)]
        let nights = PhoneSleep.minutes(whoop: [day], phone: phone)
        XCTAssertEqual(nights[day.date], Double(day.sleepDurationMilli) / 60_000)
    }
}
