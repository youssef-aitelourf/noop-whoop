import Foundation

/// What the coach panel shows of the conversation: the last 24 hours, and the days before, kept aside.
public struct CoachFeed: Equatable, Sendable {
    public struct Day: Equatable, Sendable, Identifiable {
        /// Local day, `yyyy-MM-dd`.
        public let date: String
        public let messages: [CoachMessage]

        public var id: String { date }
    }

    public let recent: [CoachMessage]
    /// The days with hidden messages, oldest first.
    public let olderDays: [Day]

    public init(_ messages: [CoachMessage], now: Date, timeZone: TimeZone) {
        let limit = now.addingTimeInterval(-24 * 3600)
        var start = messages.firstIndex { $0.timestamp >= limit } ?? messages.endIndex
        // An answer still shown keeps its question, a sliding limit would otherwise part them.
        if start > 0, start < messages.endIndex, messages[start].role == .assistant, messages[start - 1].role == .user {
            start -= 1
        }
        recent = Array(messages[start...])
        olderDays = Dictionary(grouping: messages[..<start]) { LocalDay.key(for: $0.timestamp, timeZone: timeZone) }
            .sorted { $0.key < $1.key }
            .map { Day(date: $0.key, messages: $0.value) }
    }
}
