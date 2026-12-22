import NoopCore
import SwiftUI

/// Changes one food of a proposal: its weight, or which food of the base it is.
struct SentenceFoodView: View {
    let model: SentenceProposalModel
    let rowID: SentenceProposalModel.Row.ID

    @Environment(\.dismiss) private var dismiss
    @State private var grams = ""

    private var item: ProposedFood? { model.rows.first { $0.id == rowID }?.item }

    var body: some View {
        ScrollView {
            if let item {
                VStack(alignment: .leading, spacing: 12) {
                    if item.food != nil { quantityCard }

                    ForEach(SentenceProposalModel.candidates(of: item)) { food in
                        choice(food, of: item)
                    }
                }
                .padding(16)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle(Text(verbatim: item?.query ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { grams = Self.text(item?.grams ?? 0) }
        .onChange(of: grams) {
            // The prefilled text is not a change.
            guard grams != Self.text(item?.grams ?? 0),
                  let value = Double(grams.replacingOccurrences(of: ",", with: "."))
            else { return }
            model.setGrams(value, for: rowID)
        }
    }

    private var quantityCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Quantité en grammes")
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
                .accessibilityHidden(true)
            TextField("Quantité", text: $grams)
                .keyboardType(.decimalPad)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textPrimary)
                .frame(minHeight: 44)
                .accessibilityLabel("Quantité en grammes")
        }
        .noopCard(padding: 12)
    }

    private func choice(_ food: Food, of item: ProposedFood) -> some View {
        let isChosen = food.id == item.food?.id
        let weight = item.grams > 0 ? item.grams : food.defaultServing.quantity * food.defaultServing.portion.grams
        return Button {
            if !isChosen { model.choose(food, for: rowID) }
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: food.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                if let brand = food.brand, !brand.isEmpty {
                    Text(verbatim: brand)
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
                Text("\(food.nutrients(grams: weight).kcal.kcalText) pour \(weight.gramsText)")
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .monospacedDigit()
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .noopCard(padding: 12)
            .overlay {
                if isChosen {
                    RoundedRectangle(cornerRadius: NoopTheme.cardRadius, style: .continuous)
                        .strokeBorder(NoopTheme.strainCyan, lineWidth: 2)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private static func text(_ grams: Double) -> String {
        grams.formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(AppLocale.current))
    }
}
