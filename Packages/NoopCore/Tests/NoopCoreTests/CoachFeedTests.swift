import Foundation
import XCTest
@testable import NoopCore

final class CoachFeedTests: XCTestCase {
    private let paris = TimeZone(identifier: "Europe/Paris")!

    private func instant(_ text: String) -> Date {
        try! Date(text, strategy: .iso8601)
    }

    private func message(_ id: String, _ role: CoachRole, _ time: String) -> CoachMessage {
        CoachMessage(id: id, role: role, content: id, timestamp: instant(time))
    }

    private func feed(_ messages: [CoachMessage], now: String = "2026-12-25T12:00:00Z") -> CoachFeed {
        CoachFeed(messages, now: instant(now), timeZone: paris)
    }

    func testOnlyTheLast24HoursShow() {
        let split = feed([
            message("q1", .user, "2026-12-23T09:00:00Z"),
            message("a1", .assistant, "2026-12-23T09:00:10Z"),
            message("q2", .user, "2026-12-24T12:00:00Z"),
            message("a2", .assistant, "2026-12-24T12:00:10Z"),
        ])
        XCTAssertEqual(split.recent.map(\.id), ["q2", "a2"])
        XCTAssertEqual(split.olderDays.map(\.date), ["2026-12-23"])
        XCTAssertEqual(split.olderDays.first?.messages.map(\.id), ["q1", "a1"])
    }

    func testARecentAnswerKeepsItsQuestion() {
        let split = feed([
            message("a0", .assistant, "2026-12-24T11:00:00Z"),
            message("q", .user, "2026-12-24T11:59:00Z"),
            message("a", .assistant, "2026-12-24T12:01:00Z"),
        ])
        XCTAssertEqual(split.recent.map(\.id), ["q", "a"])
        XCTAssertEqual(split.olderDays.flatMap(\.messages).map(\.id), ["a0"])
    }

    func testAnOldAnswerIsHiddenWithItsQuestion() {
        let split = feed([
            message("q", .user, "2026-12-24T11:00:00Z"),
            message("a", .assistant, "2026-12-24T11:01:00Z"),
        ])
        XCTAssertEqual(split.recent, [])
        XCTAssertEqual(split.olderDays.flatMap(\.messages).map(\.id), ["q", "a"])
    }

    func testOlderDaysFollowTheTimeZoneOldestFirst() {
        let split = feed([
            message("monday", .user, "2026-12-21T10:00:00Z"),
            // Already the 23rd in Paris.
            message("night", .user, "2026-12-22T23:30:00Z"),
            message("noon", .user, "2026-12-23T12:00:00Z"),
        ])
        XCTAssertEqual(split.olderDays.map(\.date), ["2026-12-21", "2026-12-23"])
        XCTAssertEqual(split.olderDays.last?.messages.map(\.id), ["night", "noon"])
    }

    func testNothingSaidGivesNothing() {
        XCTAssertEqual(feed([]).recent, [])
        XCTAssertEqual(feed([]).olderDays, [])
    }
}
