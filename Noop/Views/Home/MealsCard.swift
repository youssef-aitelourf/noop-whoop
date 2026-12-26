import NoopCore
import SwiftUI

/// What was eaten on the day and what is left. Opens the Nutrition page, which keeps its own day.
struct MealsCard: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var nutrition: NutritionStore { appState.nutrition }

    var body: some View {
        let date = appState.selectedDay.date
        let day = nutrition.days[date]
        let eaten = day.flatMap { $0.entries.isEmpty ? nil : $0.totals }
        let tint = eaten == nil ? NoopTheme.Tints.empty : NoopTheme.Tints.breakfast
        Button {
            appState.selectedTab = .nutrition
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                CardHeader(title: String(localized: "Repas (carte)", defaultValue: "Repas"), symbol: "fork.knife", tint: tint)
                if let eaten {
                    figures(eaten, goal: (nutrition.goal(on: date) ?? day?.goal)?.kcal)
                } else {
                    Text(emptyText)
                        .font(.body)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .noopTintedCard(tint)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Ouvre la page Nutrition")
        // The meals of the day may not have been opened yet.
        .task(id: "\(date) \(nutrition.account?.email ?? "")") {
            guard nutrition.isConnected, !nutrition.needsPassword else { return }
            try? await nutrition.loadDay(date)
        }
    }

    private var emptyText: LocalizedStringKey {
        nutrition.isConnected ? "Rien pour l'instant" : "Note ce que tu manges et suis tes objectifs."
    }

    @ViewBuilder
    private func figures(_ totals: Nutrients, goal: Double?) -> some View {
        HeroFigure(text: NutritionFigure.text(totals.kcal), unit: "kcal", size: .tile)
        if let goal {
            // From the figures as written, so that eaten and left add up to the goal.
            let left = NutritionFigure.tenths(goal.rounded() - NutritionFigure.tenths(totals.kcal))
            Text(verbatim: left < 0
                ? String(localized: "\(NutritionFigure.text(-left)) kcal au-dessus")
                : String(localized: "\(NutritionFigure.text(left)) kcal restantes"))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textSecondary)
        }
        // Side by side on a full row, one under the other on half of one.
        let row = HStackLayout(spacing: NoopTheme.Space.s)
        let column = VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs)
        ViewThatFits(in: .horizontal) {
            macros(totals, layout: AnyLayout(row))
            macros(totals, layout: AnyLayout(column))
        }
    }

    private func macros(_ totals: Nutrients, layout: AnyLayout) -> some View {
        layout {
            ForEach(Macro.allCases) { macro in
                HStack(spacing: NoopTheme.Space.xxs) {
                    MacroBadge(macro)
                    Text(verbatim: macro.grams(in: totals).gramsText)
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(NoopTheme.textPrimary)
                        .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(macro.title), \(macro.grams(in: totals).gramsText)"))
            }
        }
    }
}
