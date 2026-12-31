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

    public func isStale(now: Date) -> Bool {
        now.timeIntervalSince(updatedAt) > Self.staleAfter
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
