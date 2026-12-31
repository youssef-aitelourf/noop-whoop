import Foundation
import Testing
@testable import NoopCore

@Suite("Nap chips among the moments of the day")
struct NapTimelineTests {
    static let paris = TimeZone(identifier: "Europe/Paris")!

    static func at(_ hour: Int, _ minute: Int = 0) -> Date {
        LocalDay.date("2026-12-29", minutes: hour * 60 + minute, timeZone: paris)!
    }

    @Test("A day key and minutes give that local time")
    func dateFromKey() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Self.paris
        let d = Self.at(17)
        #expect(cal.component(.hour, from: d) == 17)
        #expect(LocalDay.key(for: d, timeZone: Self.paris) == "2026-12-29")
        #expect(LocalDay.date("hier", minutes: 0) == nil)
    }

    @Test("A 14:00 nap goes between the 12:30 and 17:00 fixed-time moments, not after 22:00")
    func napBetweenFixedMoments() {
        let slots = NapTimeline.merge(
            momentTimes: [Self.at(9, 30), Self.at(12, 30), Self.at(17), Self.at(22)],
            napStarts: [Self.at(14)]
        )
        #expect(slots == [.moment(0), .moment(1), .nap(0), .moment(2), .moment(3)])
    }

    @Test("Moments without a time keep their place; naps after the last known time go last")
    func unknownTimesKeepOrder() {
        let slots = NapTimeline.merge(momentTimes: [Self.at(7), nil, Self.at(13)], napStarts: [Self.at(15), Self.at(11)])
        #expect(slots == [.moment(0), .moment(1), .nap(1), .moment(2), .nap(0)])
    }
}
