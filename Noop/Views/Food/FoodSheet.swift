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

    var body: some View { Text(verbatim: "") }
}
