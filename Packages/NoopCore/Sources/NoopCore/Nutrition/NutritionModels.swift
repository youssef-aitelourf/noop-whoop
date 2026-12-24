import Foundation

public enum Meal: String, Codable, CaseIterable, Identifiable, Sendable {
    case breakfast, lunch, dinner, snack

    public var id: String { rawValue }

    /// Meal offered when the user did not choose one.
    public static func suggested(at date: Date, timeZone: TimeZone = .current) -> Meal {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        switch (parts.hour ?? 0) * 60 + (parts.minute ?? 0) {
        case ..<(11 * 60): return .breakfast
        case ..<(15 * 60): return .lunch
        case ..<(18 * 60 + 30): return .snack
        default: return .dinner
        }
    }
}

public struct Nutrients: Codable, Equatable, Sendable {
    public var kcal: Double
    public var protein: Double
    public var netCarbs: Double
    public var fat: Double
    public var alcohol: Double

    public init(kcal: Double = 0, protein: Double = 0, netCarbs: Double = 0, fat: Double = 0, alcohol: Double = 0) {
        self.kcal = kcal
        self.protein = protein
        self.netCarbs = netCarbs
        self.fat = fat
        self.alcohol = alcohol
    }

    public static let zero = Nutrients()

    public static func + (left: Nutrients, right: Nutrients) -> Nutrients {
        Nutrients(
            kcal: left.kcal + right.kcal,
            protein: left.protein + right.protein,
            netCarbs: left.netCarbs + right.netCarbs,
            fat: left.fat + right.fat,
            alcohol: left.alcohol + right.alcohol
        )
    }

    public func scaled(by factor: Double) -> Nutrients {
        Nutrients(
            kcal: kcal * factor,
            protein: protein * factor,
            netCarbs: netCarbs * factor,
            fat: fat * factor,
            alcohol: alcohol * factor
        )
    }
}

public enum FoodOrigin: String, Codable, Sendable {
    case ciqual, off, custom
}

public struct FoodPortion: Codable, Hashable, Sendable {
    public let label: String
    public let grams: Double

    public init(label: String, grams: Double) {
        self.label = label
        self.grams = grams
    }
}

/// Values are for 100 g, or for 100 ml when `unit` is `.milliliters`.
public struct Food: Codable, Equatable, Identifiable, Sendable {
    public enum Unit: String, Codable, Sendable {
        case grams = "g"
        case milliliters = "ml"
    }

    public let id: String
    public let source: FoodOrigin
    public let name: String
    public let brand: String?
    public let unit: Unit
    public let gramsPerMl: Double
    public let portions: [FoodPortion]
    public let kcal: Double
    public let protein: Double
    public let netCarbs: Double
    public let fat: Double
    public let alcohol: Double

    public init(
        id: String, source: FoodOrigin, name: String, brand: String? = nil, unit: Unit = .grams,
        gramsPerMl: Double = 1, portions: [FoodPortion] = [], per100: Nutrients
    ) {
        self.id = id
        self.source = source
        self.name = name
        self.brand = brand
        self.unit = unit
        self.gramsPerMl = gramsPerMl
        self.portions = portions
        kcal = per100.kcal
        protein = per100.protein
        netCarbs = per100.netCarbs
        fat = per100.fat
        alcohol = per100.alcohol
    }

    public var per100: Nutrients {
        Nutrients(kcal: kcal, protein: protein, netCarbs: netCarbs, fat: fat, alcohol: alcohol)
    }

    public func nutrients(grams: Double) -> Nutrients {
        per100.scaled(by: grams / gramsPerUnit / 100)
    }

    private var gramsPerUnit: Double {
        unit == .milliliters && gramsPerMl > 0 ? gramsPerMl : 1
    }

    /// What the quantity counts: the food's own portions, then its plain unit.
    public var servings: [FoodPortion] {
        portions + [FoodPortion(label: unit.rawValue, grams: gramsPerUnit)]
    }

    /// One portion when the food has some, otherwise 100 g or 100 ml.
    public var defaultServing: (quantity: Double, portion: FoodPortion) {
        portions.first.map { (1, $0) } ?? (100, servings[0])
    }
}

