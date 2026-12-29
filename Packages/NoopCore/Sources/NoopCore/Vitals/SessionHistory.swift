import Foundation

/// One effort, however many sources recorded it.
public struct SessionEntry: Identifiable, Equatable, Sendable {
    public let id: String
    /// Local day, `yyyy-MM-dd`.
    public let date: String
    public let start: Date
    public let minutes: Int
    public let sportId: Int
    public let sportName: String?
    /// The strap or account record, when there is one.
    public let workout: WhoopWorkout?
    /// Typed or Apple Health sessions: the entry itself, or those of the same effort as `workout`.
    public let sessions: [ManualSession]
    /// Nil when unknown: no weight, or a WHOOP score still pending.
    public let kilocalories: Double?

    public var isScorePending: Bool { workout != nil && workout?.score == nil }
}

public struct SessionWeek: Identifiable, Equatable, Sendable {
    public enum Relation: Equatable, Sendable { case current, previous, other }

    /// Day keys of the first and last day.
    public let monday: String
    public let sunday: String
    public let relation: Relation
    /// Newest first.
    public let entries: [SessionEntry]

    public var id: String { monday }
    public var minutes: Int { entries.minutes }
    public var kilocalories: Double? { entries.kilocalories }

    /// Monday to Sunday.
    public var days: [(date: String, minutes: Int)] {
        (0..<7).map { offset in
            let date = SessionHistory.day(monday, adding: offset)
            return (date, entries.filter { $0.date == date }.reduce(0) { $0 + $1.minutes })
        }
    }
}

extension Array where Element == SessionEntry {
    public var minutes: Int { reduce(0) { $0 + $1.minutes } }

    /// The known calories; nil when none is known.
    public var kilocalories: Double? {
        let known = compactMap(\.kilocalories)
        return known.isEmpty ? nil : known.reduce(0, +)
    }

    /// Those of the days of a chart.
    public func within(_ span: DaySpan) -> [SessionEntry] {
        filter { span.contains($0.date) }
    }
}

public enum SessionHistory {
    /// Active minutes of the `count` days ending at `ending`. Nil on a day without a session.
    public static func points(_ entries: [SessionEntry], ending: String, count: Int) -> [TrendPoint] {
        let days = minutes(entries)
        return TrendSeries.points(ending: ending, count: count) { days[$0] }
    }

    /// Active minutes of each day that has a session.
    public static func minutes(_ entries: [SessionEntry]) -> [String: Double] {
        Dictionary(grouping: entries, by: \.date).mapValues { Double($0.minutes) }
    }

    /// The latest of the last 7 days with a session, else today.
    public static func openingDay(_ entries: [SessionEntry], today: String) -> String {
        points(entries, ending: today, count: 7).last { $0.value != nil }?.date ?? today
    }

