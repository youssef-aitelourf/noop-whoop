import Foundation
import NoopCore

/// The quantity being chosen: what is typed, the portion it counts, and the limits of the server.
struct ServingChoice: Equatable {
    static let maxQuantity = 10_000.0
    static let maxGrams = 5_000.0

    private(set) var options: [FoodPortion]
    private(set) var portion: FoodPortion
    var text: String

    private init(options: [FoodPortion], portion: FoodPortion, quantity: Double) {
        self.options = options
        self.portion = portion
        text = Self.written(quantity)
    }

    /// To add a food: the last serving used, otherwise the food's usual one.
    init(food: Food, last: RecentFood?) {
        guard let last, last.quantity > 0, last.grams > 0 else {
            let usual = food.defaultServing
            self.init(options: food.servings, portion: usual.portion, quantity: usual.quantity)
            return
        }
        // A portion the food no longer has keeps the weight it had then.
        let portion = food.servings.first { $0.label == last.portionLabel }
            ?? FoodPortion(label: last.portionLabel, grams: last.grams / last.quantity)
        self.init(options: food.servings, portion: portion, quantity: last.quantity)
        offer(food.servings)
    }

    /// To change an entry, before its food is loaded: its own portion and grams.
    init(entry: NutritionEntry) {
        let weight = entry.quantity > 0 && entry.grams > 0 ? entry.grams / entry.quantity : 1
        let own = FoodPortion(label: entry.portionLabel, grams: weight)
        let grams = FoodPortion(label: Food.Unit.grams.rawValue, grams: 1)
        self.init(options: own.label == grams.label ? [own] : [own, grams], portion: own, quantity: entry.quantity)
    }

    /// Adds the food's portions. The selected one keeps its weight, so an entry does not change by itself.
    mutating func offer(_ servings: [FoodPortion]) {
        var all = servings.map { $0.label == portion.label ? portion : $0 }
        if !all.contains(portion) { all.insert(portion, at: 0) }
        var seen: Set<String> = []
        options = all.filter { seen.insert($0.label).inserted }
    }

    // MARK: Values

    /// What is typed, French or English decimal mark. Nil when it is not a number.
    private var typed: Double? {
        let digits = text.filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
        guard digits.allSatisfy({ "0123456789.".contains($0) }) else { return nil }
        return Double(digits)
    }

    /// Nil when what is typed cannot be saved.
    var quantity: Double? {
        guard let typed, problem == nil else { return nil }
        return typed
    }

    var grams: Double? { quantity.map { $0 * portion.grams } }

    var problem: String? {
        guard let typed, typed > 0 else { return String(localized: "Indique une quantité plus grande que zéro.") }
        if typed > Self.maxQuantity { return String(localized: "La quantité ne peut pas dépasser 10 000.") }
        if typed * portion.grams > Self.maxGrams { return String(localized: "Pas plus de 5 000 g à la fois.") }
        return nil
    }

    // MARK: Changes

    static func isUnit(_ portion: FoodPortion) -> Bool {
        Food.Unit(rawValue: portion.label) != nil
    }

    private var step: Double { Self.isUnit(portion) ? 10 : 1 }

    /// The value one step down, never below the step.
    private var lower: Double? {
        guard let typed, typed > step else { return nil }
        return max(step, typed - step)
    }

    private var higher: Double? {
        let next = (typed ?? 0) + step
        return next <= Self.maxQuantity && next * portion.grams <= Self.maxGrams ? next : nil
    }

    var canDecrease: Bool { lower != nil }
    var canIncrease: Bool { higher != nil }

    mutating func decrease() {
        if let lower { text = Self.written(lower) }
    }

    mutating func increase() {
        if let higher { text = Self.written(higher) }
    }

    /// Toward g or ml, the same weight. From g or ml to a portion, one. Between portions, the same number.
    mutating func select(_ label: String) {
        guard label != portion.label, let next = options.first(where: { $0.label == label }), next.grams > 0
        else { return }
        if Self.isUnit(next) {
            text = Self.written(grams.map { ($0 / next.grams * 10).rounded() / 10 } ?? 100)
        } else if Self.isUnit(portion) || quantity == nil {
            text = Self.written(1)
        }
        portion = next
    }

    // MARK: Text

    private static func written(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...3)).locale(AppLocale.current))
    }

    /// "g", or "tranche (40 g)".
    static func name(of portion: FoodPortion) -> String {
        isUnit(portion) ? portion.label : "\(portion.label) (\(portion.grams.gramsText))"
    }

    /// "100 g", "1 tranche, 40 g" or "2 × tranche, 80 g".
    var summary: String {
        let quantity = typed ?? 0
        let number = quantity.formatted(.number.precision(.fractionLength(0...1)).locale(AppLocale.current))
        if Self.isUnit(portion) { return "\(number)\u{00A0}\(portion.label)" }
        // The label cannot be put in the plural, hence the multiplication sign.
        let counted = quantity == 1 ? "1 \(portion.label)" : "\(number) × \(portion.label)"
        return "\(counted), \((quantity * portion.grams).gramsText)"
    }
}
