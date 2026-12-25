import NoopCore
import SwiftUI

extension AppState {
    /// Typed and Apple Health sessions, with the workouts of the strap or the account.
    /// Example workouts only show with the examples, until the user has a session of their own:
    /// totals never add up real and invented figures.
    var sessionEntries: [SessionEntry] {
        let days = hasWhoopData || (showsExamples && sessions.isEmpty) ? snapshot.days : []
        return SessionHistory.entries(
            sessions: sessions,
            workouts: days.flatMap { day in day.workouts.map { (date: day.date, workout: $0) } },
            merges: hasWhoopData
        ) { date in
            // Sorted by date: the latest weigh-ins are found first.
            (weights.last { $0.date <= date } ?? weights.first)?.kilograms
        }
    }
}

extension SessionEntry {
    var sport: SportMeta { WhoopSports.meta(for: sportId, fallbackName: sportName) }

    /// Nothing for a typed session.
    func source(isExample: Bool) -> String? {
        if workout != nil { return isExample ? String(localized: "Exemple") : "WHOOP" }
        return sessions.contains { $0.fromAppleHealth == true } ? String(localized: "Apple Santé") : nil
    }
}

extension [SessionEntry] {
    /// "3 séances · 2h 10min · 840 kcal".
    var totals: String {
        var parts = [String(localized: "\(count) séances"), SessionTime.duration(minutes)]
        if let kilocalories { parts.append(kilocalories.wholeKcalText) }
        return parts.joined(separator: " · ")
    }
}

extension SessionWeek {
    var totals: String { entries.totals }

    var title: String {
        switch relation {
        case .current: String(localized: "Cette semaine")
        case .previous: String(localized: "Semaine dernière")
        case .other: "\(shortDate(monday)) – \(shortDate(sunday))"
        }
    }

    /// With the year when it is not the current one.
    private func shortDate(_ key: String) -> String {
        key.prefix(4) == LocalDay.today.prefix(4)
            ? NoopTheme.formatShortDate(key)
            : DayKey.format(key, .dateTime.day().month(.abbreviated).year())
    }
}
