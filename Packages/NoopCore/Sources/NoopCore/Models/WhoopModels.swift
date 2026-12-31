import Foundation

// MARK: - WHOOP Developer API v2 Official Data Schemas

public enum ScoreState: String, Codable, Sendable, Equatable {
    case scored = "SCORED"
    case pendingScore = "PENDING_SCORE"
    case unscorable = "UNSCORABLE"
}

public struct WhoopProfile: Codable, Sendable, Equatable {
    public let userId: Int
    public let email: String
    public let firstName: String
    public let lastName: String

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case email
        case firstName = "first_name"
        case lastName = "last_name"
    }

    public init(userId: Int, email: String, firstName: String, lastName: String) {
        self.userId = userId
        self.email = email
        self.firstName = firstName
        self.lastName = lastName
    }
}

public struct WhoopBodyMeasurement: Codable, Sendable, Equatable {
    public let heightMeter: Double
    public let weightKilogram: Double
    public let maxHeartRate: Int

    enum CodingKeys: String, CodingKey {
        case heightMeter = "height_meter"
        case weightKilogram = "weight_kilogram"
        case maxHeartRate = "max_heart_rate"
    }

    public init(heightMeter: Double, weightKilogram: Double, maxHeartRate: Int) {
        self.heightMeter = heightMeter
        self.weightKilogram = weightKilogram
        self.maxHeartRate = maxHeartRate
    }
}

public struct WhoopCycleScore: Codable, Sendable, Equatable {
    public let strain: Double
    public let kilojoules: Double
    public let averageHeartRate: Int
    public let maxHeartRate: Int

    enum CodingKeys: String, CodingKey {
        case strain
        case kilojoules
        case averageHeartRate = "average_heart_rate"
        case maxHeartRate = "max_heart_rate"
    }

    public init(strain: Double, kilojoules: Double, averageHeartRate: Int, maxHeartRate: Int) {
        self.strain = strain
        self.kilojoules = kilojoules
        self.averageHeartRate = averageHeartRate
        self.maxHeartRate = maxHeartRate
    }
}

public struct WhoopCycle: Codable, Sendable, Equatable, Identifiable {
    public let id: Int
    public let userId: Int
    public let createdAt: String
    public let updatedAt: String
    public let start: String
    public let end: String?
    public let timezoneOffset: String
    public let scoreState: ScoreState
    public let score: WhoopCycleScore?

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case start
        case end
        case timezoneOffset = "timezone_offset"
        case scoreState = "score_state"
        case score
    }

    public init(
        id: Int,
        userId: Int,
        createdAt: String,
        updatedAt: String,
        start: String,
        end: String?,
        timezoneOffset: String,
        scoreState: ScoreState,
        score: WhoopCycleScore?
    ) {
        self.id = id
        self.userId = userId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.start = start
        self.end = end
        self.timezoneOffset = timezoneOffset
        self.scoreState = scoreState
        self.score = score
    }
}

public struct WhoopRecoveryScore: Codable, Sendable, Equatable {
    public let userCalibrating: Bool
    public let recoveryScore: Double
    public let restingHeartRate: Double
    /// Nil when the strap gave too few beat intervals: never estimated.
    public let hrvRmssdMilli: Double?
    public let spo2Percentage: Double?
    /// True when `spo2Percentage` comes from an unvalidated strap candidate field (e.g. WHOOP 4.0 v24 @86).
    /// Candidate estimates are display-only and MUST NOT drive health alerts or illness triggers.
    public let spo2IsCandidateEstimate: Bool
    public let skinTempCelsius: Double?

    /// Returns `spo2Percentage` only when backed by a validated source (never for unvalidated candidates).
    public var validatedSpo2Percentage: Double? {
        spo2IsCandidateEstimate ? nil : spo2Percentage
    }

    enum CodingKeys: String, CodingKey {
        case userCalibrating = "user_calibrating"
        case recoveryScore = "recovery_score"
        case restingHeartRate = "resting_heart_rate"
        case hrvRmssdMilli = "hrv_rmssd_milli"
        case spo2Percentage = "spo2_percentage"
        case spo2IsCandidateEstimate = "spo2_is_candidate_estimate"
        case skinTempCelsius = "skin_temp_celsius"
    }

    public init(
        userCalibrating: Bool,
        recoveryScore: Double,
        restingHeartRate: Double,
        hrvRmssdMilli: Double?,
        spo2Percentage: Double?,
        skinTempCelsius: Double?,
        spo2IsCandidateEstimate: Bool = false
    ) {
        self.userCalibrating = userCalibrating
        self.recoveryScore = recoveryScore
        self.restingHeartRate = restingHeartRate
        self.hrvRmssdMilli = hrvRmssdMilli
        self.spo2Percentage = spo2Percentage
        self.spo2IsCandidateEstimate = spo2IsCandidateEstimate
        self.skinTempCelsius = skinTempCelsius
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.userCalibrating = try c.decode(Bool.self, forKey: .userCalibrating)
        self.recoveryScore = try c.decode(Double.self, forKey: .recoveryScore)
        self.restingHeartRate = try c.decode(Double.self, forKey: .restingHeartRate)
        self.hrvRmssdMilli = try c.decodeIfPresent(Double.self, forKey: .hrvRmssdMilli)
        self.spo2Percentage = try c.decodeIfPresent(Double.self, forKey: .spo2Percentage)
        self.spo2IsCandidateEstimate = try c.decodeIfPresent(Bool.self, forKey: .spo2IsCandidateEstimate) ?? false
        self.skinTempCelsius = try c.decodeIfPresent(Double.self, forKey: .skinTempCelsius)
    }
}

