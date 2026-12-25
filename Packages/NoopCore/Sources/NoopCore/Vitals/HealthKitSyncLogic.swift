import Foundation

/// User preferences for Apple Health (HealthKit) synchronization.
/// Stored as an optional field in `PersistedNoopState` so older state files decode cleanly.
public struct HealthKitSyncPreferences: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var syncWeight: Bool
    public var syncSteps: Bool
    public var syncNutrition: Bool
    public var syncWorkouts: Bool
    public var lastSyncedAt: Date?
    /// The kinds of which two years were read. Optional: older state files do not have it.
    public private(set) var longReadKinds: [String]?
    /// Sleep, heart and breathing. Added later: nil means yes.
    public var syncVitals: Bool?
    public var readsVitals: Bool { syncVitals ?? true }
    /// Deleted in Noop but maybe still in Apple Health: they must not come back at the next sync.
    public private(set) var removedWeightDays: [String]?
    public private(set) var removedWorkouts: [UUID]?

    public init(
        isEnabled: Bool = false,
        syncWeight: Bool = true,
        syncSteps: Bool = true,
        syncNutrition: Bool = true,
        syncWorkouts: Bool = true,
        lastSyncedAt: Date? = nil
    ) {
        self.isEnabled = isEnabled
        self.syncWeight = syncWeight
        self.syncSteps = syncSteps
        self.syncNutrition = syncNutrition
        self.syncWorkouts = syncWorkouts
        self.lastSyncedAt = lastSyncedAt
    }

    public static let `default` = HealthKitSyncPreferences()

    /// The kinds a sync reads.
    public var readKinds: Set<HealthKind> {
        var kinds: Set<HealthKind> = []
        if syncSteps { kinds.insert(.steps) }
        if syncWeight { kinds.insert(.weight) }
        if syncWorkouts { kinds.insert(.workouts) }
        if readsVitals { kinds.insert(.vitals) }
        return kinds
    }

    public var pendingLongRead: Set<HealthKind> {
        readKinds.subtracting((longReadKinds ?? []).compactMap(HealthKind.init))
    }

    public mutating func markLongRead(_ kinds: Set<HealthKind>) {
        longReadKinds = Set(longReadKinds ?? []).union(kinds.map(\.rawValue)).sorted()
    }

    public mutating func forgetLongRead(_ kinds: Set<HealthKind> = Set(HealthKind.allCases)) {
        longReadKinds?.removeAll { kind in kinds.contains { $0.rawValue == kind } }
    }

    /// A kind no longer read misses days: turned on again, it is read far again.
    public mutating func forgetUnreadKinds() {
        forgetLongRead(Set(HealthKind.allCases).subtracting(readKinds))
    }

    /// To read these kinds alone.
    public func restricted(to kinds: Set<HealthKind>) -> HealthKitSyncPreferences {
        var preferences = self
        preferences.syncSteps = syncSteps && kinds.contains(.steps)
        preferences.syncWeight = syncWeight && kinds.contains(.weight)
        preferences.syncWorkouts = syncWorkouts && kinds.contains(.workouts)
        preferences.syncVitals = readsVitals && kinds.contains(.vitals)
        return preferences
    }

    /// Two weigh-ins or sessions a day over the two years a sync can read back.
    private static let maxRemoved = 1500

    public mutating func markWeightRemoved(on date: String) {
        guard lastSyncedAt != nil else { return }
        removedWeightDays = Array(((removedWeightDays ?? []).filter { $0 != date } + [date]).suffix(Self.maxRemoved))
    }

    public mutating func markWeightKept(on date: String) {
        removedWeightDays?.removeAll { $0 == date }
    }

    public mutating func markWorkoutRemoved(_ id: UUID) {
        guard lastSyncedAt != nil else { return }
        removedWorkouts = Array(((removedWorkouts ?? []).filter { $0 != id } + [id]).suffix(Self.maxRemoved))
    }
}

/// Deterministic payload produced from a `NutritionEntry` to write/update HealthKit dietary samples.
public struct HealthKitNutritionPayload: Equatable, Sendable {
    public let entryId: String
    public let foodName: String
    public let date: Date
    public let kcal: Double
    public let proteinGrams: Double
    public let carbsGrams: Double
    public let fatGrams: Double

    public init(
        entryId: String,
        foodName: String,
        date: Date,
        kcal: Double,
        proteinGrams: Double,
        carbsGrams: Double,
        fatGrams: Double
    ) {
        self.entryId = entryId
        self.foodName = foodName
        self.date = date
        self.kcal = kcal
        self.proteinGrams = proteinGrams
        self.carbsGrams = carbsGrams
        self.fatGrams = fatGrams
    }

    public func syncIdentifier(nutrient: String) -> String {
        "noop-entry-\(entryId)-\(nutrient)"
    }
}

