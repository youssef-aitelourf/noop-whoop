import Foundation

/// A workout entered by hand, for days without a strap.
/// One exercise of a session, as the user said it.
public struct SessionExercise: Codable, Equatable, Sendable {
    public var name: String
    public var sets: Int?
    /// In words, since "8-10" or "max" are usual.
    public var reps: String?
    public var kilograms: Double?
    public var note: String?

    public init(name: String, sets: Int? = nil, reps: String? = nil, kilograms: Double? = nil, note: String? = nil) {
        self.name = name
        self.sets = sets
        self.reps = reps
        self.kilograms = kilograms
        self.note = note
    }
}

public struct ManualSession: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let date: String // YYYY-MM-DD
    public let sportId: Int
    public let start: Date
    public let minutes: Int
    /// Steps the iPhone counted during the session: they are not counted a second time.
    public var steps: Int
    /// Optional: sessions saved by older versions do not have it.
    public var exercises: [SessionExercise]?
    /// Optional for the same reason.
    public var note: String?
    /// Optional: true when Apple Health also recorded this workout. Its calories are never read.
    public var fromAppleHealth: Bool?

    public init(
        id: UUID = UUID(), date: String, sportId: Int, start: Date, minutes: Int, steps: Int = 0,
        exercises: [SessionExercise]? = nil, note: String? = nil, fromAppleHealth: Bool? = nil
    ) {
        self.id = id
        self.date = date
        self.sportId = sportId
        self.start = start
        self.minutes = minutes
        self.steps = steps
        self.exercises = exercises
        self.note = note
        self.fromAppleHealth = fromAppleHealth
    }

    /// For an edited copy of `old`.
    public func keepingAppleHealth(of old: ManualSession) -> ManualSession {
        var session = self
        session.fromAppleHealth = old.fromAppleHealth
        return session
    }
}

/// Calories burned in a day, and where the figure comes from.
public enum EnergyBurned: Equatable, Sendable {
    /// Total from the strap or WHOOP, which already includes everything.
    case measured(sport: Double, rest: Double)
    /// `daily`: digestion, standing and everything the steps do not show.
    case estimated(resting: Double, daily: Double, steps: Double, sport: Double)

    public var total: Double {
        switch self {
        case .measured(let sport, let rest): sport + rest
        case .estimated(let resting, let daily, let steps, let sport): resting + daily + steps + sport
        }
    }

    public var isEstimated: Bool {
        if case .estimated = self { true } else { false }
    }
}

/// Charts and their averages only draw days that have something of their own: before any step or session,
/// an estimate would only be the resting part.
public enum CalorieChart {
    public static func firstActivity(steps: [String: Int], sessionDays: some Sequence<String>) -> String? {
        [steps.keys.min(), sessionDays.min()].compactMap { $0 }.min()
    }

    public static func kept(_ energy: EnergyBurned?, on date: String, firstActivity: String?) -> EnergyBurned? {
        if energy?.isEstimated == true, !(firstActivity.map { date >= $0 } ?? false) { return nil }
        return energy
    }
}

/// How the day is spent outside walking and sport.
public enum DayActivity: String, Codable, CaseIterable, Identifiable, Sendable {
    case seated, standing, physical

    public var id: String { rawValue }

    /// Daily life as a share of rest. People who do not walk at all still burn 1.21 times
    /// their resting rate (Black et al., 1996), which is the seated share.
    public var share: Double {
        switch self {
        case .seated: 0.2
        case .standing: 0.3
        case .physical: 0.45
        }
    }
}

public enum EnergyExpenditure {
    static let kilojoulesPerKilocalorie = 4.184
    /// Usual walking speed, in meters per second. The cost of a kilometer hardly changes around it.
    static let walkingSpeed = 1.3
    static let kcalPerLiterOfOxygen = 4.86
    /// Usual step length as a share of height, when the iPhone gives no distance.
    static let stepLengthPerHeight = 0.414
    /// Below this share of the usual step, the distance only covers part of the day's steps.
    static let shortestPlausibleStep = 0.6

    /// Typical intensity of each sport, in multiples of the resting rate (Compendium of Physical Activities).
    static let intensity: [Int: Double] = [
        -1: 5, 0: 9, 1: 7.5, 16: 6.5, 17: 7, 33: 6, 34: 7.3, 39: 7.8, 43: 6, 44: 2.5,
        45: 5, 48: 8, 52: 6, 63: 4.3, 71: 5, 84: 6, 96: 8,
    ]

    /// Sports offered when adding a session. Sauna or meditation burn too little to be worth it.
    public static let sports: [SportMeta] = intensity.keys
        .compactMap { WhoopSports.catalog[$0] }
        .sorted { $0.nameFr.localizedCompare($1.nameFr) == .orderedAscending }

    public static func measured(cycleKilojoules: Double, workoutKilojoules: [Double]) -> EnergyBurned? {
        guard cycleKilojoules > 0 else { return nil }
        let total = cycleKilojoules / kilojoulesPerKilocalorie
        let sport = min(total, workoutKilojoules.reduce(0, +) / kilojoulesPerKilocalorie)
        return .measured(sport: sport, rest: total - sport)
    }

