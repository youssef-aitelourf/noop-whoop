import Foundation
import NoopCore
import Observation

/// One sentence and what the server made of it, until its foods are added.
@Observable
@MainActor
final class SentenceProposalModel: Identifiable {
    /// Its identifier is also the one of the meal entry, so that sending again never adds it twice.
    struct Row: Identifiable {
        let id = UUID()
        var item: ProposedFood
        /// Set once saved: the meal picked afterwards is for the foods left.
        var addedMeal: Meal?
        var isAdded: Bool { addedMeal != nil }
    }

    let sentence: String
    let date: String
    /// Told why adding failed.
    @ObservationIgnored var onFailure: (String) -> Void = { _ in }

    private(set) var rows: [Row] = []
    /// Meal of the foods that do not keep their own.
    var meal = Meal.suggested(at: Date())
    /// The server gave different meals: each food keeps its own.
    private(set) var keepsOwnMeals = false
    private(set) var hasProposal = false
    private(set) var isLoading = false
    private(set) var isAdding = false
    private(set) var errorMessage: String?
    /// The sentence could not be understood, but searching the base may still work.
    private(set) var offersSearch = false
    var correction = ""
    private let section: Meal?

    /// `meal` is a suggestion the server can override. `section` is the meal whose + was tapped:
    /// every food goes there unless the user picks another one.
    init(sentence: String, date: String, meal: Meal? = nil, section: Meal? = nil) {
        self.sentence = sentence
        self.date = date
        self.section = section
        if let meal = section ?? meal { self.meal = meal }
    }

    /// Where a search opened from the proposal adds. Without a section, the hour decides.
    var searchMeal: Meal? { section == nil ? nil : meal }

    var found: [Row] { rows.filter { $0.item.food != nil } }
    var pendingCount: Int { found.count { !$0.isAdded } }
    var addedCount: Int { rows.count { $0.isAdded } }
    var isBusy: Bool { isLoading || isAdding }

    /// What "Ajouter" will save.
    var totals: Nutrients {
        rows.filter { !$0.isAdded }.reduce(.zero) { sum, row in
            sum + (row.item.food?.nutrients(grams: row.item.grams) ?? .zero)
        }
    }

    /// False when every food has its own meal: there is nothing left to choose.
    var offersMealChoice: Bool { !keepsOwnMeals || rows.contains { $0.item.meal == nil && !$0.isAdded } }

    func meal(of item: ProposedFood) -> Meal {
        keepsOwnMeals ? item.meal ?? meal : meal
    }

    func meal(of row: Row) -> Meal {
        row.addedMeal ?? meal(of: row.item)
    }

    // MARK: Understanding

    func load(using store: NutritionStore) async {
        await parse(sentence, meal: nil, current: [], using: store)
    }

    func correct(using store: NutritionStore) async {
        let text = correction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let current = rows.map { row in
            var item = row.item
            // A meal picked here replaces the one the server had given.
            if !keepsOwnMeals { item.meal = meal }
            return item
        }
        await parse(text, meal: meal, current: current, using: store)
    }

    private func parse(_ text: String, meal requested: Meal?, current: [ProposedFood], using store: NutritionStore) async {
        guard !isBusy else { return }
        isLoading = true
        errorMessage = nil
        offersSearch = false
        defer { isLoading = false }
        do {
            let proposal = try await store.parse(text, meal: requested, correcting: current)
            apply(proposal)
            correction = ""
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
            switch error as? NoopServerError {
            case .offline, .unauthorized, .invalidAddress: offersSearch = false
            default: offersSearch = true
            }
        }
    }

    private func apply(_ proposal: FoodProposal) {
        let items = proposal.items.map { item in
            // "À 8h, deux œufs": the time is not kept, it only tells the meal.
            var item = item
            if item.meal == nil { item.meal = item.time.flatMap { CoachClock.date(date, $0) }.map { Meal.suggested(at: $0) } }
            return item
        }
        rows = items.map { Row(item: $0) }
        defer { hasProposal = true }
        guard section == nil else { return }
        // After a correction, a new food without a meal joins the meal already chosen.
        let meals = Set(items.map { hasProposal ? $0.meal ?? meal : $0.meal })
        keepsOwnMeals = meals.count > 1
        if meals.count == 1, let given = meals.first ?? nil { meal = given }
    }

    // MARK: Changing

    func remove(_ id: Row.ID) {
        guard !isBusy else { return }
        rows.removeAll { $0.id == id && !$0.isAdded }
    }

