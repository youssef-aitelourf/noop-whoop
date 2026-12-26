import NoopCore
import SwiftUI

/// Calories of the chosen quantity and where they come from.
struct FoodFigures: View {
    /// Nil while the quantity cannot be read.
    let nutrients: Nutrients?
    /// Nil when the food has no energy.
    let shares: MacroShares?
    /// The card takes its tint.
    let meal: Meal

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text(verbatim: nutrients?.kcal.kcalText ?? "–")
                .font(.largeTitle.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(NoopTheme.textPrimary)

            if let shares {
                SegmentBar(segments: Macro.allCases.map { (amount: $0.share(in: shares), color: $0.fillColor) }
                    + [(amount: shares.alcohol, color: NoopTheme.textSecondary)])
            }

            MacroBoxes(nutrients: nutrients, shares: shares)
            if let shares, shares.alcohol > 0 {
                AlcoholLine(grams: nutrients?.alcohol, percent: shares.alcohol)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Figures roll with the quantity.
        .contentTransition(.numericText())
        .animation(reduceMotion ? nil : .snappy, value: nutrients?.kcal)
        .noopTintedCard(meal.tint)
        .animation(reduceMotion ? nil : .snappy, value: meal)
    }
}

/// Alcohol has no box: most foods have none.
private struct AlcoholLine: View {
    let grams: Double?
    let percent: Int

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s) {
                title
                Spacer(minLength: 0)
                values
            }
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                title
                values
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xs) {
            Circle()
                .fill(NoopTheme.textSecondary)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text("Alcool")
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textPrimary)
        }
    }

    private var values: some View {
        HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s) {
            Text(verbatim: grams?.gramsText ?? "–")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(NoopTheme.textPrimary)
            Text(verbatim: "\(percent)\u{00A0}%")
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .monospacedDigit()
    }
}
