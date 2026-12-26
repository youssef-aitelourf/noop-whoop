import NoopCore
import SwiftUI

/// Full nutritional breakdown of a food inside the NLP proposal flow (without leaving the proposal).
struct SentenceFoodDetailSheet: View {
    let food: Food
    let grams: Double
    let isChosen: Bool
    let meal: Meal
    var onChoose: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    private var displayAmount: String {
        if food.unit == .milliliters, food.gramsPerMl > 0 {
            let ml = grams / food.gramsPerMl
            let number = ml.formatted(.number.precision(.fractionLength(0...1)).locale(AppLocale.current))
            return "\(number)\u{00A0}ml"
        }
        return grams.gramsText
    }

    private var per100Label: String {
        food.unit == .milliliters ? String(localized: "Valeurs pour 100 ml") : String(localized: "Valeurs pour 100 g")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                    header
                    FoodFigures(nutrients: food.nutrients(grams: grams), shares: MacroShares(food.per100), meal: meal)
                    per100Card
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.m)
            }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Détail de l'aliment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !isChosen, let onChoose {
                    Button {
                        onChoose()
                        dismiss()
                    } label: {
                        Text("Choisir cet aliment")
                    }
                    .buttonStyle(.noopPrimary)
                    .noopActionBar()
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text(verbatim: food.name)
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let brand = food.brand, !brand.isEmpty {
                Text(verbatim: brand)
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            HStack(spacing: NoopTheme.Space.xs) {
                Text("Source : \(food.source.title)")
                Text("·")
                    .accessibilityHidden(true)
                Text("Quantité : \(displayAmount)")
            }
            .font(.footnote)
            .foregroundStyle(NoopTheme.textSecondary)
            .monospacedDigit()
        }
    }

    private var per100Card: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text(verbatim: per100Label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: NoopTheme.Space.m) { stats }
                VStack(alignment: .leading, spacing: NoopTheme.Space.xs) { stats }
            }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    @ViewBuilder
    private var stats: some View {
        stat(label: String(localized: "Calories"), value: food.per100.kcal.kcalText, color: NoopTheme.textPrimary)
        ForEach(Macro.allCases) { macro in
            stat(label: macro.title, value: macro.grams(in: food.per100).gramsText, color: macro.color)
        }
    }

    private func stat(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text(verbatim: label)
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
            Text(verbatim: value)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(color)
        }
        .fixedSize()
    }
}
