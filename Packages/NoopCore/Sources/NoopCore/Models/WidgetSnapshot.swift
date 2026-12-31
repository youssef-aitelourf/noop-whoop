import Foundation

/// The figures the widgets show, written by the app into the shared App Group. Missing stays missing.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public var recovery: Int?
    public var strain: Double?
    public var sleepPercent: Int?
    public var battery: Int?
    public var updatedAt: Date

    public static let appGroup = "group.com.youssefaitelourf.noop"
    static let key = "widget_snapshot_v1"
    /// Past this, the widget shows its time in orange.
    public static let staleAfter: TimeInterval = 12 * 3_600

    public init(recovery: Int?, strain: Double?, sleepPercent: Int?, battery: Int?, updatedAt: Date) {
        self.recovery = recovery
        self.strain = strain
        self.sleepPercent = sleepPercent
        self.battery = battery
        self.updatedAt = updatedAt
    }

    /// Past 12 h, or on another day than the one it was written: its time turns orange.
    public func isStale(now: Date, calendar: Calendar = .current) -> Bool {
        now.timeIntervalSince(updatedAt) > Self.staleAfter || !calendar.isDate(updatedAt, inSameDayAs: now)
    }

    /// What can be shown at `now`: the figures of the day stay on their day, the battery keeps its last level.
    public func shown(at now: Date, calendar: Calendar = .current) -> WidgetSnapshot {
        guard !calendar.isDate(updatedAt, inSameDayAs: now) else { return self }
        return WidgetSnapshot(recovery: nil, strain: nil, sleepPercent: nil, battery: battery, updatedAt: updatedAt)
    }

    /// When the widget must be drawn again on its own: now, when the time turns orange, and at midnight.
    /// The app reloads it when its figures change.
    public static func entryDates(for snapshot: WidgetSnapshot?, now: Date, calendar: Calendar = .current) -> [Date] {
        guard let snapshot else { return [now] }
        let stale = snapshot.updatedAt.addingTimeInterval(staleAfter + 1)
        guard let midnight = calendar.dateInterval(of: .day, for: snapshot.updatedAt)?.end else { return [now] }
        // Orange from midnight anyway.
        return [now] + [stale, midnight].filter { $0 > now && $0 <= midnight }.sorted()
    }

    /// Same figures, whenever written: the widgets need not be reloaded.
    public func hasSameFigures(as other: WidgetSnapshot) -> Bool {
        recovery == other.recovery && strain == other.strain && sleepPercent == other.sleepPercent && battery == other.battery
    }

    public func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }

    public static func load(from defaults: UserDefaults) -> WidgetSnapshot? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
}
