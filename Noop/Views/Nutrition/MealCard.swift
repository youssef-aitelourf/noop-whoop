import NoopCore
import SwiftUI

/// One meal of the day: the card opens its list, the separate "+" adds a food to it.
struct MealCard: View {
    let meal: Meal
    let date: String
    let entries: [NutritionEntry]
    let canAdd: Bool

    @State private var showSearch = false

    var body: some View {
        HStack(spacing: 8) {
            NavigationLink {
                MealView(meal: meal, date: date)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(meal.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(NoopTheme.textPrimary)
                    Text(verbatim: summary)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(NoopTheme.textSecondary)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.leading, 14)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if canAdd {
                Button {
                    showSearch = true
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(NoopTheme.textPrimary)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(NoopTheme.cardElevated, in: Circle())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ajouter un aliment, \(meal.title)")
            }
        }
        .padding(.trailing, 12)
        .background(NoopTheme.card, in: shape)
        .overlay(shape.strokeBorder(NoopTheme.border, lineWidth: 1))
        .sheet(isPresented: $showSearch) {
            FoodSearchView(meal: meal, date: date)
                .statusToast()
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
    }

    private var summary: String {
        guard !entries.isEmpty else { return String(localized: "Rien pour l'instant") }
        let kcal = entries.reduce(0) { $0 + $1.nutrients.kcal }.kcalText
        return entries.count == 1
            ? String(localized: "\(kcal), 1 aliment")
            : String(localized: "\(kcal), \(entries.count) aliments")
    }
}
