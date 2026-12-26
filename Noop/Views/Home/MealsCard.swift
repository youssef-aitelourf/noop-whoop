import NoopCore
import SwiftUI

/// What was eaten on the day and what is left. Opens the Nutrition page, which keeps its own day.
struct MealsCard: View {
    var size = HomeCardSize.small
    /// The calories of the week, under the macros.
    var showsHistory = true

    @Environment(AppState.self) private var appState

    private var nutrition: NutritionStore { appState.nutrition }

    var body: some View {
        let date = appState.selectedDay.date
        let content = HomeCardContent(.meals, size, date, appState)
        let eaten = nutrition.eaten(on: date)
        let showsWeek = size == .large && showsHistory && content.hasDays
        let average = showsWeek ? content.averageText(\.wholeKcalText) : nil
        let tint = eaten == nil && !showsWeek ? NoopTheme.Tints.empty : HomeCard.meals.tint
        Button {
            appState.selectedTab = .nutrition
        } label: {
            VStack(alignment: .leading, spacing: size == .small ? NoopTheme.Space.xs : NoopTheme.Space.s) {
                CardHeader(title: HomeCard.meals.title, symbol: HomeCard.meals.symbol, tint: tint)
                if let eaten {
                    figures(eaten, goal: content.goal)
                } else {
                    Text(nutrition.emptyDayText)
                        .font(size == .small ? .subheadline : .body)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
                if showsWeek {
                    DayBars(days: content.days, selected: date, color: HomeCard.meals.tint.ink)
                }
                if let average {
                    CardNote(average)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, NoopTheme.Space.m)
            .padding(.vertical, size == .small ? NoopTheme.Space.s : NoopTheme.Space.m)
            .noopTintedCard(tint, padding: 0)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(HomeCard.meals.title)
        .accessibilityValue(spoken(content, eaten: eaten, showsWeek: showsWeek, average: average))
        .accessibilityHint("Ouvre la page Nutrition")
        .loadsMeals(on: date, from: nutrition, days: size == .large && showsHistory ? size.days : 1)
    }

    @ViewBuilder
    private func figures(_ totals: Nutrients, goal: Double?) -> some View {
        HeroFigure(text: NutritionFigure.text(totals.kcal), unit: "kcal", size: .tile)
        if size == .small, let goal, goal > 0 {
            NotchBar(fraction: totals.kcal / goal, color: HomeCard.meals.tint.ink)
        }
        if let left = leftText(totals, goal: goal) {
            if size == .small { CardNote(left).smallNote() } else { CardNote(left) }
        }
        if size == .large {
            MacroChips(grams: Macro.allCases.map { ($0, $0.grams(in: totals)) })
        }
    }

    private func leftText(_ totals: Nutrients, goal: Double?) -> String? {
        guard let goal else { return nil }
        // From the figures as written, so that eaten and left add up to the goal.
        let left = NutritionFigure.tenths(goal.rounded() - NutritionFigure.tenths(totals.kcal))
        return left < 0
            ? String(localized: "\(NutritionFigure.text(-left)) kcal au-dessus")
            : String(localized: "\(NutritionFigure.text(left)) kcal restantes")
    }

    private func spoken(_ content: HomeCardContent, eaten: Nutrients?, showsWeek: Bool, average: String?) -> String {
        var parts: [String?] = []
        if let eaten {
            parts.append(eaten.kcal.kcalText)
            parts.append(leftText(eaten, goal: content.goal))
            if size == .large {
                parts += Macro.allCases.map { "\($0.title) \($0.grams(in: eaten).gramsText)" }
            }
        } else {
            parts.append(nutrition.spokenEmptyDay)
        }
        if showsWeek { parts.append(content.spokenDays(\.wholeKcalText)) }
        parts.append(average)
        return parts.compactMap { $0 }.joined(separator: ". ")
    }
}

/// The grams of macros after their letters: side by side on a full row, one under the other on half of one.
struct MacroChips: View {
    let grams: [(Macro, Double)]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ViewThatFits(in: .horizontal) {
            chips(AnyLayout(HStackLayout(spacing: NoopTheme.Space.s)))
            chips(AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs)))
        }
    }

    private func chips(_ layout: AnyLayout) -> some View {
        layout {
            ForEach(grams, id: \.0) { macro, value in
                HStack(spacing: NoopTheme.Space.xxs) {
                    MacroBadge(macro)
                    Text(verbatim: value.gramsText)
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(NoopTheme.textPrimary)
                        .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
                }
            }
        }
    }
}