/// Pure merge and mapping helpers for Apple Health data so they are tested on macOS without HealthKit.
public enum HealthKitSyncLogic {
    /// Stable HealthKit sync identifier for a daily weight entry (`yyyy-MM-dd`).
    public static func weightSyncIdentifier(for date: String) -> String {
        "noop-weight-\(date)"
    }

    /// Merges weights read from HealthKit into Noop's local weights.
    /// Days already logged in Noop keep their local value; missing days are filled from HealthKit.
    /// Days in `removed` were deleted in Noop and stay empty.
    public static func mergeWeights(
        local: [WeightEntry], imported: [WeightEntry], removed: [String] = []
    ) -> [WeightEntry] {
        var byDate = Dictionary(uniqueKeysWithValues: local.map { ($0.date, $0) })
        for entry in imported where WeightLog.validRange.contains(entry.kilograms) {
            if byDate[entry.date] == nil, !removed.contains(entry.date) {
                byDate[entry.date] = WeightEntry(
                    date: entry.date,
                    kilograms: (entry.kilograms * 10).rounded() / 10
                )
            }
        }
        return byDate.values.sorted { $0.date < $1.date }
    }

    /// Merges daily step counts by taking the highest count per day so Apple Watch and iPhone pedometer
    /// never overwrite each other downward.
    public static func mergeSteps(local: [String: Int], imported: [String: Int]) -> [String: Int] {
        var result = local
        for (day, count) in imported where count > 0 {
            result[day] = max(result[day] ?? 0, count)
        }
        return result
    }

    /// Merges daily walking/running distances in meters by taking the highest value per day.
    public static func mergeMeters(local: [String: Double], imported: [String: Double]) -> [String: Double] {
        var result = local
        for (day, meters) in imported where meters > 0 {
            result[day] = max(result[day] ?? 0, meters)
        }
        return result
    }

    /// Adds the workouts of Apple Health that Noop does not have yet. A session already in Noop keeps its values,
    /// since it may have been edited. The same effort is often recorded twice
    /// (watch, strap, by hand): it stays one session, so that its calories count once.
    public static func mergeWorkouts(
        local: [ManualSession], imported: [ManualSession], removed: [UUID] = []
    ) -> [ManualSession] {
        var result = local
        // Longest first: a warm-up recorded apart must not speak for the whole session.
        let workouts = imported
            .filter { $0.minutes > 0 && !removed.contains($0.id) }
            .sorted { ($0.minutes, $1.start) > ($1.minutes, $0.start) }
        for workout in workouts {
            // Typed after the import: the typed session replaces an imported copy nobody completed.
            if let copy = result.firstIndex(where: { $0.id == workout.id }),
               result[copy].exercises == nil, result[copy].note == nil,
               result.contains(where: { $0.id != workout.id && $0.fromAppleHealth != true && isSameEffort($0, workout) }) {
                result.remove(at: copy)
            }
            if let index = result.firstIndex(where: { $0.id == workout.id })
                ?? result.firstIndex(where: { isSameEffort($0, workout) }) {
                result[index].fromAppleHealth = true
                // The session's own calories cover its steps: they must not count as walking too.
                if result[index].steps == 0 { result[index].steps = workout.steps }
            } else {
                result.append(workout)
            }
        }
        return result == local ? local : result.sorted { $0.start < $1.start }
    }

    /// At least half of the shorter one is inside the other.
    static func isSameEffort(_ a: ManualSession, _ b: ManualSession) -> Bool {
        let endA = a.start.addingTimeInterval(Double(a.minutes) * 60)
        let endB = b.start.addingTimeInterval(Double(b.minutes) * 60)
        let shared = min(endA, endB).timeIntervalSince(max(a.start, b.start))
        return shared >= Double(min(a.minutes, b.minutes)) * 30
    }

    /// Builds the HealthKit dietary write payload for a meal entry.
    public static func nutritionPayload(for entry: NutritionEntry) -> HealthKitNutritionPayload {
        HealthKitNutritionPayload(
            entryId: entry.id.uuidString.lowercased(),
            foodName: entry.foodName,
            date: entry.eatenAt,
            kcal: max(0, entry.nutrients.kcal),
            proteinGrams: max(0, entry.nutrients.protein),
            carbsGrams: max(0, entry.nutrients.netCarbs),
            fatGrams: max(0, entry.nutrients.fat)
        )
    }

    /// Anchor date for writing a `yyyy-MM-dd` weight into HealthKit (noon local time, or `now` if today).
    public static func weightSampleDate(
        for dayKey: String,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> Date {
        if dayKey == LocalDay.key(for: now, timeZone: timeZone) {
            return now
        }
        let parts = dayKey.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return now }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var comps = DateComponents()
        comps.year = parts[0]
        comps.month = parts[1]
        comps.day = parts[2]
        comps.hour = 12
        return calendar.date(from: comps) ?? now
    }
}
