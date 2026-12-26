import NoopCore
import SwiftUI

extension Meal {
    var title: String {
        switch self {
        case .breakfast: String(localized: "Petit-déjeuner")
        case .lunch: String(localized: "Déjeuner")
        case .dinner: String(localized: "Dîner")
        case .snack: String(localized: "Snacks")
        }
    }

    var tint: Tint {
        switch self {
        case .breakfast: NoopTheme.Tints.breakfast
        case .lunch: NoopTheme.Tints.lunch
        case .dinner: NoopTheme.Tints.dinner
        case .snack: NoopTheme.Tints.snack
        }
    }

    var symbol: String {
        switch self {
        case .breakfast: "sunrise.fill"
        case .lunch: "sun.max.fill"
        case .dinner: "moon.fill"
        case .snack: "carrot.fill"
        }
    }
}

/// The three macros, always in this order and in these colors.
enum Macro: CaseIterable, Identifiable {
    case protein, netCarbs, fat

    var id: Self { self }

    var title: String {
        switch self {
        case .protein: String(localized: "Protéines")
        case .netCarbs: String(localized: "Glucides nets")
        case .fat: String(localized: "Lipides")
        }
    }

    var color: Color {
        switch self {
        case .protein: NoopTheme.protein
        case .netCarbs: NoopTheme.carbs
        case .fat: NoopTheme.fat
        }
    }

    /// For bars, segments and dots.
    var fillColor: Color { color }

    /// One letter, for `MacroBadge`.
    var letter: String {
        switch self {
        case .protein: String(localized: "P")
        case .netCarbs: String(localized: "G")
        case .fat: String(localized: "L")
        }
    }

    var kcalPerGram: Double { self == .fat ? 9 : 4 }

    func grams(in nutrients: Nutrients) -> Double {
        switch self {
        case .protein: nutrients.protein
        case .netCarbs: nutrients.netCarbs
        case .fat: nutrients.fat
        }
    }

    func grams(in targets: MacroTargets) -> Double {
        switch self {
        case .protein: targets.protein
        case .netCarbs: targets.netCarbs
        case .fat: targets.fat
        }
    }

    func share(in shares: MacroShares) -> Int {
        switch self {
        case .protein: shares.protein
        case .netCarbs: shares.netCarbs
        case .fat: shares.fat
        }
    }
}

extension Double {
    /// Eaten calories: "66,2 kcal", "336 kcal".
    var kcalText: String { "\(NutritionFigure.text(self))\u{00A0}kcal" }

    /// Calories burned and goals: "1 240 kcal".
    var wholeKcalText: String { "\(appFormatted(decimals: 0))\u{00A0}kcal" }

    /// "7,5 g", without a useless zero: "30 g".
    var gramsText: String { "\(NutritionFigure.text(self))\u{00A0}g" }
}

extension FoodOrigin {
    var title: String {
        switch self {
        case .ciqual: String(localized: "Ciqual (Anses)")
        case .off: String(localized: "Open Food Facts")
        case .custom: String(localized: "Ajouté par toi")
        }
    }
}