public struct WhoopRecovery: Codable, Sendable, Equatable, Identifiable {
    public var id: Int { cycleId }
    public let cycleId: Int
    public let sleepId: String
    public let userId: Int
    public let createdAt: String
    public let updatedAt: String
    public let scoreState: ScoreState
    public let score: WhoopRecoveryScore?

    enum CodingKeys: String, CodingKey {
        case cycleId = "cycle_id"
        case sleepId = "sleep_id"
        case userId = "user_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case scoreState = "score_state"
        case score
    }

    public init(
        cycleId: Int,
        sleepId: String,
        userId: Int,
        createdAt: String,
        updatedAt: String,
        scoreState: ScoreState,
        score: WhoopRecoveryScore?
    ) {
        self.cycleId = cycleId
        self.sleepId = sleepId
        self.userId = userId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.scoreState = scoreState
        self.score = score
    }
}

public struct WhoopSleepStageSummary: Codable, Sendable, Equatable {
    public let totalInBedTimeMilli: Int
    public let totalAwakeTimeMilli: Int
    public let totalNoDataTimeMilli: Int
    public let totalLightSleepTimeMilli: Int
    public let totalSlowWaveSleepTimeMilli: Int
    public let totalRemSleepTimeMilli: Int
    public let sleepCycleCount: Int
    public let disturbanceCount: Int

    enum CodingKeys: String, CodingKey {
        case totalInBedTimeMilli = "total_in_bed_time_milli"
        case totalAwakeTimeMilli = "total_awake_time_milli"
        case totalNoDataTimeMilli = "total_no_data_time_milli"
        case totalLightSleepTimeMilli = "total_light_sleep_time_milli"
        case totalSlowWaveSleepTimeMilli = "total_slow_wave_sleep_time_milli"
        case totalRemSleepTimeMilli = "total_rem_sleep_time_milli"
        case sleepCycleCount = "sleep_cycle_count"
        case disturbanceCount = "disturbance_count"
    }

    public init(
        totalInBedTimeMilli: Int,
        totalAwakeTimeMilli: Int,
        totalNoDataTimeMilli: Int,
        totalLightSleepTimeMilli: Int,
        totalSlowWaveSleepTimeMilli: Int,
        totalRemSleepTimeMilli: Int,
        sleepCycleCount: Int,
        disturbanceCount: Int
    ) {
        self.totalInBedTimeMilli = totalInBedTimeMilli
        self.totalAwakeTimeMilli = totalAwakeTimeMilli
        self.totalNoDataTimeMilli = totalNoDataTimeMilli
        self.totalLightSleepTimeMilli = totalLightSleepTimeMilli
        self.totalSlowWaveSleepTimeMilli = totalSlowWaveSleepTimeMilli
        self.totalRemSleepTimeMilli = totalRemSleepTimeMilli
        self.sleepCycleCount = sleepCycleCount
        self.disturbanceCount = disturbanceCount
    }

    public var totalAsleepMilli: Int {
        totalLightSleepTimeMilli + totalSlowWaveSleepTimeMilli + totalRemSleepTimeMilli
    }
}

public struct WhoopSleepNeeded: Codable, Sendable, Equatable {
    public let baselineMilli: Int
    public let needFromSleepDebtMilli: Int
    public let needFromRecentStrainMilli: Int
    public let needFromRecentNapMilli: Int

    enum CodingKeys: String, CodingKey {
        case baselineMilli = "baseline_milli"
        case needFromSleepDebtMilli = "need_from_sleep_debt_milli"
        case needFromRecentStrainMilli = "need_from_recent_strain_milli"
        case needFromRecentNapMilli = "need_from_recent_nap_milli"
    }

    public init(
        baselineMilli: Int,
        needFromSleepDebtMilli: Int,
        needFromRecentStrainMilli: Int,
        needFromRecentNapMilli: Int
    ) {
        self.baselineMilli = baselineMilli
        self.needFromSleepDebtMilli = needFromSleepDebtMilli
        self.needFromRecentStrainMilli = needFromRecentStrainMilli
        self.needFromRecentNapMilli = needFromRecentNapMilli
    }

    public var totalNeededMilli: Int {
        max(0, baselineMilli + needFromSleepDebtMilli + needFromRecentStrainMilli + needFromRecentNapMilli)
    }
}

public enum WhoopSleepStage: String, Codable, Sendable, Equatable {
    case awake
    case rem
    case light
    case deep
}

public struct WhoopSleepStageSegment: Codable, Sendable, Equatable, Identifiable {
    public let startUnix: Int64
    public let endUnix: Int64
    public let stage: WhoopSleepStage

    public var id: String { "\(startUnix)-\(endUnix)-\(stage.rawValue)" }

    public init(startUnix: Int64, endUnix: Int64, stage: WhoopSleepStage) {
        self.startUnix = startUnix
        self.endUnix = endUnix
        self.stage = stage
    }
}

public struct WhoopSleepScore: Codable, Sendable, Equatable {
    public let stageSummary: WhoopSleepStageSummary
    public let sleepNeeded: WhoopSleepNeeded
    public let respiratoryRate: Double?
    public let sleepPerformancePercentage: Double
    public let sleepConsistencyPercentage: Double?
    public let sleepEfficiencyPercentage: Double
    /// Chronological hypnogram segments (optional for backward compatibility).
    public let stages: [WhoopSleepStageSegment]?

    enum CodingKeys: String, CodingKey {
        case stageSummary = "stage_summary"
        case sleepNeeded = "sleep_needed"
        case respiratoryRate = "respiratory_rate"
        case sleepPerformancePercentage = "sleep_performance_percentage"
        case sleepConsistencyPercentage = "sleep_consistency_percentage"
        case sleepEfficiencyPercentage = "sleep_efficiency_percentage"
        case stages = "stages"
    }

