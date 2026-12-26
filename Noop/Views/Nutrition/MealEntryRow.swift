import NoopCore
import SwiftUI

/// One eaten food: name and calories, then quantity and macros.
struct MealEntryRow: View {
    let entry: NutritionEntry
    let isBusy: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s))
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            layout {
                Text(entry.foodName)
                    .font(.body)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isBusy {
                    calories.skeleton()
                } else {
                    calories
                }
            }
            MacroText(quantity: entry.quantityText, nutrients: entry.nutrients)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
        .frame(minHeight: 44)
        .padding(.horizontal, NoopTheme.Space.m)
        .padding(.vertical, NoopTheme.Space.xs)
        // Opaque: it is also the preview of the context menu.
        .background(entry.meal.tint.fill)
        .contentShape(Rectangle())
    }

    /// The unit is only written when the figure stands on its own line.
    private var calories: some View {
        let kcal = entry.nutrients.kcal
        return Text(verbatim: isStacked ? kcal.kcalText : NutritionFigure.text(kcal))
            .font(.body.monospacedDigit())
            .foregroundStyle(NoopTheme.textPrimary)
            .fixedSize()
    }
}
