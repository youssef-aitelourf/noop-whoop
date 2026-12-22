import NoopCore
import SwiftUI

struct FoodSheet: View {
    enum Mode {
        /// `serving` is the last quantity used, when there is one.
        case add(Food, serving: RecentFood?, meal: Meal, date: String)
        case edit(NutritionEntry)
    }

    let mode: Mode
    /// Called once the food has been saved or changed.
    var onDone: () -> Void = {}

    var body: some View {
        switch mode {
        case .add:
            // Pushed inside the search, which has the navigation.
            FoodForm(mode: mode, onDone: onDone)
        case .edit:
            NavigationStack {
                FoodForm(mode: mode, onDone: onDone)
            }
            .statusToast()
        }
    }
}

// Written out: the @Entry macro warns about closures.
private struct FoodAddedKey: EnvironmentKey {
    static let defaultValue: @MainActor (Meal) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Tells the search which meal a food was added to: it can be changed on the sheet.
    var foodAdded: @MainActor (Meal) -> Void {
        get { self[FoodAddedKey.self] }
        set { self[FoodAddedKey.self] = newValue }
    }
}
