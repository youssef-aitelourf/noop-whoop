import Foundation

/// What Apple Health knows about one day. A missing value stays nil: it is never 0 or a default.
public struct PhoneHealthDay: Codable, Equatable, Sendable {
    public var date: String // YYYY-MM-DD, the day of waking for sleep
    public var asleepMinutes: Double?
    public var deepMinutes: Double?
    public var remMinutes: Double?
    public var coreMinutes: Double?
    public var awakeMinutes: Double?
    /// The bounds of the longest sleep. Nil in what an older version kept.
    public var asleepAt: Date?
    public var wokeAt: Date?
    public var restingHeartRate: Double?
    /// SDNN, which is not the RMSSD of WHOOP: the two are never mixed.
    public var hrvSdnn: Double?
    /// Percent, 0...100.
    public var spo2: Double?
    public var respiratoryRate: Double?
    public var wristTemperature: Double?

    public init(
        date: String, asleepMinutes: Double? = nil, deepMinutes: Double? = nil, remMinutes: Double? = nil,
        coreMinutes: Double? = nil, awakeMinutes: Double? = nil, asleepAt: Date? = nil, wokeAt: Date? = nil,
        restingHeartRate: Double? = nil,
        hrvSdnn: Double? = nil, spo2: Double? = nil, respiratoryRate: Double? = nil, wristTemperature: Double? = nil
    ) {
        self.date = date
        self.asleepMinutes = asleepMinutes
        self.deepMinutes = deepMinutes
        self.remMinutes = remMinutes
        self.coreMinutes = coreMinutes
        self.awakeMinutes = awakeMinutes
        self.asleepAt = asleepAt
        self.wokeAt = wokeAt
        self.restingHeartRate = restingHeartRate
        self.hrvSdnn = hrvSdnn
        self.spo2 = spo2
        self.respiratoryRate = respiratoryRate
        self.wristTemperature = wristTemperature
    }

    public var isEmpty: Bool { self == PhoneHealthDay(date: date) }

    /// Only what WHOOP does not give for this day. Nil when nothing is left.
    public func filling(_ whoop: DaySummary?) -> PhoneHealthDay? {
        var rest = self
        if let whoop {
            if whoop.sleep != nil, whoop.sleepDurationMilli > 0 {
                (rest.asleepMinutes, rest.deepMinutes, rest.remMinutes) = (nil, nil, nil)
                (rest.coreMinutes, rest.awakeMinutes) = (nil, nil)
                (rest.asleepAt, rest.wokeAt) = (nil, nil)
            }
            if VitalsReader.value(.rhr, in: whoop) != nil { rest.restingHeartRate = nil }
            if VitalsReader.value(.hrv, in: whoop) != nil { rest.hrvSdnn = nil }
            if VitalsReader.value(.spo2, in: whoop) != nil { rest.spo2 = nil }
            if VitalsReader.value(.respiratory, in: whoop) != nil { rest.respiratoryRate = nil }
            if VitalsReader.value(.skinTemp, in: whoop) != nil { rest.wristTemperature = nil }
        }
        return rest.isEmpty ? nil : rest
    }

    /// After a sync: the days read again replace the old ones, older days are kept for the averages.
    public static func merging(
        _ old: [String: PhoneHealthDay], imported: [String: PhoneHealthDay], from start: String, keepingFrom oldest: String
    ) -> [String: PhoneHealthDay] {
        old.filter { $0.key >= oldest && $0.key < start }.merging(imported) { _, new in new }
    }
}

public enum MissingReason: Equatable, Sendable {
    case needsStrap
    case healthOff
    case notInHealth
    /// WHOOP has not scored it yet or gave nothing.
    case notCalculated
    /// The strap scored the day without enough beats for this value.
    case notMeasured
    /// The WHOOP 4.0 only exposes raw uncalibrated ADC values over BLE (e.g. SpO2).
    case uncalibratedOnStrap

    public var label: String {
        switch self {
        case .needsStrap: coreText("Avec le bracelet")
        case .healthOff: coreText("Apple Santé n'est pas activé")
        case .notInHealth: coreText("Rien dans Apple Santé")
        case .notCalculated: coreText("Pas encore calculé")
        case .notMeasured: coreText("Pas de donnée")
        case .uncalibratedOnStrap:
            AppLanguage.current == .english ? "Uncalibrated on WHOOP 4.0" : "Non calibré sur WHOOP 4.0"
        }
    }
}

public enum VitalsValueSource: Equatable, Sendable {
    case strap, whoopAccount, appleHealth, entered, estimated, example

    public static func hrvTitle(_ source: VitalsValueSource?) -> String {
        source == .appleHealth ? coreText("VFC (SDNN)") : coreText("VFC")
    }
}

