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
    public static func mergeWeights(local: [WeightEntry], imported: [WeightEntry]) -> [WeightEntry] {
        var byDate = Dictionary(uniqueKeysWithValues: local.map { ($0.date, $0) })
        for entry in imported where WeightLog.validRange.contains(entry.kilograms) {
            if byDate[entry.date] == nil {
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

    /// Merges imported HealthKit workouts (keyed by their `HKWorkout.uuid`) with local manual sessions.
    /// Existing sessions with other UUIDs are preserved untouched; re-syncing updates imported sessions in place.
    public static func mergeWorkouts(local: [ManualSession], imported: [ManualSession]) -> [ManualSession] {
        let validImported = imported.filter { $0.minutes > 0 }
        var byId = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
        for session in validImported {
            byId[session.id] = session
        }
        return byId.values.sorted { $0.start < $1.start }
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
