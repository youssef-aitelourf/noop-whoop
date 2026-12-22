import NoopCore
import SwiftUI

/// Calories and macros of the day against the goal, with the calories burned beside them.
struct NutritionSummary: View {
    let totals: Nutrients
    let goal: NutritionGoal?
    let burned: EnergyBurned?
    let date: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    eaten
                    Spacer(minLength: 0)
                    burnedLink(alignment: .trailing)
                }
                VStack(alignment: .leading, spacing: 4) {
                    eaten
                    burnedLink(alignment: .leading)
                }
            }
            if let goal {
                ThinBar(fraction: fraction(totals.kcal, of: goal.kcal), color: NoopTheme.recoveryGreen)
                if let excess = excess(totals.kcal, over: goal.kcal) {
                    remark(String(localized: "\(excess) kcal au-dessus"))
                }
            }
            macros
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var eaten: some View {
        Text(verbatim: eatenText)
            .font(.title2.weight(.semibold).monospacedDigit())
            .foregroundStyle(NoopTheme.textPrimary)
            .frame(minHeight: 44)
    }

    private var eatenText: String {
        guard let goal else { return totals.kcal.kcalText }
        return String(localized: "\(rounded(totals.kcal)) sur \(rounded(goal.kcal)) kcal")
    }

    @ViewBuilder
    private func burnedLink(alignment: HorizontalAlignment) -> some View {
        if let burned {
            NavigationLink {
                EnergyView(date: date)
            } label: {
                VStack(alignment: alignment, spacing: 2) {
                    Text("\(rounded(burned.total)) dépensées")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(NoopTheme.textPrimary)
                    if burned.isEstimated {
                        Text("estimées")
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Ouvre le détail de la dépense")
        }
    }

    private var macros: some View {
        let layout = dynamicTypeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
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
            Text(verbatim: target.map { "\(rounded(grams)) / \(rounded($0))\u{00A0}g" } ?? "\(rounded(grams))\u{00A0}g")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(NoopTheme.textPrimary)
            if let target {
                ThinBar(fraction: fraction(grams, of: target), color: macro.color)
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

    /// Compared once rounded, so that the figures on screen always add up.
    private func excess(_ value: Double, over target: Double) -> String? {
        let difference = value.rounded() - target.rounded()
        return difference > 0 ? rounded(difference) : nil
    }
}
