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
    public let steps: Int
    /// Optional: sessions saved by older versions do not have it.
    public var exercises: [SessionExercise]?
    /// Optional for the same reason.
    public var note: String?
    /// Optional: true when imported from Apple Health so manual sessions can be added on top of Apple Health energy.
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
}

/// Calories burned in a day, and where the figure comes from.
public enum EnergyBurned: Equatable, Sendable {
    /// Total from the strap or WHOOP, which already includes everything.
    case measured(sport: Double, rest: Double)
    case estimated(resting: Double, steps: Double, sport: Double)

    public var total: Double {
        switch self {
        case .measured(let sport, let rest): sport + rest
        case .estimated(let resting, let steps, let sport): resting + steps + sport
        }
    }

    public var isEstimated: Bool {
        if case .estimated = self { true } else { false }
    }
}

public enum EnergyExpenditure {
    static let kilojoulesPerKilocalorie = 4.184
    static let walkingKcalPerKgPerKm = 0.5
    /// Usual step length as a share of height, when the iPhone gives no distance.
    static let stepLengthPerHeight = 0.414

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

    /// Apple Health's energy counts as measured when it has both parts and covers most of the hours gone by.
    public static func measured(health day: PhoneHealthDay, elapsedHours: Double) -> EnergyBurned? {
        guard let active = day.activeKcal, let resting = day.restingKcal, resting > 0,
              let hours = day.restingHours, hours >= 0.75 * elapsedHours
        else { return nil }
        return .measured(sport: active, rest: resting)
    }

    /// A total below the resting rate means the strap was only worn for part of the day.
    public static func best(measured: EnergyBurned?, estimated: EnergyBurned?) -> EnergyBurned? {
        guard let measured else { return estimated }
        if case .estimated(let resting, _, _)? = estimated, measured.total < resting { return estimated }
        return measured
    }

    /// Picks the best energy figure for a day.
    ///
    /// Priority:
    /// 1. WHOOP strap measurement (already includes all workouts).
    /// 2. Apple Health measurement: when the user also logged manual sessions in Noop (not imported from Apple Health),
    ///    their estimated sport energy is added on top of Apple Health's resting + active energy, minus any walking
    ///    energy already counted during those sessions.
    /// 3. Full local estimate (resting + steps + sessions).
    public static func resolve(
        whoop: EnergyBurned?,
        health: EnergyBurned?,
        estimated: EnergyBurned?,
        sessions: [ManualSession],
        kilograms: Double?,
        heightCm: Double? = nil
    ) -> EnergyBurned? {
        if let whoopBest = best(measured: whoop, estimated: estimated), !whoopBest.isEstimated {
            return whoopBest
        }
        guard let healthBest = best(measured: health, estimated: estimated) else { return estimated }
        guard case .measured(let active, let rest) = healthBest else { return healthBest }
        let manual = sessions.filter { $0.fromAppleHealth != true }
        guard !manual.isEmpty, let kilograms, kilograms > 0 else { return healthBest }

        let extraSport = manual.reduce(0.0) { $0 + kilocalories(of: $1, kilograms: kilograms) }
        guard extraSport > 0 else { return healthBest }

        let sessionSteps = manual.reduce(0) { $0 + max(0, $1.steps) }
        let stepMeters = Double(sessionSteps) * (heightCm ?? 175) / 100 * stepLengthPerHeight
        let sessionWalking = walkingKcalPerKgPerKm * kilograms * stepMeters / 1000
        let adjustedActive = max(0, active - sessionWalking)
        return .estimated(resting: rest, steps: adjustedActive, sport: extraSport)
    }

    public static func estimated(
        profile: BodyProfile, kilograms: Double, date: String, now: Date = Date(),
        steps: Int, meters: Double?, sessions: [ManualSession], timeZone: TimeZone = .current
    ) -> EnergyBurned? {
        guard let years = age(birthDate: profile.birthDate, on: date) else { return nil }
        let daily = restingPerDay(kilograms: kilograms, heightCm: profile.heightCm, age: years, sex: profile.sex)
        let resting = daily * elapsedShare(of: date, now: now, timeZone: timeZone)

        let sessionSteps = min(steps, sessions.reduce(0) { $0 + $1.steps })
        let distance = meters ?? Double(steps) * profile.heightCm / 100 * stepLengthPerHeight
        let walkedShare = steps > 0 ? Double(steps - sessionSteps) / Double(steps) : (sessionSteps == 0 ? 1 : 0)
        let walking = walkingKcalPerKgPerKm * kilograms * distance / 1000 * walkedShare

        return .estimated(
            resting: resting,
            steps: walking,
            sport: sessions.reduce(0) { $0 + kilocalories(of: $1, kilograms: kilograms) }
        )
    }

    /// Energy of a session above rest, which the day already counts.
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