/// A food as it was eaten. It keeps its own values: updating the food base does not change the past.
public struct NutritionEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let date: String
    public let meal: Meal
    /// Only places the food in its day (Apple Health): the time of a meal is neither shown nor asked.
    public let eatenAt: Date
    /// When it was logged. Nil in what an older version kept.
    public var createdAt: Date? = nil
    public let foodId: String
    public let foodName: String
    public let brand: String?
    public let source: FoodOrigin
    public let quantity: Double
    public let portionLabel: String
    public let grams: Double
    public let nutrients: Nutrients
    public let per100: Nutrients
}

public struct EntryDraft: Codable, Equatable, Identifiable, Sendable {
    /// Created on the iPhone, so that sending the same food twice after a cut does not add it twice.
    public let id: UUID
    public var date: String
    public var meal: Meal
    public var eatenAt: Date
    public var foodId: String
    public var quantity: Double
    public var portionLabel: String
    public var grams: Double

    public init(
        id: UUID = UUID(), date: String, meal: Meal, eatenAt: Date, foodId: String,
        quantity: Double, portionLabel: String, grams: Double
    ) {
        self.id = id
        self.date = date
        self.meal = meal
        self.eatenAt = eatenAt
        self.foodId = foodId
        self.quantity = quantity
        self.portionLabel = portionLabel
        self.grams = grams
    }

    /// Puts a deleted food back. It gets a new identifier.
    public init(restoring entry: NutritionEntry) {
        self.init(
            date: entry.date, meal: entry.meal, eatenAt: entry.eatenAt, foodId: entry.foodId,
            quantity: entry.quantity, portionLabel: entry.portionLabel, grams: entry.grams
        )
    }
}

/// Only the values that are set are changed.
public struct EntryPatch: Codable, Equatable, Sendable {
    public var date: String?
    public var meal: Meal?
    public var eatenAt: Date?
    public var quantity: Double?
    public var portionLabel: String?
    public var grams: Double?

    public init(
        date: String? = nil, meal: Meal? = nil, eatenAt: Date? = nil,
        quantity: Double? = nil, portionLabel: String? = nil, grams: Double? = nil
    ) {
        self.date = date
        self.meal = meal
        self.eatenAt = eatenAt
        self.quantity = quantity
        self.portionLabel = portionLabel
        self.grams = grams
    }
}

/// Macros in grams. Calories always follow from them.
public struct MacroTargets: Codable, Equatable, Sendable {
    public var protein: Double
    public var netCarbs: Double
    public var fat: Double

    public init(protein: Double, netCarbs: Double, fat: Double) {
        self.protein = protein
        self.netCarbs = netCarbs
        self.fat = fat
    }

    public static let initial = MacroTargets(protein: 150, netCarbs: 200, fat: 70)

    public var kcal: Double { protein * 4 + netCarbs * 4 + fat * 9 }
}

public struct NutritionGoal: Codable, Equatable, Sendable {
    public let startDate: String
    public let protein: Double
    public let netCarbs: Double
    public let fat: Double
    public let kcal: Double

    public var targets: MacroTargets { MacroTargets(protein: protein, netCarbs: netCarbs, fat: fat) }

    /// The latest goal started by that day. Days before the first goal use the first one.
    public static func applying(on date: String, from goals: [NutritionGoal]) -> NutritionGoal? {
        let sorted = goals.sorted { $0.startDate < $1.startDate }
        return sorted.last { $0.startDate <= date } ?? sorted.first
    }
}

public struct BodyProfile: Codable, Equatable, Sendable {
    public enum Sex: String, Codable, CaseIterable, Identifiable, Sendable {
        case male, female, unspecified

        public var id: String { rawValue }
    }

    public var birthDate: String
    public var heightCm: Double
    public var sex: Sex

    public init(birthDate: String, heightCm: Double, sex: Sex) {
        self.birthDate = birthDate
        self.heightCm = heightCm
        self.sex = sex
    }
}

public struct NutritionDay: Codable, Equatable, Sendable {
    public let date: String
    public let entries: [NutritionEntry]
    public let totals: Nutrients
    public let goal: NutritionGoal?

    public init(date: String, entries: [NutritionEntry] = [], goal: NutritionGoal? = nil) {
        self.date = date
        self.entries = entries.sorted { ($0.createdAt ?? $0.eatenAt) < ($1.createdAt ?? $1.eatenAt) }
        self.goal = goal
        totals = entries.reduce(.zero) { $0 + $1.nutrients }
    }