    /// The alternative keeps the weight. It keeps the portion too when it has one of the same name.
    func choose(_ food: Food, for id: Row.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        var item = rows[index].item
        let candidates = Self.candidates(of: item)
        if item.grams <= 0 { item.grams = food.defaultServing.portion.grams * food.defaultServing.quantity }
        item.grams = min(max(item.grams, 0.1), 5000)
        let serving = food.servings.first { $0.label == item.portionLabel && $0.grams > 0 } ?? Self.plainServing(of: food)
        let unitGrams = max(serving.grams, 0.1)
        item.portionLabel = String(serving.label.prefix(60))
        item.quantity = min(max(item.grams / unitGrams, 0.01), 10_000)
        item.food = food
        item.alternatives = candidates.filter { $0.id != food.id }
        rows[index].item = item
    }

    /// A weight typed by hand is counted in grams or milliliters and is no longer a guess.
    func setGrams(_ grams: Double, for id: Row.ID) {
        guard grams > 0, let index = rows.firstIndex(where: { $0.id == id }), let food = rows[index].item.food else { return }
        let clampedGrams = min(max(grams, 0.1), 5000)
        let serving = Self.plainServing(of: food)
        let unitGrams = max(serving.grams, 0.1)
        rows[index].item.grams = clampedGrams
        rows[index].item.portionLabel = String(serving.label.prefix(60))
        rows[index].item.quantity = min(max(clampedGrams / unitGrams, 0.01), 10_000)
        rows[index].item.estimated = false
    }

    /// The food shown first, then the others the server found.
    static func candidates(of item: ProposedFood) -> [Food] {
        var seen = Set<String>()
        return ((item.food.map { [$0] } ?? []) + item.alternatives).filter { seen.insert($0.id).inserted }
    }

    private static func plainServing(of food: Food) -> FoodPortion {
        // The last serving is always the food's own unit.
        food.servings[food.servings.count - 1]
    }

    // MARK: Adding

    /// Sends the foods one after the other. True once all of them are saved.
    func add(using store: NutritionStore) async -> Bool {
        guard !isBusy, pendingCount > 0 else { return false }
        isAdding = true
        errorMessage = nil
        offersSearch = false
        defer { isAdding = false }
        let now = Date()
        let moment = min(Self.instant(on: date, at: now), now)
        for row in found where !row.isAdded {
            guard let food = row.item.food else { continue }
            let clampedGrams = min(max(row.item.grams, 0.1), 5000)
            let clampedQty = min(max(row.item.quantity, 0.01), 10_000)
            let draft = EntryDraft(
                id: row.id, date: date, meal: meal(of: row.item), eatenAt: moment,
                foodId: food.id,
                quantity: clampedQty, portionLabel: String(row.item.portionLabel.prefix(60)), grams: clampedGrams
            )
            do {
                let saved = try await store.add(draft)
                // An earlier try whose answer was lost wins on the server: send what changed since.
                var fix = EntryPatch()
                if saved.meal != draft.meal { fix.meal = draft.meal }
                if saved.portionLabel != draft.portionLabel || abs(saved.quantity - draft.quantity) > 0.001
                    || abs(saved.grams - draft.grams) > 0.001 {
                    fix.quantity = draft.quantity
                    fix.portionLabel = draft.portionLabel
                    fix.grams = draft.grams
                }
                if fix != EntryPatch() { try await store.update(saved, with: fix) }
                if let index = rows.firstIndex(where: { $0.id == row.id }) { rows[index].addedMeal = draft.meal }
            } catch is CancellationError {
                return false
            } catch {
                let left = pendingCount == 1
                    ? String(localized: "Il reste 1 aliment à ajouter.")
                    : String(localized: "Il reste \(pendingCount) aliments à ajouter.")
                errorMessage = "\(left) \(error.localizedDescription)"
                onFailure(error.localizedDescription)
                return false
            }
        }
        return true
    }

    /// The day being looked at, at the time it is now.
    private static func instant(on key: String, at now: Date) -> Date {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return now }
        let calendar = Calendar(identifier: .gregorian)
        var components = calendar.dateComponents([.hour, .minute, .second], from: now)
        (components.year, components.month, components.day) = (parts[0], parts[1], parts[2])
        return calendar.date(from: components) ?? now
    }

    var addedMessage: String {
        addedCount == 1
            ? String(localized: "1 aliment ajouté")
            : String(localized: "\(addedCount) aliments ajoutés")
    }
}
