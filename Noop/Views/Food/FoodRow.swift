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
        let kcal = food.nutrients(grams: serving.grams ?? 0).kcal.kcalText
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xs))
            : AnyLayout(HStackLayout(alignment: .top, spacing: NoopTheme.Space.s))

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

            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: NoopTheme.Space.xxs) {
                Text(verbatim: kcal)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .fixedSize()
                Text(verbatim: serving.summary)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
            }
            .monospacedDigit()
            .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 150,
                   alignment: typeSize.isAccessibilitySize ? .leading : .trailing)
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, NoopTheme.Space.s)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
