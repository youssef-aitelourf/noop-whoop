import NoopCore
import SwiftUI

/// Calories and macros of the day against the goal, with the calories burned beside them.
struct NutritionSummary: View {
    let totals: Nutrients
    let goal: NutritionGoal?
    let burned: EnergyBurned?
    let date: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var figureSize: CGFloat = 48

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: NoopTheme.Space.s) {
                    headline
                    Spacer(minLength: 0)
                    burnedLink(alignment: .trailing)
                }
                VStack(alignment: .leading, spacing: 0) {
                    headline
                    burnedLink(alignment: .leading)
                }
            }
            if let goal {
                ThinBar(fraction: fraction(totals.kcal, of: goal.kcal), color: NoopTheme.recoveryGreen)
            }
            macros
                .padding(.top, NoopTheme.Space.xs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentTransition(.numericText())
        .animation(reduceMotion ? nil : .snappy, value: totals.kcal)
        .noopCard(padding: NoopTheme.Space.screen)
    }

    /// What is left of the goal, or by how much it is passed, in the same calm color.
    private var headline: some View {
        let value: Double
        let caption: String
        if let goal {
            // From the figures as written, so that eaten and left add up to the goal.
            let left = NutritionFigure.tenths(goal.kcal.rounded() - NutritionFigure.tenths(totals.kcal))
            value = abs(left)
            caption = left < 0 ? String(localized: "kcal au-dessus") : String(localized: "kcal restantes")
        } else {
            value = totals.kcal
            caption = "kcal"
        }
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: NutritionFigure.text(value))
                .font(.system(size: figureSize, weight: .semibold))
                .monospacedDigit()
                .tracking(-1)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(NoopTheme.textPrimary)
            Text(verbatim: caption)
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
            eaten
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var eaten: some View {
        if let goal {
            Text("\(NutritionFigure.text(totals.kcal)) sur \(rounded(goal.kcal)) kcal")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(NoopTheme.textSecondary)
        }
    }

    @ViewBuilder
    private func burnedLink(alignment: HorizontalAlignment) -> some View {
        if let burned {
            NavigationLink {
                EnergyView(date: date)
            } label: {
                HStack(spacing: NoopTheme.Space.xxs) {
                    VStack(alignment: alignment, spacing: 0) {
                        Text("\(rounded(burned.total)) dépensées")
                            .font(.subheadline.monospacedDigit())
                        if burned.isEstimated {
                            Text("estimées")
                                .font(.footnote)
                        }
                    }
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(NoopTheme.textSecondary)
                .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.pressable)
            .accessibilityHint("Ouvre le détail de la dépense")
        }
    }

    private var macros: some View {
        let layout = dynamicTypeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.s))
            : AnyLayout(HStackLayout(alignment: .top, spacing: NoopTheme.Space.s))
        return layout {
            ForEach(Macro.allCases) { macro in
                column(macro)
            }
        }
    }

    private func column(_ macro: Macro) -> some View {
        let grams = macro.grams(in: totals)
        let target = goal.map { macro.grams(in: $0.targets) }
        return VStack(alignment: .leading, spacing: 4) {
            Text(macro.title)
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
            Text(verbatim: target.map { "\(NutritionFigure.text(grams)) / \(rounded($0))\u{00A0}g" } ?? grams.gramsText)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(NoopTheme.textPrimary)
            if let target {
                ThinBar(fraction: fraction(grams, of: target), color: macro.fillColor)
                if let excess = excess(grams, over: target) {
                    remark(String(localized: "\(excess) g au-dessus"))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func remark(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.footnote.monospacedDigit())
            .foregroundStyle(NoopTheme.textSecondary)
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
