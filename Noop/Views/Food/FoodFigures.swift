import NoopCore
import SwiftUI

/// Calories of the chosen quantity and where they come from.
struct FoodFigures: View {
    /// Nil while the quantity cannot be read.
    let nutrients: Nutrients?
    /// Nil when the food has no energy.
    let shares: MacroShares?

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

            ForEach(Macro.allCases) { macro in
                MacroLine(
                    name: macro.title,
                    color: macro.fillColor,
                    grams: nutrients.map { macro.grams(in: $0) },
                    percent: shares.map { macro.share(in: $0) }
                )
            }
            if let shares, shares.alcohol > 0 {
                MacroLine(
                    name: String(localized: "Alcool"),
                    color: NoopTheme.textSecondary,
                    grams: nutrients?.alcohol,
                    percent: shares.alcohol
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Figures roll with the quantity.
        .contentTransition(.numericText())
        .animation(reduceMotion ? nil : .snappy, value: nutrients?.kcal)
        .noopCard()
    }
}

private struct MacroLine: View {
    let name: String
    let color: Color
    let grams: Double?
    let percent: Int?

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
                .fill(color)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(verbatim: name)
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textPrimary)
        }
    }

    private var values: some View {
        HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s) {
            Text(verbatim: grams?.gramsText ?? "–")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(NoopTheme.textPrimary)
            if let percent {
                Text(verbatim: "\(percent)\u{00A0}%")
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .frame(minWidth: 44, alignment: .trailing)
            }
        }
        .monospacedDigit()
    }
}
