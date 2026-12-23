import NoopCore
import SwiftUI

/// Calories left in the day, the calories burned, and the macros against the goal.
struct NutritionSummary: View {
    let totals: Nutrients
    private let goalKcal: Double?
    private let targets: MacroTargets?
    let burned: EnergyBurned?
    let date: String
    private var title: String?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(totals: Nutrients, goal: NutritionGoal?, burned: EnergyBurned?, date: String) {
        self.totals = totals
        goalKcal = goal?.kcal
        targets = goal?.targets
        self.burned = burned
        self.date = date
    }

    /// What a coach message keeps of a day: no calories burned, and no goal but the macros.
    init(title: String, totals: Nutrients, targets: MacroTargets?) {
        self.title = title
        self.totals = totals
        goalKcal = targets?.kcal
        self.targets = targets
        burned = nil
        date = ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            if let title {
                Text(verbatim: title)
                    .font(.headline)
                    .foregroundStyle(NoopTheme.textPrimary)
            }
            VStack(alignment: .leading, spacing: 0) {
                calories
                burnedLink
            }
            ForEach(Macro.allCases) { macro in
                row(macro)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentTransition(.numericText())
        .animation(reduceMotion ? nil : .snappy, value: totals.kcal)
        .noopCard(padding: NoopTheme.Space.screen)
    }

    // MARK: Calories

    /// What is left of the goal, or by how much it is passed, in the same calm color.
    private var headline: (value: String, caption: String) {
        guard let goalKcal else { return (NutritionFigure.text(totals.kcal), "kcal") }
        // From the figures as written, so that eaten and left add up to the goal.
        let left = NutritionFigure.tenths(goalKcal.rounded() - NutritionFigure.tenths(totals.kcal))
        return (
            NutritionFigure.text(abs(left)),
            left < 0 ? String(localized: "kcal au-dessus") : String(localized: "kcal restantes")
        )
    }

    @ViewBuilder
    private var calories: some View {
        let (value, caption) = headline
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 0) {
                HeroFigure(text: value, size: .tile)
                Text(verbatim: caption)
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
                eaten
            }
            .accessibilityElement(children: .combine)
        } else {
            let figure = HeroFigure(text: value, unit: caption, size: .tile)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s) {
                    figure.fixedSize()
                    Spacer(minLength: 0)
                    eaten
                }
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    figure
                    eaten
                }
            }
        }
    }

    @ViewBuilder
    private var eaten: some View {
        if let goalKcal {
            let eaten = NutritionFigure.text(totals.kcal)
            Text(verbatim: "\(eaten) / \(rounded(goalKcal))")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(NoopTheme.textSecondary)
                .accessibilityLabel("\(eaten) sur \(rounded(goalKcal)) kcal")
        }
    }

    @ViewBuilder
    private var burnedLink: some View {
        if let burned {
            NavigationLink {
                EnergyView(date: date)
            } label: {
                HStack(spacing: NoopTheme.Space.xxs) {
                    VStack(alignment: .leading, spacing: 0) {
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

    // MARK: Macros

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
