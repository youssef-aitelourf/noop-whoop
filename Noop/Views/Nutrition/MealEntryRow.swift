import NoopCore
import SwiftUI

/// One eaten food in the list of a meal.
struct MealEntryRow: View {
    let entry: NutritionEntry
    let isBusy: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var kcal: some View {
        Text(verbatim: entry.nutrients.kcal.kcalText)
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .foregroundStyle(NoopTheme.textPrimary)
            .fixedSize()
    }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                Text(verbatim: entry.foodName)
                    .font(.body)
                    .foregroundStyle(NoopTheme.textPrimary)
                if let brand = entry.brand, !brand.isEmpty {
                    Text(verbatim: brand)
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
                Text(verbatim: entry.quantityText)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isBusy {
                kcal.skeleton()
            } else {
                kcal
            }
        }
        .multilineTextAlignment(.leading)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
