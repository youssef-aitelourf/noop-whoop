import NoopCore
import SwiftUI

struct MealMenu: View {
    @Binding var meal: Meal

    var body: some View {
        Menu {
            Picker("Repas", selection: $meal) {
                ForEach(Meal.allCases) { meal in
                    Label(meal.title, systemImage: meal.symbol).tag(meal)
                }
            }
        } label: {
            HStack(spacing: NoopTheme.Space.xs) {
                Image(systemName: meal.symbol)
                    .accessibilityHidden(true)
                Text(verbatim: meal.title)
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(meal.tint.ink)
            .noopField(fill: meal.tint.fill)
        }
        .accessibilityLabel(Text("Repas"))
        .accessibilityValue(Text(verbatim: meal.title))
    }
}