    public init(
        stageSummary: WhoopSleepStageSummary,
        sleepNeeded: WhoopSleepNeeded,
        respiratoryRate: Double?,
        sleepPerformancePercentage: Double,
        sleepConsistencyPercentage: Double?,
        sleepEfficiencyPercentage: Double,
        stages: [WhoopSleepStageSegment]? = nil
    ) {
        self.stageSummary = stageSummary
        self.sleepNeeded = sleepNeeded
        self.respiratoryRate = respiratoryRate
        self.sleepPerformancePercentage = sleepPerformancePercentage
        self.sleepConsistencyPercentage = sleepConsistencyPercentage
        self.sleepEfficiencyPercentage = sleepEfficiencyPercentage
        self.stages = stages
    }
}

public struct WhoopSleep: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let cycleId: Int?
    public let userId: Int
    public let createdAt: String
    public let updatedAt: String
    public let start: String
    public let end: String
    public let timezoneOffset: String
    public let nap: Bool
    public let scoreState: ScoreState
    public let score: WhoopSleepScore?

    enum CodingKeys: String, CodingKey {
        case id
        case cycleId = "cycle_id"
        case userId = "user_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case start
        case end
        case timezoneOffset = "timezone_offset"
        case nap
        case scoreState = "score_state"
        case score
    }

    public init(
        id: String,
        cycleId: Int?,
        userId: Int,
        createdAt: String,
        updatedAt: String,
        start: String,
        end: String,
        timezoneOffset: String,
        nap: Bool,
        scoreState: ScoreState,
        score: WhoopSleepScore?
    ) {
        self.id = id
        self.cycleId = cycleId
        self.userId = userId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.start = start
        self.end = end
        self.timezoneOffset = timezoneOffset
        self.nap = nap
        self.scoreState = scoreState
        self.score = score
    }
}

public struct WhoopZoneDurations: Codable, Sendable, Equatable {
    public let zoneZeroMilli: Int
    public let zoneOneMilli: Int
    public let zoneTwoMilli: Int
    public let zoneThreeMilli: Int
    public let zoneFourMilli: Int
    public let zoneFiveMilli: Int

    enum CodingKeys: String, CodingKey {
        case zoneZeroMilli = "zone_zero_milli"
        case zoneOneMilli = "zone_one_milli"
        case zoneTwoMilli = "zone_two_milli"
        case zoneThreeMilli = "zone_three_milli"
        case zoneFourMilli = "zone_four_milli"
        case zoneFiveMilli = "zone_five_milli"
    }

    public init(
        zoneZeroMilli: Int,
        zoneOneMilli: Int,
        zoneTwoMilli: Int,
        zoneThreeMilli: Int,
        zoneFourMilli: Int,
        zoneFiveMilli: Int
    ) {
        self.zoneZeroMilli = zoneZeroMilli
        self.zoneOneMilli = zoneOneMilli
        self.zoneTwoMilli = zoneTwoMilli
        self.zoneThreeMilli = zoneThreeMilli
        self.zoneFourMilli = zoneFourMilli
        self.zoneFiveMilli = zoneFiveMilli
    }

    public var totalMilli: Int {
        zoneZeroMilli + zoneOneMilli + zoneTwoMilli + zoneThreeMilli + zoneFourMilli + zoneFiveMilli
    }
}

public struct WhoopWorkoutScore: Codable, Sendable, Equatable {
    public let strain: Double
    public let averageHeartRate: Int
    public let maxHeartRate: Int
    public let kilojoules: Double
    public let percentRecorded: Double
    public let distanceMeter: Double?
    public let altitudeGainMeter: Double?
    public let altitudeChangeMeter: Double?
    public let zoneDurations: WhoopZoneDurations

    enum CodingKeys: String, CodingKey {
        case strain
        case averageHeartRate = "average_heart_rate"
        case maxHeartRate = "max_heart_rate"
        case kilojoules
        case percentRecorded = "percent_recorded"
        case distanceMeter = "distance_meter"
        case altitudeGainMeter = "altitude_gain_meter"
        case altitudeChangeMeter = "altitude_change_meter"
        case zoneDurations = "zone_durations"
    }

    public init(
        strain: Double,
        averageHeartRate: Int,
        maxHeartRate: Int,
        kilojoules: Double,
        percentRecorded: Double,
        distanceMeter: Double? = nil,
        altitudeGainMeter: Double? = nil,
        altitudeChangeMeter: Double? = nil,
        zoneDurations: WhoopZoneDurations
    ) {
        self.strain = strain
        self.averageHeartRate = averageHeartRate
        self.maxHeartRate = maxHeartRate
        self.kilojoules = kilojoules
        self.percentRecorded = percentRecorded
        self.distanceMeter = distanceMeter
        self.altitudeGainMeter = altitudeGainMeter
        self.altitudeChangeMeter = altitudeChangeMeter
        self.zoneDurations = zoneDurations
    }
}

public struct WhoopWorkout: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let userId: Int
    public let createdAt: String
    public let updatedAt: String
    public let start: String
    public let end: String
    public let timezoneOffset: String
    public let sportId: Int
    public let sportName: String?
    public let scoreState: ScoreState
    public let score: WhoopWorkoutScore?

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case start
        case end
        case timezoneOffset = "timezone_offset"
        case sportId = "sport_id"
        case sportName = "sport_name"
        case scoreState = "score_state"
        case score
    }

    public init(
        id: String,
        userId: Int,
        createdAt: String,
        updatedAt: String,
        start: String,
        end: String,
        timezoneOffset: String,
        sportId: Int,
        sportName: String? = nil,
        scoreState: ScoreState,
        score: WhoopWorkoutScore?
    ) {
        self.id = id
        self.userId = userId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.start = start
        self.end = end
        self.timezoneOffset = timezoneOffset
        self.sportId = sportId
        self.sportName = sportName
        self.scoreState = scoreState
        self.score = score
    }
}

