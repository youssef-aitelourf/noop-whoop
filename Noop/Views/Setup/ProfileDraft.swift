import Foundation
import NoopCore

/// The profile while it is being typed. Nothing is filled in until the user chooses it.
struct ProfileDraft: Equatable {
    var birthDate: Date?
    var height = ""
    var sex: BodyProfile.Sex?
    /// Kept on the iPhone, not part of the server's profile.
    var activity = DayActivity.seated

    static let heightRange: ClosedRange<Double> = 100...250

    /// Birth dates are Gregorian whatever calendar the iPhone uses.
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    /// Ages 10 to 120.
    static var birthDates: ClosedRange<Date> {
        let now = Date()
        let oldest = calendar.date(byAdding: DateComponents(year: -121, day: 1), to: now) ?? now
        let youngest = calendar.date(byAdding: .year, value: -10, to: now) ?? now
        return oldest...youngest
    }

    init() {}

    init(_ profile: BodyProfile?) {
        guard let profile else { return }
        let parts = profile.birthDate.split(separator: "-").compactMap { Int($0) }
        if parts.count == 3 {
            birthDate = Self.calendar.date(
                from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)
            )
        }
        height = profile.heightCm.formatted(
            .number.precision(.fractionLength(0...1)).grouping(.never).locale(AppLocale.current)
        )
        sex = profile.sex
    }

    var heightCm: Double? {
        let text = height.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(text), Self.heightRange.contains(value) else { return nil }
        return value
    }

    /// Nil while something is missing or out of range.
    var profile: BodyProfile? {
        guard let birthDate, let heightCm, let sex else { return nil }
        return BodyProfile(birthDate: LocalDay.key(for: birthDate), heightCm: heightCm, sex: sex)
    }
}
