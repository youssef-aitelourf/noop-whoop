import Foundation
import NoopCore

/// What is typed for a product, and what the server accepts.
struct ProductDraft: Equatable {
    var name = ""
    var brand = ""
    var unit = Food.Unit.grams
    var kcal = ""
    var protein = ""
    var netCarbs = ""
    var fat = ""
    var portionName = ""
    var portionGrams = ""

    /// Nothing typed yet: leaving loses nothing.
    var isBlank: Bool { self == ProductDraft(unit: unit) }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedBrand: String { brand.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedPortion: String { portionName.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// French or English decimal mark. Nil when it is not a number.
    private static func number(_ text: String) -> Double? {
        let digits = text.filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
        guard digits.allSatisfy({ "0123456789.".contains($0) }) else { return nil }
        return Double(digits)
    }

    private static func value(_ text: String, upTo limit: Double) -> Double? {
        number(text).flatMap { $0 <= limit ? $0 : nil }
    }

    private var per100: Nutrients? {
        guard let kcal = Self.value(kcal, upTo: 1000),
              let protein = Self.value(protein, upTo: 100),
              let netCarbs = Self.value(netCarbs, upTo: 100),
              let fat = Self.value(fat, upTo: 100)
        else { return nil }
        return Nutrients(kcal: kcal, protein: protein, netCarbs: netCarbs, fat: fat)
    }

    private var portion: FoodPortion? {
        guard !trimmedPortion.isEmpty, let grams = Self.value(portionGrams, upTo: 5000), grams > 0 else { return nil }
        return FoodPortion(label: String(trimmedPortion.prefix(60)), grams: grams)
    }

    private var hasPortionWeight: Bool { !portionGrams.trimmingCharacters(in: .whitespaces).isEmpty }

    /// What is wrong with what is typed. Empty fields are not reported here.
    var problems: [String] {
        var problems: [String] = []
        if !kcal.isEmpty, Self.value(kcal, upTo: 1000) == nil {
            problems.append(String(localized: "Les calories vont de 0 à 1 000."))
        }
        if [protein, netCarbs, fat].contains(where: { !$0.isEmpty && Self.value($0, upTo: 100) == nil }) {
            problems.append(String(localized: "Protéines, glucides et lipides vont de 0 à 100 g."))
        }
        // The server leaves a margin for rounded labels.
        if let per100, per100.protein + per100.netCarbs + per100.fat > 105 {
            problems.append(String(localized: "Les macros dépassent 100 g pour 100 g. Vérifie les valeurs."))
        }
        if trimmedPortion.isEmpty != !hasPortionWeight {
            problems.append(String(localized: "Une portion a besoin d'un nom et d'un poids."))
        } else if hasPortionWeight, portion == nil {
            problems.append(String(localized: "Le poids d'une portion va de 0 à 5 000 g, zéro exclu."))
        }
        return problems
    }

    /// The calories are far from what the macros give.
    var caloriesLookWrong: Bool {
        guard let per100 else { return false }
        let computed = 4 * per100.protein + 4 * per100.netCarbs + 9 * per100.fat
        let gap = abs(per100.kcal - computed)
        return gap > 20 && gap > computed * 0.25
    }

    /// Nil while the product cannot be saved.
    func food(id: UUID, barcode: String?) -> CustomFoodDraft? {
        guard !trimmedName.isEmpty, let per100, problems.isEmpty else { return nil }
        return CustomFoodDraft(
            id: id,
            name: String(trimmedName.prefix(120)),
            brand: trimmedBrand.isEmpty ? nil : String(trimmedBrand.prefix(80)),
            unit: unit,
            per100: per100,
            portion: portion,
            barcode: barcode
        )
    }

    /// Only the values found on the label replace what is typed.
    mutating func fill(from label: NutritionLabel) {
        func written(_ value: Double) -> String {
            value.formatted(.number.grouping(.never).precision(.fractionLength(0...2)).locale(AppLocale.current))
        }
        if let value = label.kcal { kcal = written(value) }
        if let value = label.protein { protein = written(value) }
        if let value = label.netCarbs { netCarbs = written(value) }
        if let value = label.fat { fat = written(value) }
        if let isPer100ml = label.isPer100ml { unit = isPer100ml ? .milliliters : .grams }
    }
}
