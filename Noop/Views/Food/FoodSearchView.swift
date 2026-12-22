import NoopCore
import SwiftUI

struct FoodSearchView: View {
    /// Meal the food goes to. Without one, the hour decides.
    let meal: Meal?
    let date: String

    var body: some View { Text(verbatim: "") }
}
