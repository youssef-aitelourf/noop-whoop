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
    public let hrvRmssdMilli: Double
    public let spo2Percentage: Double?
    public let skinTempCelsius: Double?

    enum CodingKeys: String, CodingKey {
        case userCalibrating = "user_calibrating"
        case recoveryScore = "recovery_score"
        case restingHeartRate = "resting_heart_rate"
        case hrvRmssdMilli = "hrv_rmssd_milli"
        case spo2Percentage = "spo2_percentage"
        case skinTempCelsius = "skin_temp_celsius"
    }

    public init(
        userCalibrating: Bool,
        recoveryScore: Double,
        restingHeartRate: Double,
        hrvRmssdMilli: Double,
        spo2Percentage: Double?,
        skinTempCelsius: Double?
    ) {
        self.userCalibrating = userCalibrating
        self.recoveryScore = recoveryScore
        self.restingHeartRate = restingHeartRate
        self.hrvRmssdMilli = hrvRmssdMilli
        self.spo2Percentage = spo2Percentage
        self.skinTempCelsius = skinTempCelsius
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

public struct WhoopSleepScore: Codable, Sendable, Equatable {
    public let stageSummary: WhoopSleepStageSummary
    public let sleepNeeded: WhoopSleepNeeded
    public let respiratoryRate: Double
    public let sleepPerformancePercentage: Double
    public let sleepConsistencyPercentage: Double?
    public let sleepEfficiencyPercentage: Double

    enum CodingKeys: String, CodingKey {
        case stageSummary = "stage_summary"
        case sleepNeeded = "sleep_needed"
        case respiratoryRate = "respiratory_rate"
        case sleepPerformancePercentage = "sleep_performance_percentage"
        case sleepConsistencyPercentage = "sleep_consistency_percentage"
        case sleepEfficiencyPercentage = "sleep_efficiency_percentage"
    }

    public init(
        stageSummary: WhoopSleepStageSummary,
        sleepNeeded: WhoopSleepNeeded,
        respiratoryRate: Double,
        sleepPerformancePercentage: Double,
        sleepConsistencyPercentage: Double?,
        sleepEfficiencyPercentage: Double
    ) {
        self.stageSummary = stageSummary
        self.sleepNeeded = sleepNeeded
        self.respiratoryRate = respiratoryRate
        self.sleepPerformancePercentage = sleepPerformancePercentage
        self.sleepConsistencyPercentage = sleepConsistencyPercentage
        self.sleepEfficiencyPercentage = sleepEfficiencyPercentage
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
    case synthetic
    case live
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
    case anthropic
    case openai
    case gemini

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: "Auto-détection"
        case .anthropic: "Anthropic (Claude)"
        case .openai: "OpenAI (GPT)"
        case .gemini: "Google Gemini"
        }
    }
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

    public init(
        id: String = UUID().uuidString,
        role: CoachRole,
        content: String,
        timestamp: Date = Date(),
        providerUsed: String? = nil,
        modelUsed: String? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp
        self.providerUsed = providerUsed
        self.modelUsed = modelUsed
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