/// Which of WHOOP and Apple Health gives a sensor value.
public enum VitalsSources {
    /// WHOOP first. Nil when neither knows, and for the tiles that are not sensor values.
    public static func reading(
        _ tile: VitalsTile, day: DaySummary?, phone: PhoneHealthDay?
    ) -> (value: Double, fromHealth: Bool)? {
        if let value = day.flatMap({ VitalsReader.value(tile, in: $0) }) { return (value, false) }
        let health: Double? = switch tile {
        case .hrv: phone?.hrvSdnn
        case .rhr: phone?.restingHeartRate
        case .spo2: phone?.spo2
        case .respiratory: phone?.respiratoryRate
        case .skinTemp: phone?.wristTemperature
        case .calories, .steps, .weight: nil
        }
        return health.map { ($0, true) }
    }

    /// Heart rate variability and temperature are not measured the same way by the two.
    private static func keepsOneSource(_ tile: VitalsTile) -> Bool {
        tile == .hrv || tile == .skinTemp
    }

    /// The values of `dates`. One source only when the measures differ: the one of the day `shown`,
    /// else WHOOP when it has any.
    public static func series(
        _ tile: VitalsTile, dates: [String], shown: String,
        days: [String: DaySummary], phone: [String: PhoneHealthDay], singleSource: Bool = false
    ) -> [String: Double] {
        var readings: [String: (value: Double, fromHealth: Bool)] = [:]
        for date in dates {
            readings[date] = reading(tile, day: days[date], phone: phone[date])
        }
        if singleSource || keepsOneSource(tile) {
            let fromHealth = reading(tile, day: days[shown], phone: phone[shown])?.fromHealth
                ?? !readings.values.contains { !$0.fromHealth }
            readings = readings.filter { $0.value.fromHealth == fromHealth }
        }
        return readings.mapValues(\.value)
    }

    /// Mean ± standard deviation, from 7 values.
    public static func usualRange(_ values: [Double]) -> ClosedRange<Double>? {
        guard values.count >= 7 else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        let deviation = (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)).squareRoot()
        return (mean - deviation)...(mean + deviation)
    }
}

public enum SleepStage: Int, Sendable {
    /// In the order of precedence when sources overlap.
    case inBed, asleep, awake, core, rem, deep
}

public struct SleepSample: Equatable, Sendable {
    public let stage: SleepStage
    public let start: Date
    public let end: Date

    public init(stage: SleepStage, start: Date, end: Date) {
        self.stage = stage
        self.start = start
        self.end = end
    }
}

/// The sleep of one day of waking, naps included.
public struct SleepNight: Equatable, Sendable {
    public var asleepMinutes: Double = 0
    public var deepMinutes: Double?
    public var remMinutes: Double?
    public var coreMinutes: Double?
    public var awakeMinutes: Double?
    /// The bounds of the longest sleep: a nap does not move them.
    public var asleepAt: Date?
    public var wokeAt: Date?
}

public enum PhoneSleep {
    /// Time slept of each night known, WHOOP first. A night without a measure is absent, never zero.
    public static func minutes(whoop: [DaySummary], phone: [String: PhoneHealthDay]) -> [String: Double] {
        var nights = phone.compactMapValues(\.asleepMinutes)
        for day in whoop where day.sleep != nil && day.sleepDurationMilli > 0 {
            nights[day.date] = Double(day.sleepDurationMilli) / 60_000
        }
        return nights
    }

    /// A longer gap starts another sleep.
    private static let sessionGap: TimeInterval = 2 * 3600

    /// Several sources record the same night: each instant counts once, under its most precise stage.
    public static func days(from samples: [SleepSample], timeZone: TimeZone = .current) -> [String: SleepNight] {
        var sessions: [[SleepSample]] = []
        var sessionEnd = Date.distantPast
        for sample in samples.filter({ $0.end > $0.start }).sorted(by: { $0.start < $1.start }) {
            if sessions.isEmpty || sample.start.timeIntervalSince(sessionEnd) > sessionGap {
                sessions.append([])
            }
            sessions[sessions.count - 1].append(sample)
            sessionEnd = max(sessionEnd, sample.end)
        }

        var nights: [String: SleepNight] = [:]
        for session in sessions {
            // In bed or awake alone is not sleep.
            guard let wake = session.filter({ $0.stage != .inBed && $0.stage != .awake }).map(\.end).max() else { continue }
            var minutes: [SleepStage: Double] = [:]
            let asleepAt = session.filter { $0.stage != .inBed && $0.stage != .awake }.map(\.start).min() ?? wake
            let bounds = Set(session.flatMap { [$0.start, $0.end] }).sorted()
            for (start, end) in zip(bounds, bounds.dropFirst()) {
                let covering = session.filter { $0.start <= start && $0.end >= end }
                guard let stage = covering.map(\.stage).max(by: { $0.rawValue < $1.rawValue }) else { continue }
                minutes[stage, default: 0] += end.timeIntervalSince(start) / 60
            }

            let day = LocalDay.key(for: wake, timeZone: timeZone)
            var night = nights[day] ?? SleepNight()
            night.asleepMinutes += [.asleep, .core, .rem, .deep].reduce(0) { $0 + (minutes[$1] ?? 0) }
            let hasStages = minutes[.core] != nil || minutes[.rem] != nil || minutes[.deep] != nil
            if hasStages {
                night.coreMinutes = (night.coreMinutes ?? 0) + (minutes[.core] ?? 0)
                night.remMinutes = (night.remMinutes ?? 0) + (minutes[.rem] ?? 0)
                night.deepMinutes = (night.deepMinutes ?? 0) + (minutes[.deep] ?? 0)
            }
            if let awake = minutes[.awake] { night.awakeMinutes = (night.awakeMinutes ?? 0) + awake }
            let longest = night.wokeAt?.timeIntervalSince(night.asleepAt ?? wake) ?? 0
            if wake.timeIntervalSince(asleepAt) > longest {
                (night.asleepAt, night.wokeAt) = (asleepAt, wake)
            }
            nights[day] = night
        }
        return nights
    }
}

