import Foundation

/// The correction of a food proposal. The change to save is computed from what the screen shows, so
/// that both always agree, and a value put back to its first one gives the proposal back exactly.
public struct CoachFoodDraft: Equatable, Sendable {
    public let entries: [NutritionEntry]
    public let original: CoachFoodChange
    public let initialDay: String
    /// The quantity as first written, for a single food.
    public let initialGramsText: String
    public let timeZone: TimeZone

    public var day: String
    public var meal: Meal?
    public var gramsText: String
    /// Nil while the time is left as proposed: each food then keeps its own.
    public private(set) var pickedTime: String?

    public init(
        entries: [NutritionEntry], change: CoachFoodChange, gramsText: String, timeZone: TimeZone = .current
    ) {
        self.entries = entries
        original = change
        initialDay = change.date ?? entries.first?.date ?? LocalDay.key(for: Date(), timeZone: timeZone)
        initialGramsText = gramsText
        self.timeZone = timeZone
        day = initialDay
        meal = change.meal
        self.gramsText = gramsText
    }

    private func calendar(_ now: Date) -> CoachActionContext {
        CoachActionContext(now: now, timeZone: timeZone)
    }

    /// The time the change would hold. One that is still to come today becomes the current one.
    public func time(now: Date) -> String? {
        let context = calendar(now)
        let time = pickedTime ?? original.time
        // The first day keeps the proposal's own value: without one, each food stays on its day.
        let newDate = day == initialDay ? original.date : day
        // Without a new day or time, nothing moves.
        guard time != nil || entries.contains(where: { newDate != nil && newDate != $0.date }) else { return nil }
        let isFuture = entries.contains { entry in
            context.instant(date: newDate ?? entry.date, time: time ?? context.time(of: entry.eatenAt))
                .map { $0 > now } == true
        }
        return isFuture ? context.time(of: now) : time
    }

    /// What the time picker shows: a moment of the chosen day.
    public func clock(now: Date) -> Date {
        let context = calendar(now)
        let first = entries.first?.eatenAt ?? now
        return context.instant(date: day, time: time(now: now) ?? context.time(of: first)) ?? first
    }

    public mutating func pick(_ date: Date, now: Date) {
        let context = calendar(now)
        let time = context.time(of: date)
        guard time != context.time(of: clock(now: now)) else { return }
        let proposed = original.time ?? entries.first.map { context.time(of: $0.eatenAt) }
        pickedTime = time == proposed ? nil : time
    }

    public var isGramsInvalid: Bool {
        guard entries.count == 1, gramsText != initialGramsText else { return false }
        guard let grams = NumericInput.parse(gramsText) else { return true }
        return !(grams > 0 && grams <= 5000)
    }

    /// Nil while the quantity cannot be saved.
    public func change(now: Date) -> CoachFoodChange? {
        guard !isGramsInvalid else { return nil }
        var change = original
        // The first day keeps the proposal's own value, which may be none.
        if day != initialDay { change.date = day }
        change.time = time(now: now)
        change.meal = meal
        if entries.count == 1, gramsText != initialGramsText {
            change.grams = NumericInput.parse(gramsText)
        }
        return change
    }
}