    public func entries(of meal: Meal) -> [NutritionEntry] {
        entries.filter { $0.meal == meal }
    }

    /// The day once this entry has been added, changed, or moved to another day.
    public func replacing(_ entry: NutritionEntry) -> NutritionDay {
        guard entry.date == date else { return removing(entry.id) }
        // A changed entry keeps its place among those logged at the same time.
        var changed = entries
        if let index = changed.firstIndex(where: { $0.id == entry.id }) {
            changed[index] = entry
        } else {
            changed.append(entry)
        }
        return NutritionDay(date: date, entries: changed, goal: goal)
    }

    public func removing(_ id: UUID) -> NutritionDay {
        NutritionDay(date: date, entries: entries.filter { $0.id != id }, goal: goal)
    }
}

public struct NutritionDayTotals: Codable, Equatable, Sendable {
    public let date: String
    public let totals: Nutrients
    public let goal: NutritionGoal?
    public let entryCount: Int

    public init(date: String, totals: Nutrients, goal: NutritionGoal?, entryCount: Int) {
        self.date = date
        self.totals = totals
        self.goal = goal
        self.entryCount = entryCount
    }
}

public struct RecentFood: Codable, Equatable, Identifiable, Sendable {
    public var id: String { food.id }
    public let food: Food
    public let quantity: Double
    public let portionLabel: String
    public let grams: Double
}

/// A product added by hand. Values are for 100 g, or for 100 ml when `unit` is `.milliliters`.
public struct CustomFoodDraft: Codable, Equatable, Sendable {
    /// Created on the iPhone: sending the same product again replaces it.
    public let id: UUID
    public var name: String
    public var brand: String?
    public var unit: Food.Unit
    public var kcal: Double
    public var protein: Double
    public var netCarbs: Double
    public var fat: Double
    public var alcohol: Double
    public var portionLabel: String?
    public var portionGrams: Double?
    public var barcode: String?

    public init(
        id: UUID = UUID(), name: String, brand: String? = nil, unit: Food.Unit = .grams, per100: Nutrients,
        portion: FoodPortion? = nil, barcode: String? = nil
    ) {
        self.id = id
        self.name = name
        self.brand = brand
        self.unit = unit
        kcal = per100.kcal
        protein = per100.protein
        netCarbs = per100.netCarbs
        fat = per100.fat
        alcohol = per100.alcohol
        portionLabel = portion?.label
        portionGrams = portion?.grams
        self.barcode = barcode
    }
}

// MARK: - Sentence entry

/// One food understood from a sentence. `food` is nil when the base has nothing that fits.
public struct ProposedFood: Codable, Equatable, Sendable {
    public var query: String
    public var food: Food?
    public var quantity: Double
    public var portionLabel: String
    public var grams: Double
    /// The weight was not said: the model guessed it.
    public var estimated: Bool
    public var meal: Meal?
    public var alternatives: [Food]
    /// "HH:MM" when the sentence said it.
    public var time: String?

    public init(
        query: String, food: Food?, quantity: Double, portionLabel: String, grams: Double,
        estimated: Bool, meal: Meal?, alternatives: [Food], time: String? = nil
    ) {
        self.query = query
        self.food = food
        self.quantity = quantity
        self.portionLabel = portionLabel
        self.grams = grams
        self.estimated = estimated
        self.meal = meal
        self.alternatives = alternatives
        self.time = time
    }
}

public struct FoodProposal: Codable, Equatable, Sendable {
    public var items: [ProposedFood]

    public init(items: [ProposedFood]) {
        self.items = items
    }
}

/// What the server needs to correct a proposal already on screen.
public struct ProposalContext: Codable, Equatable, Sendable {
    public let query: String
    public let foodId: String?
    public let quantity: Double
    public let portionLabel: String
    public let grams: Double
    public let estimated: Bool
    public let meal: Meal?
    public let time: String?

    public init(_ item: ProposedFood) {
        query = item.query
        foodId = item.food?.id
        quantity = item.quantity
        portionLabel = item.portionLabel
        grams = item.grams
        estimated = item.estimated
        meal = item.meal
        time = item.time
    }
}
