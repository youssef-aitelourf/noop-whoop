import NoopCore
import SwiftUI

struct MealCard: View {
    @Binding var meal: Meal

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: NoopTheme.Space.s) {
                title
                Spacer(minLength: 0)
                MealMenu(meal: $meal)
            }
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                title
                MealMenu(meal: $meal)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    private var title: some View {
        Text("Repas")
            .font(.subheadline)
            .foregroundStyle(NoopTheme.textPrimary)
            .accessibilityHidden(true)
    }
}