extension WhoopDataset {
    public var isEmpty: Bool {
        cycles.isEmpty && recoveries.isEmpty && sleeps.isEmpty && workouts.isEmpty
    }

    public func with(source: DataMode, bodyMeasurement: WhoopBodyMeasurement? = nil) -> WhoopDataset {
        WhoopDataset(
            source: source, scenario: scenario, generatedAt: generatedAt, profile: profile,
            bodyMeasurement: bodyMeasurement ?? self.bodyMeasurement,
            cycles: cycles, recoveries: recoveries, sleeps: sleeps, workouts: workouts
        )
    }

    /// My data without any WHOOP measurement.
    public static func noWhoopData(weight: Double? = nil) -> WhoopDataset {
        WhoopDataset(
            source: .phone,
            generatedAt: ISO8601DateFormatter().string(from: Date()),
            profile: WhoopProfile(userId: 0, email: "", firstName: "", lastName: ""),
            bodyMeasurement: WhoopBodyMeasurement(heightMeter: 0, weightKilogram: weight ?? 0, maxHeartRate: 0),
            cycles: [], recoveries: [], sleeps: [], workouts: []
        )
    }

    /// The strap's data, else the account's, else none. Never example data.
    public static func real(strap: WhoopDataset?, account: WhoopDataset?) -> WhoopDataset {
        [strap, account].compactMap { $0 }.first { !$0.isEmpty } ?? noWhoopData()
    }

    /// Scores the strap's samples. Without a weight and a profile there are no calories.
    public static func strap(samples: [BleSensorSample], body: StrapBody, now: Date = Date()) -> WhoopDataset {
        let today = LocalDay.key(for: now)
        let dataset = LocalBiometricScorer.buildDataset(
            from: samples,
            profile: WhoopProfile(userId: 404040, email: "", firstName: "", lastName: ""),
            // The maximum heart rate is what the scoring of the zones assumes, not a measurement.
            bodyMeasurement: WhoopBodyMeasurement(
                heightMeter: 0, weightKilogram: body.kilograms ?? 0, maxHeartRate: MaxHeartRate.value(for: body, on: today)
            ),
            energy: HeartRateEnergy(body: body, on: today),
            referenceDate: now
        )
        return dataset.with(
            source: .bluetooth,
            bodyMeasurement: WhoopBodyMeasurement(heightMeter: 0, weightKilogram: body.kilograms ?? 0, maxHeartRate: 0)
        )
    }
}

/// What the coach is given besides WHOOP, with My data.
public struct CoachPhoneData: Sendable {
    /// Apple Health is read two years back: what the coach is sent must not grow with it.
    static let keptDays = 90

    public var days: [String: PhoneHealthDay]
    public var steps: [String: Int]
    public var weights: [WeightEntry]
    public var sessions: [ManualSession]
    public var stepGoal: Int?

    public init(
        days: [String: PhoneHealthDay] = [:], steps: [String: Int] = [:],
        weights: [WeightEntry] = [], sessions: [ManualSession] = [],
        stepGoal: Int? = nil
    ) {
        self.days = days
        self.steps = steps
        self.weights = weights
        self.sessions = sessions
        self.stepGoal = stepGoal
    }

    /// The last three months only.
    public func recent(today: String) -> CoachPhoneData {
        let oldest = TrendSeries.day(today, adding: 1 - Self.keptDays)
        return CoachPhoneData(
            days: days.filter { $0.key >= oldest },
            steps: steps.filter { $0.key >= oldest },
            weights: weights.filter { $0.date >= oldest },
            sessions: sessions.filter { $0.date >= oldest },
            stepGoal: stepGoal
        )
    }
}
