import Foundation

/// What the screens show of a nap: when it happened and the time asleep. Naps are not staged.
public struct NapSummary: Sendable, Equatable, Identifiable {
    public let id: String
    public let start: Date
    public let end: Date
    public let asleepMilli: Int

    /// Nil for a main night, a nap without score, or unreadable dates.
    public init?(_ sleep: WhoopSleep) {
        guard sleep.nap, let score = sleep.score,
              let start = Self.date(sleep.start), let end = Self.date(sleep.end), end > start
        else { return nil }
        id = sleep.id
        self.start = start
        self.end = end
        asleepMilli = score.stageSummary.totalAsleepMilli
    }

    /// The naps of a list, in the order they happened.
    public static func list(_ sleeps: [WhoopSleep]) -> [NapSummary] {
        sleeps.compactMap(NapSummary.init).sorted { $0.start < $1.start }
    }

    private static func date(_ iso: String) -> Date? {
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let d = plain.date(from: iso) { return d }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: iso)
    }
}
