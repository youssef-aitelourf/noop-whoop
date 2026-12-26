import Foundation

/// What the coach panel shows of the conversation: today's messages, and the days before, kept aside.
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

    /// `history` completes the older days with what was cleared from the conversation. A message in both
    /// is taken from `messages`. Today's history is left out: what was cleared today stays cleared.
    public init(_ messages: [CoachMessage], history: [CoachMessage] = [], now: Date, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let midnight = calendar.startOfDay(for: now)
        var start = messages.firstIndex { $0.timestamp >= midnight } ?? messages.endIndex
        // An answer still shown keeps its question, midnight would otherwise part them.
        if start > 0, start < messages.endIndex, messages[start].role == .assistant, messages[start - 1].role == .user {
            start -= 1
        }
        recent = Array(messages[start...])
        var seen = Set(messages.map(\.id))
        let archived = history.filter { $0.timestamp < midnight && seen.insert($0.id).inserted }
        let older = (messages[..<start] + archived).sorted { $0.timestamp < $1.timestamp }
        olderDays = Dictionary(grouping: older) { LocalDay.key(for: $0.timestamp, timeZone: timeZone) }
            .sorted { $0.key < $1.key }
            .map { Day(date: $0.key, messages: $0.value) }
    }
}
