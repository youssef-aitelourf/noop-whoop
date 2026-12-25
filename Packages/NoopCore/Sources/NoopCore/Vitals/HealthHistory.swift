import Foundation

/// What a sync reads from Apple Health, one switch each in the settings.
public enum HealthKind: String, CaseIterable, Sendable {
    case steps, weight, workouts, vitals
}

/// What one read of Apple Health gave.
public struct HealthKitSnapshot: Sendable {
    public var steps: [String: Int]
    public var meters: [String: Double]
    public var weights: [WeightEntry]
    public var workouts: [ManualSession]
    public var vitals: [String: PhoneHealthDay]
    /// Read only in part: what is missing must be asked again.
    public var incompleteKinds: Set<HealthKind> = []

    public init(
        steps: [String: Int] = [:], meters: [String: Double] = [:], weights: [WeightEntry] = [],
        workouts: [ManualSession] = [], vitals: [String: PhoneHealthDay] = [:]
    ) {
        self.steps = steps
        self.meters = meters
        self.weights = weights
        self.workouts = workouts
        self.vitals = vitals
    }
}

/// What the app keeps that Apple Health can add to.
public struct HealthRecords: Equatable, Sendable {
    /// Read by every sync.
    public static let recentDays = 30
    /// Read once, and how long the measures of a day are kept.
    public static let keptDays = 730

    public var steps: [String: Int]
    public var meters: [String: Double]
    public var weights: [WeightEntry]
    public var sessions: [ManualSession]
    public var phoneDays: [String: PhoneHealthDay]

    public init(
        steps: [String: Int] = [:], meters: [String: Double] = [:], weights: [WeightEntry] = [],
        sessions: [ManualSession] = [], phoneDays: [String: PhoneHealthDay] = [:]
    ) {
        self.steps = steps
        self.meters = meters
        self.weights = weights
        self.sessions = sessions
        self.phoneDays = phoneDays
    }

    /// With what was read added. What was entered in Noop is never replaced, what was deleted stays out.
    /// The long read ends after later syncs may have run: on the recent days, theirs stay.
    public func merging(
        _ imported: HealthKitSnapshot, kinds: Set<HealthKind>, removedWeightDays: [String] = [],
        removedWorkouts: [UUID] = [], today: String, isLongRead: Bool
    ) -> HealthRecords {
        var records = self
        if kinds.contains(.steps) {
            records.steps = HealthKitSyncLogic.mergeSteps(local: steps, imported: imported.steps)
            records.meters = HealthKitSyncLogic.mergeMeters(local: meters, imported: imported.meters)
        }
        if kinds.contains(.weight) {
            records.weights = HealthKitSyncLogic.mergeWeights(
                local: weights, imported: imported.weights, removed: removedWeightDays
            )
        }
        if kinds.contains(.workouts) {
            records.sessions = HealthKitSyncLogic.mergeWorkouts(
                local: sessions, imported: imported.workouts, removed: removedWorkouts
            )
        }
        let oldest = TrendSeries.day(today, adding: 1 - Self.keptDays)
        let recent = TrendSeries.day(today, adding: 1 - Self.recentDays)
        if !kinds.contains(.vitals) {
            // Turned off: a sync forgets what it had read. The long read only touches what it was asked.
            if !isLongRead { records.phoneDays = [:] }
        } else if isLongRead {
            let kept = phoneDays.filter { day, _ in
                day >= recent || (imported.incompleteKinds.contains(.vitals) && day >= oldest)
            }
            records.phoneDays = imported.vitals.filter { $0.key >= oldest }.merging(kept) { _, mine in mine }
        } else {
            records.phoneDays = PhoneHealthDay.merging(
                phoneDays, imported: imported.vitals, from: recent, keepingFrom: oldest
            )
        }
        return records
    }
}
