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

    private func feed(
        _ messages: [CoachMessage], history: [CoachMessage] = [], now: String = "2026-12-25T12:00:00Z"
    ) -> CoachFeed {
        CoachFeed(messages, history: history, now: instant(now), timeZone: paris)
    }

    func testOnlyTodayShows() {
        // Midnight in Paris is 23:00 UTC in December.
        let split = feed([
            message("q1", .user, "2026-12-24T12:00:00Z"),
            message("a1", .assistant, "2026-12-24T12:00:10Z"),
            message("q2", .user, "2026-12-24T23:00:00Z"),
            message("a2", .assistant, "2026-12-24T23:00:10Z"),
        ])
        XCTAssertEqual(split.recent.map(\.id), ["q2", "a2"])
        XCTAssertEqual(split.olderDays.map(\.date), ["2026-12-24"])
        XCTAssertEqual(split.olderDays.first?.messages.map(\.id), ["q1", "a1"])
    }

    func testAnAnswerAfterMidnightKeepsItsQuestion() {
        let split = feed([
            message("a0", .assistant, "2026-12-24T22:00:00Z"),
            message("q", .user, "2026-12-24T22:59:00Z"),
            message("a", .assistant, "2026-12-24T23:00:00Z"),
        ])
        XCTAssertEqual(split.recent.map(\.id), ["q", "a"])
        XCTAssertEqual(split.olderDays.flatMap(\.messages).map(\.id), ["a0"])
    }

    func testAnOldAnswerIsHiddenWithItsQuestion() {
        let split = feed([
            message("q", .user, "2026-12-24T22:58:00Z"),
            message("a", .assistant, "2026-12-24T22:59:00Z"),
        ])
        XCTAssertEqual(split.recent, [])
        XCTAssertEqual(split.olderDays.flatMap(\.messages).map(\.id), ["q", "a"])
    }

    func testTodayDependsOnTheTimeZone() {
        let messages = [message("q", .user, "2026-12-24T23:30:00Z")]
        XCTAssertEqual(feed(messages).recent.map(\.id), ["q"])
        let utc = CoachFeed(messages, now: instant("2026-12-25T12:00:00Z"), timeZone: TimeZone(identifier: "UTC")!)
        XCTAssertEqual(utc.recent, [])
    }

    func testTodayStartsAtMidnightOnADaylightSavingDay() {
        // The clocks of Paris go forward on 29 March 2026: that day starts at UTC+1 and ends at UTC+2.
        let split = feed([
            message("yesterday", .user, "2026-03-28T22:59:00Z"),
            message("night", .user, "2026-03-28T23:00:00Z"),
        ], now: "2026-03-29T12:00:00Z")
        XCTAssertEqual(split.recent.map(\.id), ["night"])
        XCTAssertEqual(split.olderDays.map(\.date), ["2026-03-28"])
    }

    func testTheHistoryCompletesTheOlderDays() {
        let split = feed(
            [message("kept", .user, "2026-12-23T10:00:00Z"), message("today", .user, "2026-12-25T08:00:00Z")],
            history: [
                message("cleared", .user, "2026-12-20T10:00:00Z"),
                message("earlier", .user, "2026-12-23T09:00:00Z"),
                CoachMessage(id: "kept", role: .user, content: "stale", timestamp: instant("2026-12-23T10:00:00Z")),
                message("clearedToday", .user, "2026-12-25T07:00:00Z"),
                message("today", .user, "2026-12-25T08:00:00Z"),
            ]
        )
        XCTAssertEqual(split.recent.map(\.id), ["today"])
        XCTAssertEqual(split.olderDays.map(\.date), ["2026-12-20", "2026-12-23"])
        XCTAssertEqual(split.olderDays.last?.messages.map(\.content), ["earlier", "kept"])
    }

    func testAQuestionShownWithItsAnswerIsNotAlsoOlder() {
        let question = message("q", .user, "2026-12-24T22:59:00Z")
        let split = feed([question, message("a", .assistant, "2026-12-24T23:00:00Z")], history: [question])
        XCTAssertEqual(split.olderDays, [])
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