// MARK: - Noop Domain Models

public enum DataMode: String, Codable, Sendable, Equatable, CaseIterable {
    case bluetooth
    case synthetic
    case live
    /// My data: the choice saved in the settings, and a snapshot with no WHOOP measurement.
    case phone

    /// What the settings offer. Strap and account are no longer chosen: they are part of My data.
    public var choice: DataMode { self == .synthetic ? .synthetic : .phone }

    public var labelFr: String {
        switch self {
        case .phone: "Mes données"
        case .bluetooth: "Bluetooth 4.0"
        case .synthetic: "Synthétique"
        case .live: "API Cloud"
        }
    }
}

public enum SyntheticScenario: String, Codable, Sendable, Equatable, CaseIterable, Identifiable {
    case balanced
    case peakTraining = "peak_training"
    case overreaching
    case recoveryWeek = "recovery_week"

    public var id: String { rawValue }

    public var titleFr: String {
        switch self {
        case .balanced: "Équilibré"
        case .peakTraining: "Pic d'entraînement"
        case .overreaching: "Surentraînement"
        case .recoveryWeek: "Récupération"
        }
    }

    public var subtitleFr: String {
        switch self {
        case .balanced: "Routine sportive régulière, majorité verte et jaune"
        case .peakTraining: "Bloc intensif, strain 15–19 et VFC solide"
        case .overreaching: "VFC en baisse, FC repos élevée, dette de sommeil"
        case .recoveryWeek: "Deload, sommeil réparateur, récupérations 75–95%"
        }
    }
}

public struct WhoopDataset: Codable, Sendable, Equatable {
    public let source: DataMode
    public let scenario: SyntheticScenario?
    public let generatedAt: String
    public let profile: WhoopProfile
    public let bodyMeasurement: WhoopBodyMeasurement
    public let cycles: [WhoopCycle]
    public let recoveries: [WhoopRecovery]
    public let sleeps: [WhoopSleep]
    public let workouts: [WhoopWorkout]

    public init(
        source: DataMode,
        scenario: SyntheticScenario? = nil,
        generatedAt: String,
        profile: WhoopProfile,
        bodyMeasurement: WhoopBodyMeasurement,
        cycles: [WhoopCycle],
        recoveries: [WhoopRecovery],
        sleeps: [WhoopSleep],
        workouts: [WhoopWorkout]
    ) {
        self.source = source
        self.scenario = scenario
        self.generatedAt = generatedAt
        self.profile = profile
        self.bodyMeasurement = bodyMeasurement
        self.cycles = cycles
        self.recoveries = recoveries
        self.sleeps = sleeps
        self.workouts = workouts
    }
}

public enum RecoveryZone: String, Codable, Sendable, Equatable {
    case green
    case yellow
    case red

    public var labelFr: String {
        switch self {
        case .green: "Zone Verte"
        case .yellow: "Zone Jaune"
        case .red: "Zone Rouge"
        }
    }
}

public enum HabitKey: String, Codable, Sendable, Equatable, CaseIterable, Identifiable {
    case hydration
    case magnesium
    case sauna
    case meditation
    case lateCaffeine
    case alcohol
    case lateMeal
    case lateScreens
    case highStress

    public var id: String { rawValue }
}

public enum HabitCategory: String, Codable, Sendable, Equatable {
    case positive
    case negative
}

public struct HabitDefinition: Sendable, Equatable, Identifiable {
    public var id: HabitKey { key }
    public let key: HabitKey
    public let labelFr: String
    public let descriptionFr: String
    public let sfSymbol: String
    public let category: HabitCategory

    public init(
        key: HabitKey,
        labelFr: String,
        descriptionFr: String,
        sfSymbol: String,
        category: HabitCategory
    ) {
        self.key = key
        self.labelFr = labelFr
        self.descriptionFr = descriptionFr
        self.sfSymbol = sfSymbol
        self.category = category
    }
}

public struct JournalEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { date }
    public let date: String // YYYY-MM-DD
    public var habits: [HabitKey: Bool]
    public var notes: String
    public var updatedAt: String

    public init(date: String, habits: [HabitKey: Bool], notes: String = "", updatedAt: String) {
        self.date = date
        self.habits = habits
        self.notes = notes
        self.updatedAt = updatedAt
    }
}

public struct HabitImpact: Codable, Sendable, Equatable, Identifiable {
    public var id: HabitKey { key }
    public let key: HabitKey
    public let labelFr: String
    public let category: HabitCategory
    public let avgRecoveryWith: Double?
    public let avgRecoveryWithout: Double?
    public let deltaRecovery: Double?
    public let deltaHrv: Double?
    public let occurrences: Int

    public init(
        key: HabitKey,
        labelFr: String,
        category: HabitCategory,
        avgRecoveryWith: Double?,
        avgRecoveryWithout: Double?,
        deltaRecovery: Double?,
        deltaHrv: Double?,
        occurrences: Int
    ) {
        self.key = key
        self.labelFr = labelFr
        self.category = category
        self.avgRecoveryWith = avgRecoveryWith
        self.avgRecoveryWithout = avgRecoveryWithout
        self.deltaRecovery = deltaRecovery
        self.deltaHrv = deltaHrv
        self.occurrences = occurrences
    }
}

