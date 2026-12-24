import Foundation

/// The correction of a food proposal. The change to save is computed from what the screen shows, so
/// that both always agree, and a value put back to its first one gives the proposal back exactly.
public struct CoachFoodDraft: Equatable, Sendable {
    public let entries: [NutritionEntry]
    public let original: CoachFoodChange
    public let initialDay: String
    /// The quantity as first written, for a single food.
    public let initialGramsText: String

    public var day: String
    public var meal: Meal?
    public var gramsText: String

    public init(entries: [NutritionEntry], change: CoachFoodChange, gramsText: String) {
        self.entries = entries
        original = change
        initialDay = change.date ?? entries.first?.date ?? LocalDay.today
        initialGramsText = gramsText
        day = initialDay
        meal = change.meal
        self.gramsText = gramsText
    }

    public var isGramsInvalid: Bool {
        guard entries.count == 1, gramsText != initialGramsText else { return false }
        guard let grams = NumericInput.parse(gramsText) else { return true }
        return !(grams > 0 && grams <= 5000)
    }

    /// Nil while the quantity cannot be saved.
    public var change: CoachFoodChange? {
        guard !isGramsInvalid else { return nil }
        var change = original
        // The first day keeps the proposal's own value, which may be none: each food then stays on its day.
        if day != initialDay { change.date = day }
        change.meal = meal
        if entries.count == 1, gramsText != initialGramsText {
            change.grams = NumericInput.parse(gramsText)
        }
        return change
    }
}
