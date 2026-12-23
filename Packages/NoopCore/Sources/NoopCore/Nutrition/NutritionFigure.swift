import Foundation

/// How eaten calories and grams are written: one decimal when there is one, "66,2" and "336".
/// Calories burned and goals stay whole numbers and do not use this.
public enum NutritionFigure {
    /// The value as written, so that sums and differences of figures on screen add up. Never "-0".
    public static func tenths(_ value: Double) -> Double {
        let rounded = (value * 10).rounded() / 10
        return rounded == 0 ? 0 : rounded
    }

    public static func text(
        _ value: Double, locale: Locale = AppLanguage.current.locale, grouping: Bool = true
    ) -> String {
        tenths(value).formatted(
            .number.grouping(grouping ? .automatic : .never).precision(.fractionLength(0...1)).locale(locale)
        )
    }
}