public enum HealthMetricKind: String, Codable, Sendable, Equatable, Identifiable {
    case rhr
    case hrv
    case respiratoryRate
    case spo2
    case skinTemp

    public var id: String { rawValue }
}

public enum HealthMetricStatus: String, Codable, Sendable, Equatable {
    case optimal
    case warning
    case alert

    public var labelFr: String {
        switch self {
        case .optimal: "Dans la norme"
        case .warning: "À surveiller"
        case .alert: "Hors norme"
        }
    }
}

public struct HealthMonitorMetric: Codable, Sendable, Equatable, Identifiable {
    public var id: HealthMetricKind { kind }
    public let kind: HealthMetricKind
    public let labelFr: String
    public let shortLabel: String
    public let value: Double
    public let unit: String
    public let baseline: Double
    public let minNormal: Double
    public let maxNormal: Double
    public let delta: Double
    public let status: HealthMetricStatus
    public let higherIsBetter: Bool

    public init(
        kind: HealthMetricKind,
        labelFr: String,
        shortLabel: String,
        value: Double,
        unit: String,
        baseline: Double,
        minNormal: Double,
        maxNormal: Double,
        delta: Double,
        status: HealthMetricStatus,
        higherIsBetter: Bool
    ) {
        self.kind = kind
        self.labelFr = labelFr
        self.shortLabel = shortLabel
        self.value = value
        self.unit = unit
        self.baseline = baseline
        self.minNormal = minNormal
        self.maxNormal = maxNormal
        self.delta = delta
        self.status = status
        self.higherIsBetter = higherIsBetter
    }
}

public struct StrainTarget: Codable, Sendable, Equatable {
    public let min: Double
    public let max: Double
    public let labelFr: String

    public init(min: Double, max: Double, labelFr: String) {
        self.min = min
        self.max = max
        self.labelFr = labelFr
    }
}

public struct DaySummary: Codable, Sendable, Equatable, Identifiable {
    public var id: String { date }
    public let date: String // YYYY-MM-DD
    public let cycleId: Int
    public let recovery: WhoopRecovery?
    public let cycle: WhoopCycle?
    public let sleep: WhoopSleep?
    public let naps: [WhoopSleep]
    public let workouts: [WhoopWorkout]
    public let journal: JournalEntry?
    public let recoveryZone: RecoveryZone
    public let strainTarget: StrainTarget
    public let sleepDurationMilli: Int
    public let sleepNeededMilli: Int
    public let sleepDebtMilli: Int
    public let caloriesBurned: Int

    public init(
        date: String,
        cycleId: Int,
        recovery: WhoopRecovery?,
        cycle: WhoopCycle?,
        sleep: WhoopSleep?,
        naps: [WhoopSleep],
        workouts: [WhoopWorkout],
        journal: JournalEntry?,
        recoveryZone: RecoveryZone,
        strainTarget: StrainTarget,
        sleepDurationMilli: Int,
        sleepNeededMilli: Int,
        sleepDebtMilli: Int,
        caloriesBurned: Int
    ) {
        self.date = date
        self.cycleId = cycleId
        self.recovery = recovery
        self.cycle = cycle
        self.sleep = sleep
        self.naps = naps
        self.workouts = workouts
        self.journal = journal
        self.recoveryZone = recoveryZone
        self.strainTarget = strainTarget
        self.sleepDurationMilli = sleepDurationMilli
        self.sleepNeededMilli = sleepNeededMilli
        self.sleepDebtMilli = sleepDebtMilli
        self.caloriesBurned = caloriesBurned
    }
}

public struct BaselineMetrics: Codable, Sendable, Equatable {
    public let avgRecovery: Double
    public let avgStrain: Double
    public let avgHrv: Double
    public let avgRhr: Double
    public let avgSleepPerformance: Double
    public let avgSleepHours: Double
    public let avgRespiratoryRate: Double
    public let avgSpo2: Double
    public let avgSkinTemp: Double
    public let hrvStdDev: Double
    public let rhrStdDev: Double

    public init(
        avgRecovery: Double,
        avgStrain: Double,
        avgHrv: Double,
        avgRhr: Double,
        avgSleepPerformance: Double,
        avgSleepHours: Double,
        avgRespiratoryRate: Double,
        avgSpo2: Double,
        avgSkinTemp: Double,
        hrvStdDev: Double,
        rhrStdDev: Double
    ) {
        self.avgRecovery = avgRecovery
        self.avgStrain = avgStrain
        self.avgHrv = avgHrv
        self.avgRhr = avgRhr
        self.avgSleepPerformance = avgSleepPerformance
        self.avgSleepHours = avgSleepHours
        self.avgRespiratoryRate = avgRespiratoryRate
        self.avgSpo2 = avgSpo2
        self.avgSkinTemp = avgSkinTemp
        self.hrvStdDev = hrvStdDev
        self.rhrStdDev = rhrStdDev
    }
}

public struct DashboardSnapshot: Codable, Sendable, Equatable {
    public let mode: DataMode
    public let scenario: SyntheticScenario
    public let profile: WhoopProfile
    public let bodyMeasurement: WhoopBodyMeasurement
    public let days: [DaySummary]
    public let latestDay: DaySummary
    public let baselines: BaselineMetrics
    public let healthMonitor: [HealthMonitorMetric]
    public let habitImpacts: [HabitImpact]

    public init(
        mode: DataMode,
        scenario: SyntheticScenario,
        profile: WhoopProfile,
        bodyMeasurement: WhoopBodyMeasurement,
        days: [DaySummary],
        latestDay: DaySummary,
        baselines: BaselineMetrics,
        healthMonitor: [HealthMonitorMetric],
        habitImpacts: [HabitImpact]
    ) {
        self.mode = mode
        self.scenario = scenario
        self.profile = profile
        self.bodyMeasurement = bodyMeasurement
        self.days = days
        self.latestDay = latestDay
        self.baselines = baselines
        self.healthMonitor = healthMonitor
        self.habitImpacts = habitImpacts
    }
}

