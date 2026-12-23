import Foundation
import NoopCore

extension CoachAction {
    var isDeletion: Bool {
        switch self {
        case .deleteFoods, .deleteWeight, .deleteSession, .forget: true
        default: false
        }
    }

    /// Foods to note are corrected on the verification screen, deletions cannot be corrected.
    var isEditable: Bool {
        if case .food = self { return false }
        return !isDeletion
    }

    var isFoodToNote: Bool {
        if case .food = self { true } else { false }
    }
}

/// Changes of the coach put into words.
enum CoachWording {
    static func day(_ key: String) -> String { NoopTheme.formatShortDate(key) }

    static func weight(_ kilograms: Double) -> String { "\(kilograms.appFormatted(decimals: 1))\u{00A0}kg" }

    static func grams(_ grams: Double, decimals: Int = 0) -> String {
        "\(grams.appFormatted(decimals: decimals))\u{00A0}g"
    }

    static func food(_ entry: NutritionEntry) -> String {
        "\(entry.foodName), \(entry.quantityText), \(day(entry.date)) \(SessionTime.text(entry.eatenAt)), \(entry.meal.title)"
    }

    static func session(_ session: ManualSession) -> String {
        let sport = WhoopSports.meta(for: session.sportId).localizedName
        return "\(sport), \(day(session.date)) \(SessionTime.text(session.start)), \(SessionTime.duration(session.minutes))"
    }

    static func targets(_ targets: MacroTargets) -> String {
        let protein = targets.protein.appFormatted(decimals: 0)
        let carbs = targets.netCarbs.appFormatted(decimals: 0)
        let fat = targets.fat.appFormatted(decimals: 0)
        return String(localized: "Protéines \(protein) g, glucides nets \(carbs) g, lipides \(fat) g")
    }

    static func habit(_ key: HabitKey, _ value: Bool) -> String {
        "\(key.label) : \(value ? String(localized: "oui") : String(localized: "non"))"
    }

    /// In the order of the journal, not of the dictionary.
    static func habits(_ habits: [HabitKey: Bool]) -> [String] {
        HabitKey.allCases.compactMap { key in habits[key].map { habit(key, $0) } }
    }

    /// "14:50 → 10:00", one line per thing that changes.
    static func changes(_ edit: CoachFoodEdit) -> [(before: String, after: String)] {
        var changes: [(String, String)] = []
        if edit.changesDate { changes.append((day(edit.entry.date), day(edit.date))) }
        if edit.changesTime { changes.append((SessionTime.text(edit.entry.eatenAt), SessionTime.text(edit.eatenAt))) }
        if edit.changesMeal { changes.append((edit.entry.meal.title, edit.meal.title)) }
        if edit.changesGrams {
            let decimals = CoachGrams.decimals(before: edit.entry.grams, after: edit.grams)
            changes.append((grams(edit.entry.grams, decimals: decimals), grams(edit.grams, decimals: decimals)))
        }
        return changes
    }
}
