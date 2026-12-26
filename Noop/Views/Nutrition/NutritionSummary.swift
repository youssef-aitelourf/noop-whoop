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
            MacroRows(totals: totals, targets: targets)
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

    private func rounded(_ value: Double) -> String {
        value.appFormatted(decimals: 0)
    }
}
