import NoopCore
import SwiftUI

/// The three macros of the day against their goal. Opens the Nutrition page.
struct MacrosCard: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let nutrition = appState.nutrition
        let date = appState.selectedDay.date
        let day = nutrition.days[date]
        let eaten = day.flatMap { $0.entries.isEmpty ? nil : $0.totals }
        let tint = eaten == nil ? NoopTheme.Tints.empty : HomeCard.macros.tint
        Button {
            appState.selectedTab = .nutrition
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                CardHeader(title: HomeCard.macros.title, symbol: HomeCard.macros.symbol, tint: tint)
                if let eaten {
                    MacroRows(totals: eaten, targets: (nutrition.goal(on: date) ?? day?.goal)?.targets)
                } else {
                    Text(nutrition.emptyDayText)
                        .font(.body)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopTintedCard(tint)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Ouvre la page Nutrition")
        .loadsMeals(on: date, from: nutrition)
    }
}

extension NutritionStore {
    /// What a card says of a day with no meal.
    var emptyDayText: LocalizedStringKey {
        isConnected ? "Rien pour l'instant" : "Note ce que tu manges et suis tes objectifs."
    }
}

extension View {
    /// The meals of the day may not have been opened yet.
    func loadsMeals(on date: String, from nutrition: NutritionStore) -> some View {
        task(id: "\(date) \(nutrition.account?.email ?? "")") {
            guard nutrition.isConnected, !nutrition.needsPassword else { return }
            try? await nutrition.loadDay(date)
        }
    }
}
