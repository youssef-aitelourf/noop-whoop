import NoopCore
import SwiftUI

/// One meal of the day: the row opens its list, the separate "+" adds a food to it.
struct MealRow: View {
    let meal: Meal
    let date: String
    let entries: [NutritionEntry]
    let canAdd: Bool

    @State private var showSearch = false

    var body: some View {
        HStack(spacing: NoopTheme.Space.xs) {
            NavigationLink {
                MealView(meal: meal, date: date)
            } label: {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    Text(meal.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(NoopTheme.textPrimary)
                    Text(verbatim: summary)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(NoopTheme.textSecondary)
                        .contentTransition(.numericText())
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.vertical, NoopTheme.Space.s)
            }
            .buttonStyle(.pressable)

            if canAdd {
                Button {
                    showSearch = true
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.noopIcon)
                .accessibilityLabel("Ajouter un aliment, \(meal.title)")
            }
        }
        .padding(.leading, NoopTheme.Space.m)
        .padding(.trailing, NoopTheme.Space.s)
        .sheet(isPresented: $showSearch) {
            FoodSearchView(meal: meal, date: date)
                .statusToast()
        }
    }

    private var summary: String {
        guard !entries.isEmpty else { return String(localized: "Rien pour l'instant") }
        let kcal = entries.reduce(0) { $0 + $1.nutrients.kcal }.kcalText
        return entries.count == 1
            ? String(localized: "\(kcal), 1 aliment")
            : String(localized: "\(kcal), \(entries.count) aliments")
    }
}