    /// A total below the resting rate means the strap was only worn for part of the day.
    public static func best(measured: EnergyBurned?, estimated: EnergyBurned?) -> EnergyBurned? {
        guard let measured else { return estimated }
        if case .estimated(let resting, _, _, _)? = estimated, measured.total < resting { return estimated }
        return measured
    }

    /// The strap or the account measures the day. Without them Noop computes everything itself:
    /// no calories of Apple Health are ever used, not even those of a workout.
    public static func resolve(whoop: EnergyBurned?, estimated: EnergyBurned?) -> EnergyBurned? {
        best(measured: whoop, estimated: estimated)
    }

    public static func estimated(
        profile: BodyProfile, kilograms: Double, date: String, now: Date = Date(),
        steps: Int, meters: Double?, sessions: [ManualSession], timeZone: TimeZone = .current,
        activity: DayActivity = .seated, correction: Double = 0
    ) -> EnergyBurned? {
        guard kilograms.isFinite, kilograms > 0, profile.heightCm.isFinite, profile.heightCm > 0 else { return nil }
        guard let years = age(birthDate: profile.birthDate, on: date) else { return nil }
        let restingDay = restingPerDay(kilograms: kilograms, heightCm: profile.heightCm, age: years, sex: profile.sex)
        let elapsed = elapsedShare(of: date, now: now, timeZone: timeZone)
        let calculatedRest = restingDay * elapsed
        // The calibration is per day: today only gets the part of it already gone. What daily life
        // cannot absorb comes off rest, or the total would stay above what was measured.
        let daily = calculatedRest * activity.share + correction * elapsed
        let resting = max(0, calculatedRest + min(0, daily))

        let sessionSteps = min(steps, sessions.reduce(0) { $0 + $1.steps })
        let distance = walkedMeters(steps: steps, meters: meters, heightCm: profile.heightCm)
        let walkedShare = steps > 0 ? Double(steps - sessionSteps) / Double(steps) : (sessionSteps == 0 ? 1 : 0)
        let walking = walkingKcalPerKgPerKm(heightCm: profile.heightCm) * kilograms * distance / 1000 * walkedShare

        return .estimated(
            resting: resting,
            daily: max(0, daily),
            steps: walking,
            sport: sessions.reduce(0) { $0 + kilocalories(of: $1, kilograms: kilograms) }
        )
    }

    /// Walking on the flat, above rest: 3.85 + 5.97 x speed² / height, in ml of oxygen per kg and minute
    /// (Ludlow and Weyand, J Appl Physiol 2016). The usual 0.5 kcal per kg and km counts too little.
    static func walkingKcalPerKgPerKm(heightCm: Double) -> Double {
        let oxygenPerMinute = 3.85 + 5.97 * walkingSpeed * walkingSpeed / (heightCm / 100)
        let minutesPerKm = 1000 / walkingSpeed / 60
        return oxygenPerMinute * minutesPerKm / 1000 * kcalPerLiterOfOxygen
    }

    /// The iPhone's distance, or the usual step length when it is missing or covers too few of the steps:
    /// steps and distance can come from different sources.
    static func walkedMeters(steps: Int, meters: Double?, heightCm: Double) -> Double {
        if let meters, covers(meters: meters, steps: steps, heightCm: heightCm) { return meters }
        return Double(steps) * heightCm / 100 * stepLengthPerHeight
    }

    /// False when the distance is too short for the steps.
    public static func covers(meters: Double, steps: Int, heightCm: Double) -> Bool {
        meters >= Double(steps) * heightCm / 100 * stepLengthPerHeight * shortestPlausibleStep
    }

    /// Energy of a session above rest, which the day already counts.
    /// The same for a workout Apple Health recorded: only its sport and duration are used.
    public static func kilocalories(of session: ManualSession, kilograms: Double) -> Double {
        let intensity = intensity[session.sportId] ?? 5
        return max(0, intensity - 1) * kilograms * Double(session.minutes) / 60
    }

    /// Mifflin-St Jeor. Without a stated sex, the average of the two formulas.
    static func restingPerDay(kilograms: Double, heightCm: Double, age: Int, sex: BodyProfile.Sex) -> Double {
        let base = 10 * kilograms + 6.25 * heightCm - 5 * Double(age)
        switch sex {
        case .male: return base + 5
        case .female: return base - 161
        case .unspecified: return base - 78
        }
    }

    public static func age(birthDate: String, on date: String) -> Int? {
        let birth = birthDate.split(separator: "-").compactMap { Int($0) }
        let day = date.split(separator: "-").compactMap { Int($0) }
        guard birth.count == 3, day.count == 3 else { return nil }
        let hadBirthday = (day[1], day[2]) >= (birth[1], birth[2])
        let age = day[0] - birth[0] - (hadBirthday ? 0 : 1)
        return age >= 0 ? age : nil
    }

    /// 1 for a past day, 0 for a future one, and the part already gone for today.
    public static func elapsedShare(of date: String, now: Date, timeZone: TimeZone) -> Double {
        let today = LocalDay.key(for: now, timeZone: timeZone)
        if date != today { return date < today ? 1 : 0 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let day = calendar.dateInterval(of: .day, for: now) else { return 1 }
        return now.timeIntervalSince(day.start) / day.duration
    }
}