    /// Newest first. `workouts` carry the day the app files them under.
    /// Without `merges`, as with example workouts, a typed session is never attached to one.
    public static func entries(
        sessions: [ManualSession],
        workouts: [(date: String, workout: WhoopWorkout)],
        merges: Bool,
        kilograms: (String) -> Double?
    ) -> [SessionEntry] {
        var seen = Set<String>()
        // The WHOOP record as a session, to compare efforts.
        let recorded: [(date: String, workout: WhoopWorkout, effort: ManualSession)] = workouts.compactMap { item in
            guard seen.insert(item.workout.id).inserted,
                  let start = date(fromISO: item.workout.start), let end = date(fromISO: item.workout.end)
            else { return nil }
            let minutes = max(0, Int((end.timeIntervalSince(start) / 60).rounded()))
            let effort = ManualSession(date: item.date, sportId: item.workout.sportId, start: start, minutes: minutes)
            return (item.date, item.workout, effort)
        }

        var attached: [String: [ManualSession]] = [:]
        var alone: [ManualSession] = []
        for session in sessions {
            // One session goes to one workout only: the one it shares the most time with.
            let match = merges
                ? recorded
                    .filter { HealthKitSyncLogic.isSameEffort($0.effort, session) }
                    .max { overlap($0.effort, session) < overlap($1.effort, session) }
                : nil
            if let match {
                attached[match.workout.id, default: []].append(session)
            } else {
                alone.append(session)
            }
        }

        let fromWorkouts = recorded.map { item in
            let typed = (attached[item.workout.id] ?? []).sorted { $0.start < $1.start }
            let isGenericActivity = item.workout.sportId == -1
                && (item.workout.sportName == nil || item.workout.sportName == "Activity")
            let resolvedSportId = isGenericActivity ? (typed.first?.sportId ?? item.workout.sportId) : item.workout.sportId
            let resolvedSportName = (isGenericActivity && typed.first != nil) ? nil : item.workout.sportName
            // When the user explicitly logged or tracked a session (e.g. strength training with rest dips),
            // never truncate its duration or start time to a shorter auto-detected BLE bout.
            let isAutoBle = item.workout.id.hasPrefix("ble-workout-")
            let resolvedStart: Date
            let resolvedMinutes: Int
            if isAutoBle, let primary = typed.first {
                let earliestStart = min(item.effort.start, primary.start)
                let latestEnd = max(
                    item.effort.start.addingTimeInterval(Double(item.effort.minutes) * 60),
                    typed.map { $0.start.addingTimeInterval(Double($0.minutes) * 60) }.max() ?? primary.start
                )
                resolvedStart = earliestStart
                resolvedMinutes = max(primary.minutes, Int((latestEnd.timeIntervalSince(earliestStart) / 60).rounded()))
            } else {
                resolvedStart = item.effort.start
                resolvedMinutes = item.effort.minutes
            }
            return SessionEntry(
                id: item.workout.id, date: item.date, start: resolvedStart, minutes: resolvedMinutes,
                sportId: resolvedSportId,
                sportName: resolvedSportName, workout: item.workout, sessions: typed,
                kilocalories: item.workout.score.map { $0.kilojoules / EnergyExpenditure.kilojoulesPerKilocalorie }
            )
        }
        let typedOnly = alone.map { session in
            SessionEntry(
                id: session.id.uuidString, date: session.date, start: session.start, minutes: session.minutes,
                sportId: session.sportId, sportName: nil, workout: nil, sessions: [session],
                kilocalories: kilograms(session.date).map {
                    EnergyExpenditure.kilocalories(of: session, kilograms: $0)
                }
            )
        }
        return (fromWorkouts + typedOnly).sorted { ($0.date, $0.start) > ($1.date, $1.start) }
    }

    /// The weeks that have sessions, newest first.
    public static func weeks(_ entries: [SessionEntry], today: String) -> [SessionWeek] {
        Dictionary(grouping: entries) { monday(of: $0.date) }
            .sorted { $0.key > $1.key }
            .map { week(monday: $0.key, entries: $0.value, today: today) }
    }

    /// The week containing `date`, even without any session.
    public static func week(containing date: String, in entries: [SessionEntry], today: String) -> SessionWeek {
        let first = monday(of: date)
        return week(monday: first, entries: entries.filter { monday(of: $0.date) == first }, today: today)
    }

    public static func monday(of key: String) -> String {
        guard let date = noon(key) else { return key }
        // Sunday is 1 in the Gregorian calendar.
        return day(key, adding: -((calendar.component(.weekday, from: date) + 5) % 7))
    }

    static func day(_ key: String, adding days: Int) -> String {
        guard let date = noon(key), let moved = calendar.date(byAdding: .day, value: days, to: date) else { return key }
        return LocalDay.key(for: moved, timeZone: .gmt)
    }

    private static func week(monday: String, entries: [SessionEntry], today: String) -> SessionWeek {
        let current = self.monday(of: today)
        let relation: SessionWeek.Relation = monday == current
            ? .current
            : monday == day(current, adding: -7) ? .previous : .other
        return SessionWeek(
            monday: monday, sunday: day(monday, adding: 6), relation: relation,
            entries: entries.sorted { ($0.date, $0.start) > ($1.date, $1.start) }
        )
    }

    /// Day keys have no time zone: counted in GMT, where no day is shorter or longer.
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private static func noon(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    private static func overlap(_ a: ManualSession, _ b: ManualSession) -> TimeInterval {
        min(a.start.addingTimeInterval(Double(a.minutes) * 60), b.start.addingTimeInterval(Double(b.minutes) * 60))
            .timeIntervalSince(max(a.start, b.start))
    }

    private static func date(fromISO text: String) -> Date? {
        (try? Date(text, strategy: .iso8601))
            ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }
}
