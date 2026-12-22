import Foundation
import NoopCore

extension NutritionEntry {
    /// "30 g", "1 tranche", "1,5 × tranche".
    var quantityText: String {
        let number = quantity.formatted(.number.precision(.fractionLength(0...2)).locale(AppLocale.current))
        if portionLabel == Food.Unit.grams.rawValue || portionLabel == Food.Unit.milliliters.rawValue {
            return "\(number)\u{00A0}\(portionLabel)"
        }
        return quantity == 1 ? "\(number)\u{00A0}\(portionLabel)" : "\(number)\u{00A0}×\u{00A0}\(portionLabel)"
    }
}
