import NoopCore
import SwiftUI

/// One eaten food: name and quantity, calories on the right.
struct MealEntryRow: View {
    let entry: NutritionEntry
    let isBusy: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s))
        layout {
            Text(nameAndQuantity)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isBusy {
                calories.skeleton()
            } else {
                calories
            }
        }
        .multilineTextAlignment(.leading)
        .frame(minHeight: 44)
        .padding(.vertical, NoopTheme.Space.xs)
        .background(NoopTheme.background)
        .contentShape(Rectangle())
    }

    /// One text, so that a long name and its quantity wrap together.
    private var nameAndQuantity: AttributedString {
        var name = AttributedString(entry.foodName)
        name.font = .body
        name.foregroundColor = NoopTheme.textPrimary
        var quantity = AttributedString((isStacked ? "\n" : "  ") + entry.quantityText)
        quantity.font = .subheadline.monospacedDigit()
        quantity.foregroundColor = NoopTheme.textSecondary
        return name + quantity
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
