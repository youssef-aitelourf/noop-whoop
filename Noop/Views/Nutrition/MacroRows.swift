import NoopCore
import SwiftUI

/// The three macros against their goal, one row each.
struct MacroRows: View {
    let totals: Nutrients
    let targets: MacroTargets?
    var spacing = NoopTheme.Space.s

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Macro.allCases) { macro in
                row(macro)
            }
        }
    }

    private func row(_ macro: Macro) -> some View {
        let grams = macro.grams(in: totals)
        let target = targets.map { macro.grams(in: $0) }
        let surplus = target.flatMap { excess(grams, over: $0) }
        let isStacked = dynamicTypeSize >= .xxLarge
        return VStack(alignment: isStacked ? .leading : .trailing, spacing: NoopTheme.Space.xxs) {
            if isStacked {
                HStack(spacing: NoopTheme.Space.xs) {
                    MacroBadge(macro)
                    Text(macro.title)
                        .font(.subheadline)
                }
                Text(figures(grams, of: target))
                bar(macro, grams, of: target)
            } else {
                HStack(spacing: NoopTheme.Space.xs) {
                    MacroBadge(macro)
                    // As wide as the longest of the three, so that the bars line up.
                    ZStack(alignment: .leading) {
                        ForEach(Macro.allCases) { other in
                            Text(other.title).hidden()
                        }
                        Text(macro.title)
                    }
                    .font(.subheadline)
                    .fixedSize()
                    bar(macro, grams, of: target)
                        .padding(.horizontal, NoopTheme.Space.xxs)
                    ZStack(alignment: .trailing) {
                        ForEach(Macro.allCases) { other in
                            Text(figures(other.grams(in: totals), of: targets.map { other.grams(in: $0) }))
                                .hidden()
                        }
                        Text(figures(grams, of: target))
                    }
                    .fixedSize()
                }
            }
            if let surplus {
                Text("\(surplus) g au-dessus")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
        .foregroundStyle(NoopTheme.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(macro.title)
        .accessibilityValue(spoken(grams, of: target, excess: surplus))
    }

    @ViewBuilder
    private func bar(_ macro: Macro, _ grams: Double, of target: Double?) -> some View {
        if let target {
            NotchBar(fraction: fraction(grams, of: target), color: macro.fillColor)
        } else {
            Spacer(minLength: 0)
        }
    }

    /// "80 / 170 g", the eaten part standing out. Eaten only without a goal.
    private func figures(_ grams: Double, of target: Double?) -> AttributedString {
        var eaten = AttributedString(target == nil ? grams.gramsText : NutritionFigure.text(grams))
        eaten.font = .subheadline.weight(.semibold).monospacedDigit()
        guard let target else { return eaten }
        var goal = AttributedString(" / \(rounded(target))\u{00A0}g")
        goal.font = .subheadline.monospacedDigit()
        return eaten + goal
    }

    private func spoken(_ grams: Double, of target: Double?, excess: String?) -> String {
        guard let target else { return grams.gramsText }
        let figures = String(localized: "\(NutritionFigure.text(grams)) sur \(rounded(target)) g")
        guard let excess else { return figures }
        return "\(figures), \(String(localized: "\(excess) g au-dessus"))"
    }

    private func rounded(_ value: Double) -> String {
        value.appFormatted(decimals: 0)
    }

    private func fraction(_ value: Double, of target: Double) -> Double {
        target > 0 ? value / target : (value > 0 ? 1 : 0)
    }

    /// Compared as written, so that the figures on screen always add up.
    private func excess(_ value: Double, over target: Double) -> String? {
        let difference = NutritionFigure.tenths(NutritionFigure.tenths(value) - target.rounded())
        return difference > 0 ? NutritionFigure.text(difference) : nil
    }
}
