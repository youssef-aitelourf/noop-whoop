import NoopCore
import SwiftUI

/// One food of a proposal. Touching it changes it, the cross removes it.
struct SentenceRowView: View {
    let model: SentenceProposalModel
    let row: SentenceProposalModel.Row

    @Environment(\.dynamicTypeSize) private var typeSize

    private var item: ProposedFood { row.item }

    private var canChange: Bool { !row.isAdded && !SentenceProposalModel.candidates(of: item).isEmpty }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if canChange {
                NavigationLink(value: row.id) { content }
                    .buttonStyle(.plain)
                    .disabled(model.isBusy)
                    .accessibilityHint("Toucher pour changer")
            } else {
                content
            }

            if !row.isAdded {
                Button { model.remove(row.id) } label: {
                    Image(systemName: "xmark")
                        .foregroundStyle(NoopTheme.textSecondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .disabled(model.isBusy)
                .accessibilityLabel("Retirer \(item.food?.name ?? item.query)")
            }
        }
        .noopCard(padding: 12)
    }

    @ViewBuilder
    private var content: some View {
        if let food = item.food {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
            layout {
                description(of: food)
                    .frame(maxWidth: .infinity, alignment: .leading)
                energy(of: food)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        } else {
            Text("Introuvable dans la base : « \(item.query) »")
                .foregroundStyle(NoopTheme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
    }

    private func description(of food: Food) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: food.name)
                .font(.body.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
            if let brand = food.brand, !brand.isEmpty {
                Text(verbatim: brand)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            Group {
                if item.estimated {
                    Text("\(quantityText), estimé")
                } else {
                    Text(verbatim: quantityText)
                }
            }
            .font(.footnote)
            .foregroundStyle(NoopTheme.textSecondary)
            .monospacedDigit()
            if model.keepsOwnMeals {
                Text(model.meal(of: item).title)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            if row.isAdded {
                Text("Ajouté")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(NoopTheme.recoveryGreen)
            }
        }
        .multilineTextAlignment(.leading)
    }

    private func energy(of food: Food) -> some View {
        Text(food.nutrients(grams: item.grams).kcal.kcalText)
            .foregroundStyle(NoopTheme.textPrimary)
            .monospacedDigit()
            .fixedSize()
    }

    /// "30 g", "2 × tranche"
    private var quantityText: String {
        let number = item.quantity.formatted(.number.precision(.fractionLength(0...1)).locale(AppLocale.current))
        return item.portionLabel == "g" || item.portionLabel == "ml"
            ? "\(number)\u{00A0}\(item.portionLabel)"
            : "\(number)\u{00A0}×\u{00A0}\(item.portionLabel)"
    }
}