// MARK: - AI Coach Models

public enum AiProvider: String, Codable, Sendable, Equatable, CaseIterable, Identifiable {
    case auto
    case gemini
    case openrouter
    case anthropic
    case openai

    public var id: String { rawValue }
}

public enum CoachRole: String, Codable, Sendable, Equatable {
    case user
    case assistant
}

public struct CoachMessage: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let role: CoachRole
    public let content: String
    public let timestamp: Date
    public let providerUsed: String?
    public let modelUsed: String?
    /// Optional: conversations saved by older versions do not have it.
    public var proposals: [CoachProposal]?
    /// Optional for the same reason.
    public var visuals: [CoachVisual]?

    public init(
        id: String = UUID().uuidString,
        role: CoachRole,
        content: String,
        timestamp: Date = Date(),
        providerUsed: String? = nil,
        modelUsed: String? = nil,
        proposals: [CoachProposal]? = nil,
        visuals: [CoachVisual]? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp
        self.providerUsed = providerUsed
        self.modelUsed = modelUsed
        self.proposals = proposals
        self.visuals = visuals
    }
}

public struct WhoopOAuthTokens: Codable, Sendable, Equatable {
    public let accessToken: String
    public let refreshToken: String?
    public let expiresAt: Date
    public let scope: String

    public init(accessToken: String, refreshToken: String?, expiresAt: Date, scope: String) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.scope = scope
    }

    public var isExpired: Bool {
        Date().addingTimeInterval(60) >= expiresAt
    }
}

// MARK: - WHOOP 4.0 Direct BLE & Local SQLite Models

public enum BleSampleSource: String, Codable, Sendable, Equatable {
    case realtime
    case historical
    case standardHR
}

public struct BleSensorSample: Codable, Sendable, Equatable, Identifiable {
    public var id: Int64 { timestamp }
    public let timestamp: Int64 // Unix seconds
    public let heartRate: Int // bpm
    public let rrIntervalsMs: [Int] // beat-to-beat intervals in milliseconds
    public let accelMagnitudeG: Double? // gravity-normalized magnitude (~1.0 at rest)
    public let accelX: Double? // 3D gravity X axis (g)
    public let accelY: Double? // 3D gravity Y axis (g)
    public let accelZ: Double? // 3D gravity Z axis (g)
    public let skinContact: Bool
    public let skinTempRaw: Int?
    /// WHOOP 4.0 v24 frame[76] (u16 LE): likely skin temperature in tenths of °C (0.1 °C, no anchor).
    /// Source: OpenStrap/protocol#90 & ryanbr/noop#2945.
    public let skinTempV24DeciC: Int?
    public let spo2RawRed: Int?
    public let spo2RawIr: Int?
    /// WHOOP 4.0 v24 frame[86] (u8): candidate strap-computed SpO2 % (70...100), duty-cycled ~30 s / ~19 min
    /// only while optical slots 2/3 are active. Source: OpenStrap/protocol#90 & ryanbr/noop#2945.
    public let spo2CandidatePct: Int?
    public let respirationRaw: Int?
    /// WHOOP 4.0 v24 frame[84] bits 4-5: the strap's own sleep state (0 wake, 1 still,
    /// 2 asleep, 3 up). Source: noop_forge#87, OpenStrap/edge#1374. nil when absent.
    public let strapSleepState: Int?
    public let source: BleSampleSource

    /// Strap on the wrist: a valid heart rate (25...250 bpm). WHOOP 4.0 v24 has no contact
    /// flag at frame[55] (top byte of the f32 at frame[52], noop_forge#86), so wear is never
    /// read from `skinContact`. Computed, so it also applies to rows already in SQLite.
    public var isWorn: Bool { (25...250).contains(heartRate) }

    public init(
        timestamp: Int64,
        heartRate: Int,
        rrIntervalsMs: [Int] = [],
        accelMagnitudeG: Double? = nil,
        accelX: Double? = nil,
        accelY: Double? = nil,
        accelZ: Double? = nil,
        skinContact: Bool = true,
        skinTempRaw: Int? = nil,
        skinTempV24DeciC: Int? = nil,
        spo2RawRed: Int? = nil,
        spo2RawIr: Int? = nil,
        spo2CandidatePct: Int? = nil,
        respirationRaw: Int? = nil,
        strapSleepState: Int? = nil,
        source: BleSampleSource = .realtime
    ) {
        self.timestamp = timestamp
        self.heartRate = heartRate
        self.rrIntervalsMs = rrIntervalsMs
        self.accelMagnitudeG = accelMagnitudeG
        self.accelX = accelX
        self.accelY = accelY
        self.accelZ = accelZ
        self.skinContact = skinContact
        self.skinTempRaw = skinTempRaw
        self.skinTempV24DeciC = skinTempV24DeciC
        self.spo2RawRed = spo2RawRed
        self.spo2RawIr = spo2RawIr
        self.spo2CandidatePct = spo2CandidatePct
        self.respirationRaw = respirationRaw
        self.strapSleepState = strapSleepState
        self.source = source
    }
}

public enum StrapConnectionState: String, Codable, Sendable, Equatable {
    case bluetoothUnavailable
    case disconnected
    case scanning
    case connecting
    case handshaking
    case connected
    case syncingHistory

