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
            Text(details)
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

    /// "30 g   P 2,5   G 18   L 0,5". One text, so that it wraps between two figures.
    private var details: AttributedString {
        var text = AttributedString(entry.quantityText)
        for macro in Macro.allCases {
            var letter = AttributedString("   \(macro.letter)\u{00A0}")
            letter.foregroundColor = macro.color
            letter.font = .subheadline.weight(.semibold)
            text += letter + AttributedString(NutritionFigure.text(macro.grams(in: entry.nutrients)))
        }
        // What has no color or font of its own.
        var base = AttributeContainer()
        base.foregroundColor = NoopTheme.textSecondary
        base.font = .subheadline.monospacedDigit()
        text.mergeAttributes(base, mergePolicy: .keepCurrent)
        return text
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
