import Foundation
import NoopCore

/// One food of a proposal, as it is and as it would become.
struct CoachFoodEdit: Identifiable {
    let entry: NutritionEntry
    let date: String
    let eatenAt: Date
    let meal: Meal
    let grams: Double
    let quantity: Double
    let portionLabel: String

    var id: UUID { entry.id }

    init(_ entry: NutritionEntry, _ change: CoachFoodChange) {
        self.entry = entry
        let date = change.date ?? entry.date
        self.date = date
        if change.date != nil || change.time != nil {
            eatenAt = CoachClock.date(date, change.time ?? CoachClock.time(entry.eatenAt)) ?? entry.eatenAt
        } else {
            eatenAt = entry.eatenAt
        }
        meal = change.meal ?? entry.meal
        if let grams = change.grams, grams != entry.grams {
            self.grams = grams
            // The portion stays: only how many of them changes. Without a usable one, grams.
            if entry.quantity > 0, entry.grams > 0 {
                quantity = grams * entry.quantity / entry.grams
                portionLabel = entry.portionLabel
            } else {
                quantity = grams
                portionLabel = Food.Unit.grams.rawValue
            }
        } else {
            grams = entry.grams
            quantity = entry.quantity
            portionLabel = entry.portionLabel
        }
    }

    var changesDate: Bool { date != entry.date }
    var changesTime: Bool { CoachClock.time(eatenAt) != CoachClock.time(entry.eatenAt) }
    var changesMeal: Bool { meal != entry.meal }
    var changesGrams: Bool { grams != entry.grams }

    /// Nil when nothing differs.
    var patch: EntryPatch? {
        var patch = EntryPatch()
        if changesDate { patch.date = date }
        if abs(eatenAt.timeIntervalSince(entry.eatenAt)) >= 60 || changesDate { patch.eatenAt = eatenAt }
        if changesMeal { patch.meal = meal }
        if changesGrams {
            patch.quantity = quantity
            patch.portionLabel = portionLabel
            patch.grams = grams
        }
        return patch == EntryPatch() ? nil : patch
    }
}