    public var labelFr: String {
        switch self {
        case .bluetoothUnavailable: "Bluetooth indisponible"
        case .disconnected: "Déconnecté"
        case .scanning: "Recherche WHOOP 4.0…"
        case .connecting: "Connexion…"
        case .handshaking: "Initialisation…"
        case .connected: "Connecté"
        case .syncingHistory: "Synchro mémoire…"
        }
    }

    public var isOnline: Bool {
        self == .connected || self == .syncingHistory
    }
}

public struct DiscoveredStrap: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let rssi: Int
    public let lastSeen: Date

    public init(id: UUID, name: String, rssi: Int, lastSeen: Date = Date()) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.lastSeen = lastSeen
    }
}

public struct StrapLiveStatus: Codable, Sendable, Equatable {
    public var state: StrapConnectionState
    public var peripheralId: UUID?
    public var peripheralName: String?
    public var serialNumber: String?
    public var batteryPercent: Double?
    public var liveHeartRate: Int?
    public var liveRrMs: Int?
    public var onWrist: Bool?
    public var historyRecordsSyncedThisSession: Int
    public var totalStoredSamples: Int
    public var lastHistorySyncAt: Date?
    public var lastSampleAt: Date?
    /// The strap refused to pair: the person has to act before a new try can work.
    public var pairingRefused: Bool
    public var recentLogs: [String]

    public init(
        state: StrapConnectionState = .disconnected,
        peripheralId: UUID? = nil,
        peripheralName: String? = nil,
        serialNumber: String? = nil,
        batteryPercent: Double? = nil,
        liveHeartRate: Int? = nil,
        liveRrMs: Int? = nil,
        onWrist: Bool? = nil,
        historyRecordsSyncedThisSession: Int = 0,
        totalStoredSamples: Int = 0,
        lastHistorySyncAt: Date? = nil,
        lastSampleAt: Date? = nil,
        pairingRefused: Bool = false,
        recentLogs: [String] = []
    ) {
        self.state = state
        self.peripheralId = peripheralId
        self.peripheralName = peripheralName
        self.serialNumber = serialNumber
        self.batteryPercent = batteryPercent
        self.liveHeartRate = liveHeartRate
        self.liveRrMs = liveRrMs
        self.onWrist = onWrist
        self.historyRecordsSyncedThisSession = historyRecordsSyncedThisSession
        self.totalStoredSamples = totalStoredSamples
        self.lastHistorySyncAt = lastHistorySyncAt
        self.lastSampleAt = lastSampleAt
        self.pairingRefused = pairingRefused
        self.recentLogs = recentLogs
    }
}

// MARK: - Long-Term Coach Memory & Sports-Science Telemetry Context

public enum CoachMemoryCategory: String, Codable, Sendable, Equatable, CaseIterable, Identifiable {
    case goal
    case injury
    case preference
    case physiology
    case note

    public var id: String { rawValue }

    public var labelFr: String {
        switch self {
        case .goal: "Objectif"
        case .injury: "Blessure / Douleur"
        case .preference: "Préférence"
        case .physiology: "Physiologie"
        case .note: "Note"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .goal: "target"
        case .injury: "bandage.fill"
        case .preference: "slider.horizontal.3"
        case .physiology: "waveform.path.ecg"
        case .note: "note.text"
        }
    }
}

public struct CoachMemoryItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let category: CoachMemoryCategory
    public let content: String
    public let createdAt: Date

    public init(
        id: String = UUID().uuidString,
        category: CoachMemoryCategory,
        content: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.category = category
        self.content = content
        self.createdAt = createdAt
    }
}

public enum IllnessRiskLevel: String, Codable, Sendable, Equatable {
    case low
    case moderate
    case elevated

    public var labelFr: String {
        switch self {
        case .low: "Faible"
        case .moderate: "Vigilance"
        case .elevated: "Élevé"
        }
    }
}

public struct ZoneDistribution: Codable, Sendable, Equatable {
    public let z1Minutes: Int
    public let z2Minutes: Int
    public let z3Minutes: Int
    public let z4Minutes: Int
    public let z5Minutes: Int
    public let polarizedLowIntensityPct: Double // % time in Z1+Z2 (target ~80%)

    public init(
        z1Minutes: Int,
        z2Minutes: Int,
        z3Minutes: Int,
        z4Minutes: Int,
        z5Minutes: Int,
        polarizedLowIntensityPct: Double
    ) {
        self.z1Minutes = z1Minutes
        self.z2Minutes = z2Minutes
        self.z3Minutes = z3Minutes
        self.z4Minutes = z4Minutes
        self.z5Minutes = z5Minutes
        self.polarizedLowIntensityPct = polarizedLowIntensityPct
    }
}

public struct CoachTelemetryContext: Codable, Sendable, Equatable {
    public let generatedAt: String
    public let selectedDate: String
    public let dataMode: DataMode

    // 1. Autonomic Nervous System (Plews / Buchheit ln(rMSSD) methodology)
    public let recoveryScore: Double?
    public let recoveryZone: RecoveryZone?
    public let hrvRmssdTodayMs: Double?
    public let lnRmssdToday: Double?
    public let lnRmssd7dAvg: Double?
    public let lnRmssd28dBaseline: Double?
    public let hrvZScore: Double?
    public let hrvCV7dPct: Double? // Coefficient of Variation over 7d (< 6-8% stable; rising = maladaptation)
    public let rhrTodayBpm: Double?
    public let rhr28dBaselineBpm: Double?
    public let rhrZScore: Double?

