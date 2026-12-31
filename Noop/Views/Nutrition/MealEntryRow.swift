import NoopCore
import SwiftUI

/// One eaten food on one line: name, quantity and calories (sketch croquis-nutrition-36). Its macros are in the
/// sheet that opens on touch, and in what VoiceOver says of the row.
struct MealEntryRow: View {
    let entry: NutritionEntry
    let isBusy: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        Group {
            if isStacked {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    name
                    HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s) {
                        quantity
                        calories
                    }
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xs) {
                    name.lineLimit(1)
                    quantity
                    calories
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
        .frame(minHeight: 44)
        .padding(.horizontal, NoopTheme.Space.m)
        // Opaque: it is also the preview of the context menu.
        .background(entry.meal.tint.fill)
        .contentShape(Rectangle())
    }

    private var name: some View {
        Text(entry.foodName)
            .font(NoopTheme.Fonts.rowName)
            .foregroundStyle(NoopTheme.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var quantity: some View {
        Text(verbatim: entry.quantityText)
            .font(NoopTheme.Fonts.note.monospacedDigit())
            .foregroundStyle(NoopTheme.textSecondary)
            .fixedSize()
    }

    /// The unit is only written when the figure stands on its own line.
    @ViewBuilder
    private var calories: some View {
        let kcal = entry.nutrients.kcal
        let text = Text(verbatim: isStacked ? kcal.kcalText : NutritionFigure.text(kcal))
            .font(NoopTheme.Fonts.rowValue.monospacedDigit())
            .foregroundStyle(NoopTheme.textPrimary)
            .frame(minWidth: 36, alignment: .trailing)
            .fixedSize()
        if isBusy { text.skeleton() } else { text }
    }
}
