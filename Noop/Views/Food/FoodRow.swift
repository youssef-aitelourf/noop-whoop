import NoopCore
import SwiftUI

/// A food in the search lists, with the calories of its usual portion.
struct FoodRow: View {
    let food: Food
    let last: RecentFood?

    @Environment(\.dynamicTypeSize) private var typeSize

    private var serving: ServingChoice { ServingChoice(food: food, last: last) }

    private var origin: String {
        if let brand = food.brand { return brand }
        return food.source == .ciqual ? "Ciqual" : food.source.title
    }

    var body: some View {
        let serving = serving
        let nutrients = food.nutrients(grams: serving.grams ?? 0)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s))

        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            layout {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    Text(verbatim: food.name)
                        .font(.body)
                        .foregroundStyle(NoopTheme.textPrimary)
                    Text(verbatim: origin)
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(verbatim: nutrients.kcal.kcalText)
                    .font(.body.weight(.semibold).monospacedDigit())
                    .foregroundStyle(NoopTheme.textPrimary)
                    .fixedSize()
            }
            MacroText(quantity: serving.summary, nutrients: nutrients)
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, NoopTheme.Space.s)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