    // 2. Training Load & Adaptation (Gabbett ACWR + Foster Monotony)
    public let strainToday: Double?
    public let strainTargetMin: Double?
    public let strainTargetMax: Double?
    public let acuteLoad7d: Double? // 7-day rolling mean daily strain
    public let chronicLoad28d: Double? // 28-day rolling mean daily strain
    public let acwr: Double? // Acute:Chronic Workload Ratio (0.8–1.3 sweet spot; >1.5 injury/overreaching risk)
    public let monotonyIndex7d: Double? // mean / sd of 7d strain (>2.0 = high monotony risk)
    public let workoutsLast7dCount: Int?
    public let zoneDistribution7d: ZoneDistribution?

    // 3. Sleep & Circadian Architecture
    public let sleepDurationHours: Double?
    public let sleepNeedHours: Double?
    public let sleepDebtHours: Double?
    public let sleepEfficiencyPct: Double?
    public let swsDeepPct: Double? // target 15–22%
    public let remPct: Double? // target 20–25%
    public let sleepConsistencyPct: Double?
    public let circadianMidpointDriftMin: Double? // SD/drift of sleep midpoint over 7d (social jetlag)
    public let disturbancesPerHour: Double?

    // 4. Biometric Illness & Stress Early-Warning
    public let skinTempCelsius: Double?
    public let skinTempDeltaC: Double?
    public let respiratoryRateRpm: Double?
    public let respiratoryRateDeltaRpm: Double?
    public let spo2Pct: Double?
    public let illnessRiskLevel: IllnessRiskLevel?
    public let illnessTriggers: [String]

    // 5. Behavioral Correlations & Long-Term Athlete Memory
    public let topPositiveHabits: [String]
    public let topNegativeHabits: [String]
    public let athleteMemory: [CoachMemoryItem]

    /// What Apple Health adds to the selected day. WHOOP values are never repeated here.
    public let appleHealth: PhoneHealthDay?

    public init(
        generatedAt: String,
        selectedDate: String,
        dataMode: DataMode,
        recoveryScore: Double?,
        recoveryZone: RecoveryZone?,
        hrvRmssdTodayMs: Double?,
        lnRmssdToday: Double?,
        lnRmssd7dAvg: Double?,
        lnRmssd28dBaseline: Double?,
        hrvZScore: Double?,
        hrvCV7dPct: Double?,
        rhrTodayBpm: Double?,
        rhr28dBaselineBpm: Double?,
        rhrZScore: Double?,
        strainToday: Double?,
        strainTargetMin: Double?,
        strainTargetMax: Double?,
        acuteLoad7d: Double?,
        chronicLoad28d: Double?,
        acwr: Double?,
        monotonyIndex7d: Double?,
        workoutsLast7dCount: Int?,
        zoneDistribution7d: ZoneDistribution?,
        sleepDurationHours: Double?,
        sleepNeedHours: Double?,
        sleepDebtHours: Double?,
        sleepEfficiencyPct: Double?,
        swsDeepPct: Double?,
        remPct: Double?,
        sleepConsistencyPct: Double?,
        circadianMidpointDriftMin: Double?,
        disturbancesPerHour: Double?,
        skinTempCelsius: Double?,
        skinTempDeltaC: Double?,
        respiratoryRateRpm: Double?,
        respiratoryRateDeltaRpm: Double?,
        spo2Pct: Double?,
        illnessRiskLevel: IllnessRiskLevel?,
        illnessTriggers: [String],
        topPositiveHabits: [String],
        topNegativeHabits: [String],
        athleteMemory: [CoachMemoryItem],
        appleHealth: PhoneHealthDay? = nil
    ) {
        self.generatedAt = generatedAt
        self.selectedDate = selectedDate
        self.dataMode = dataMode
        self.recoveryScore = recoveryScore
        self.recoveryZone = recoveryZone
        self.hrvRmssdTodayMs = hrvRmssdTodayMs
        self.lnRmssdToday = lnRmssdToday
        self.lnRmssd7dAvg = lnRmssd7dAvg
        self.lnRmssd28dBaseline = lnRmssd28dBaseline
        self.hrvZScore = hrvZScore
        self.hrvCV7dPct = hrvCV7dPct
        self.rhrTodayBpm = rhrTodayBpm
        self.rhr28dBaselineBpm = rhr28dBaselineBpm
        self.rhrZScore = rhrZScore
        self.strainToday = strainToday
        self.strainTargetMin = strainTargetMin
        self.strainTargetMax = strainTargetMax
        self.acuteLoad7d = acuteLoad7d
        self.chronicLoad28d = chronicLoad28d
        self.acwr = acwr
        self.monotonyIndex7d = monotonyIndex7d
        self.workoutsLast7dCount = workoutsLast7dCount
        self.zoneDistribution7d = zoneDistribution7d
        self.sleepDurationHours = sleepDurationHours
        self.sleepNeedHours = sleepNeedHours
        self.sleepDebtHours = sleepDebtHours
        self.sleepEfficiencyPct = sleepEfficiencyPct
        self.swsDeepPct = swsDeepPct
        self.remPct = remPct
        self.sleepConsistencyPct = sleepConsistencyPct
        self.circadianMidpointDriftMin = circadianMidpointDriftMin
        self.disturbancesPerHour = disturbancesPerHour
        self.skinTempCelsius = skinTempCelsius
        self.skinTempDeltaC = skinTempDeltaC
        self.respiratoryRateRpm = respiratoryRateRpm
        self.respiratoryRateDeltaRpm = respiratoryRateDeltaRpm
        self.spo2Pct = spo2Pct
        self.illnessRiskLevel = illnessRiskLevel
        self.illnessTriggers = illnessTriggers
        self.topPositiveHabits = topPositiveHabits
        self.topNegativeHabits = topNegativeHabits
        self.athleteMemory = athleteMemory
        self.appleHealth = appleHealth
    }
}
