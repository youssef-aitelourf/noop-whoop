import NoopCore
import SwiftUI

/// The macros of the day. Small: the protein. Large: the three, then their averages. Opens the Nutrition page.
struct MacrosCard: View {
    var size = HomeCardSize.large
    /// The averages of the week, under the rows.
    var showsHistory = true

    @Environment(AppState.self) private var appState

    var body: some View {
        let nutrition = appState.nutrition
        let date = appState.selectedDay.date
        let content = HomeCardContent(.macros, size, date, appState)
        let eaten = nutrition.eaten(on: date)
        let averages = showsHistory && content.average != nil ? averages(content) : []
        let tint = eaten == nil && averages.isEmpty ? NoopTheme.Tints.empty : HomeCard.macros.tint
        Button {
            appState.selectedTab = .nutrition
        } label: {
            VStack(alignment: .leading, spacing: size == .small ? NoopTheme.Space.xs : NoopTheme.Space.s) {
                CardHeader(title: HomeCard.macros.title, symbol: HomeCard.macros.symbol, tint: tint)
                if let eaten {
                    if size == .large {
                        MacroRows(totals: eaten, targets: nutrition.shownGoal(on: date)?.targets)
                    } else {
                        protein(content, eaten: eaten)
                    }
                } else {
                    Text(nutrition.emptyDayText)
                        .font(size == .small ? .subheadline : .body)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
                if !averages.isEmpty {
                    Hairline()
                    CardNote(String(localized: "Moyenne sur \(content.averagedDays) jours notés"))
                    MacroChips(grams: averages)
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
        .accessibilityLabel(HomeCard.macros.title)
        .accessibilityValue(spoken(content, eaten: eaten, averages: averages))
        .accessibilityHint("Ouvre la page Nutrition")
        .loadsMeals(on: date, from: nutrition, days: size == .large && showsHistory ? size.days : 1)
    }

    @ViewBuilder
    private func protein(_ content: HomeCardContent, eaten: Nutrients) -> some View {
        HeroFigure(text: NutritionFigure.text(eaten.protein), unit: "g", size: .tile)
        if let goal = content.goal, goal > 0 {
            NotchBar(fraction: eaten.protein / goal, color: Macro.protein.fillColor)
        }
        CardNote(proteinNote(content)).smallNote()
    }

    private func proteinNote(_ content: HomeCardContent) -> String {
        content.goal.map { String(localized: "sur \($0.appFormatted(decimals: 0)) g de protéines") }
            ?? String(localized: "de protéines")
    }

    private func averages(_ content: HomeCardContent) -> [(Macro, Double)] {
        Macro.allCases.compactMap { macro in
            content.part(macro.kind)?.average.map { (macro, ($0 * 10).rounded() / 10) }
        }
    }

    private func spoken(_ content: HomeCardContent, eaten: Nutrients?, averages: [(Macro, Double)]) -> String {
        var parts: [String] = []
        if let eaten {
            if size == .large {
                let targets = appState.nutrition.shownGoal(on: content.date)?.targets
                parts += Macro.allCases.map { macro in
                    let grams = macro.grams(in: eaten)
                    guard let targets else { return "\(macro.title) \(grams.gramsText)" }
                    let target = macro.grams(in: targets).appFormatted(decimals: 0)
                    return "\(macro.title) \(String(localized: "\(NutritionFigure.text(grams)) sur \(target) g"))"
                }
            } else {
                parts.append("\(eaten.protein.gramsText) \(proteinNote(content))")
            }
        } else {
            parts.append(appState.nutrition.spokenEmptyDay)
        }
        if !averages.isEmpty {
            parts.append(String(localized: "Moyenne sur \(content.averagedDays) jours notés"))
            parts += averages.map { "\($0.0.title) \($0.1.gramsText)" }
        }
        return parts.joined(separator: ". ")
    }
}

extension NutritionStore {
    /// What a card says of a day with no meal.
    var emptyDayText: LocalizedStringKey {
        isConnected ? "Rien pour l'instant" : "Note ce que tu manges et suis tes objectifs."
    }

    var spokenEmptyDay: String {
        isConnected
            ? String(localized: "Rien pour l'instant")
            : String(localized: "Note ce que tu manges et suis tes objectifs.")
    }
}

extension View {
    /// The meals of the day may not have been opened yet, nor the totals of the days before.
    func loadsMeals(on date: String, from nutrition: NutritionStore, days: Int = 1) -> some View {
        task(id: "\(date) \(days) \(nutrition.account?.email ?? "")") {
            guard nutrition.isConnected, !nutrition.needsPassword else { return }
            try? await nutrition.loadDay(date)
            if days > 1 { await nutrition.loadTotals(ending: date, count: days) }
        }
    }
}
