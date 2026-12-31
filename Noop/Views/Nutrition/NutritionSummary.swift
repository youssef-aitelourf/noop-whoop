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

    /// The Nutrition page keeps it on screen, so it is shorter there than in a coach message.
    private var isCompact: Bool { title == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? NoopTheme.Space.xs : NoopTheme.Space.s) {
            if let title {
                Text(verbatim: title)
                    .font(.headline)
                    .foregroundStyle(NoopTheme.textPrimary)
                calories
                MacroRows(totals: totals, targets: targets)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    remaining
                    eatenAndBurned
                }
                MacroRows(totals: totals, targets: targets, spacing: NoopTheme.Space.xxs)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentTransition(.numericText())
        .animation(reduceMotion ? nil : .snappy, value: totals.kcal)
        .noopCard(padding: isCompact ? NoopTheme.Space.s : NoopTheme.Space.screen)
    }

    // MARK: Calories

    /// What is left of the goal, or by how much it is passed, in the same calm color.
    private var headline: (value: String, caption: String) { Self.headline(totals, goalKcal: goalKcal) }

    static func headline(_ totals: Nutrients, goalKcal: Double?) -> (value: String, caption: String) {
        guard let goalKcal else { return (NutritionFigure.text(totals.kcal), "kcal") }
        // From the figures as written, so that eaten and left add up to the goal.
        let left = NutritionFigure.tenths(goalKcal.rounded() - NutritionFigure.tenths(totals.kcal))
        return (
            NutritionFigure.text(abs(left)),
            left < 0 ? String(localized: "kcal au-dessus") : String(localized: "kcal restantes")
        )
    }

    @ViewBuilder
    private var remaining: some View {
        let (value, caption) = headline
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 0) {
                HeroFigure(text: value, size: .tile)
                Text(verbatim: caption)
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            .accessibilityElement(children: .combine)
        } else {
            HeroFigure(text: value, unit: caption, size: .tile)
        }
    }

    /// Eaten beside what is left, when both fit.
    @ViewBuilder
    private var calories: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 0) {
                remaining
                eaten
            }
            .accessibilityElement(children: .combine)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s) {
                    remaining.fixedSize()
                    Spacer(minLength: 0)
                    eaten
                }
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    remaining
                    eaten
                }
            }
        }
    }

    private var eatenAndBurned: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s) {
                eaten
                Spacer(minLength: 0)
                burnedLink
            }
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                eaten
                burnedLink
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
            // Room for a finger, without making the card taller.
            let reach = NoopTheme.Space.s
            NavigationLink {
                EnergyView(date: date)
            } label: {
                HStack(spacing: NoopTheme.Space.xxs) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: NoopTheme.Space.xxs) {
                            burnedText(burned)
                            if burned.isEstimated {
                                Text(verbatim: "·").accessibilityHidden(true)
                                Text("estimées")
                            }
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            burnedText(burned)
                            if burned.isEstimated {
                                Text("estimées")
                            }
                        }
                    }
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(NoopTheme.textSecondary)
                .padding(.vertical, reach)
                .frame(minWidth: 44)
                .contentShape(Rectangle())
                .padding(.vertical, -reach)
            }
            .buttonStyle(.pressable)
            .accessibilityHint("Ouvre le détail de la dépense")
        }
    }

    private func burnedText(_ burned: EnergyBurned) -> Text {
        Text("\(rounded(burned.total)) dépensées")
    }

    private func rounded(_ value: Double) -> String {
        value.appFormatted(decimals: 0)
    }
}

/// The summary once it has scrolled away: one line of calories and three small macro bars, on an opaque band
/// under the top bar (sketch croquis-nutrition-36, 31/12/2026). Touching it goes back to the top.
struct NutritionBand: View {
    let totals: Nutrients
    let goal: NutritionGoal?

    var body: some View {
        let (value, caption) = NutritionSummary.headline(totals, goalKcal: goal?.kcal)
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xs) {
                Text(verbatim: value)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(NoopTheme.textPrimary)
                Text(verbatim: caption)
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
                Spacer(minLength: 0)
                if let kcal = goal?.kcal {
                    Text(verbatim: "\(NutritionFigure.text(totals.kcal)) / \(kcal.appFormatted(decimals: 0))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }
            HStack(spacing: NoopTheme.Space.s) {
                ForEach(Macro.allCases) { macro in
                    mini(macro)
                }
            }
        }
        .lineLimit(1)
        .contentTransition(.numericText())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(value) \(caption)"))
        .accessibilityHint("Remonte en haut")
    }

    private func mini(_ macro: Macro) -> some View {
        let grams = macro.grams(in: totals)
        let target = goal.map { macro.grams(in: $0.targets) }
        let figures = target.map { "\(grams.appFormatted(decimals: 0))/\($0.appFormatted(decimals: 0))" }
            ?? grams.gramsText
        return VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "\(macro.letter) \(figures)")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(NoopTheme.textSecondary)
            if let target {
                Capsule()
                    .fill(NoopTheme.track)
                    .overlay(alignment: .leading) {
                        GeometryReader { geometry in
                            Capsule()
                                .fill(macro.fillColor)
                                .frame(width: geometry.size.width * min(1, target > 0 ? grams / target : (grams > 0 ? 1 : 0)))
                        }
                    }
                    .frame(height: 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
