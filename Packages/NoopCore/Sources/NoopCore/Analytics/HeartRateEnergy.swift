import Foundation

/// What the strap's scores need to know about the person.
public struct StrapBody: Equatable, Sendable {
    public var profile: BodyProfile?
    public var kilograms: Double?
    /// Entered by the user. Nil: estimated with the age.
    public var maxHeartRate: Int?

    public init(profile: BodyProfile? = nil, kilograms: Double? = nil, maxHeartRate: Int? = nil) {
        self.profile = profile
        self.kilograms = kilograms
        self.maxHeartRate = maxHeartRate
    }
}

public enum MaxHeartRate {
    public static let validRange = 120...230
    /// Without an age: that of a 25 year old.
    static let withoutAge = 191

    /// 208 - 0.7 x age (Tanaka, Monahan and Seals, 2001). Real ones differ by about 10 beats.
    public static func estimated(age: Int) -> Int {
        Int((208 - 0.7 * Double(age)).rounded())
    }

    public static func value(for body: StrapBody, on date: String) -> Int {
        if let entered = body.maxHeartRate, validRange.contains(entered) { return entered }
        guard let birthDate = body.profile?.birthDate, let age = EnergyExpenditure.age(birthDate: birthDate, on: date) else {
            return withoutAge
        }
        return estimated(age: age)
    }
}

/// Energy burned at a heart rate, for this weight, height, age and sex.
public struct HeartRateEnergy: Equatable, Sendable {
    let kilograms: Double
    let age: Int
    let sex: BodyProfile.Sex
    let maxHeartRate: Int
    /// Rest and daily life, as in the estimate without a strap.
    let baseKilojoulesPerMinute: Double

    /// Below the first share of the maximum the heart rate says nothing of the effort. Above the second,
    /// the published formula applies. In between, one leads to the other.
    static let effort = 0.45...0.60

    /// Nil without a weight or a profile: there are no calories then.
    public init?(body: StrapBody, on date: String) {
        guard let profile = body.profile, let kilograms = body.kilograms, WeightLog.validRange.contains(kilograms),
              let age = EnergyExpenditure.age(birthDate: profile.birthDate, on: date)
        else { return nil }
        self.kilograms = kilograms
        self.age = age
        sex = profile.sex
        maxHeartRate = MaxHeartRate.value(for: body, on: date)
        let resting = EnergyExpenditure.restingPerDay(
            kilograms: kilograms, heightCm: profile.heightCm, age: age, sex: profile.sex
        )
        // Always the seated share: the heart rate already shows part of the effort of a standing
        // or physical day, which would otherwise be counted twice.
        baseKilojoulesPerMinute = resting * (1 + DayActivity.seated.share)
            * EnergyExpenditure.kilojoulesPerKilocalorie / (24 * 60)
    }

    public func kilojoulesPerMinute(heartRate: Int) -> Double {
        let share = Double(heartRate) / Double(maxHeartRate)
        guard share > Self.effort.lowerBound else { return baseKilojoulesPerMinute }
        let exercise = max(baseKilojoulesPerMinute, exerciseKilojoulesPerMinute(heartRate: Double(heartRate)))
        guard share < Self.effort.upperBound else { return exercise }
        let progress = (share - Self.effort.lowerBound) / (Self.effort.upperBound - Self.effort.lowerBound)
        return baseKilojoulesPerMinute + (exercise - baseKilojoulesPerMinute) * progress
    }

    /// Keytel et al., J Sports Sci 2005, the equations without VO2max.
    private func exerciseKilojoulesPerMinute(heartRate: Double) -> Double {
        let male = -55.0969 + 0.6309 * heartRate + 0.1988 * kilograms + 0.2017 * Double(age)
        let female = -20.4022 + 0.4472 * heartRate - 0.1263 * kilograms + 0.074 * Double(age)
        switch sex {
        case .male: return male
        case .female: return female
        case .unspecified: return (male + female) / 2
        }
    }
}
