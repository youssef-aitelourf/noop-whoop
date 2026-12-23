import NoopCore
import SwiftUI

struct MealMenu: View {
    @Binding var meal: Meal

    var body: some View {
        Menu {
            Picker("Repas", selection: $meal) {
                ForEach(Meal.allCases) { meal in
                    Text(verbatim: meal.title).tag(meal)
                }
            }
        } label: {
            FieldMenuLabel(text: meal.title)
        }
        .accessibilityLabel(Text("Repas"))
        .accessibilityValue(Text(verbatim: meal.title))
    }
}
