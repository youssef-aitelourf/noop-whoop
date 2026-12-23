import NoopCore
import SwiftUI

/// One food of a proposal. Touching it changes it, the info button shows its full detail, the cross removes it.
struct SentenceRowView: View {
    let model: SentenceProposalModel
    let row: SentenceProposalModel.Row

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsDetail = false

    private var item: ProposedFood { row.item }

    /// Even an unfound food can be opened to search and pick a replacement from the database.
    private var canChange: Bool { !row.isAdded }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(alignment: .center, spacing: NoopTheme.Space.xxs))

        layout {
            if canChange {
                NavigationLink(value: row.id) { content }
                    .buttonStyle(.pressable)
                    .disabled(model.isBusy)
                    .accessibilityHint("Toucher pour changer")
            } else {
                content
            }

            // Under the food at the largest text sizes, which leaves it the whole width.
            HStack(spacing: NoopTheme.Space.xxs) { buttons }
        }
        .noopCard(padding: NoopTheme.Space.s)
        .sheet(isPresented: $showsDetail) {
            if let food = item.food {
                SentenceFoodDetailSheet(food: food, grams: item.grams, isChosen: true)
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        if let food = item.food {
            Button { showsDetail = true } label: {
                Image(systemName: "info.circle")
                    .foregroundStyle(NoopTheme.accent)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .disabled(model.isBusy)
            .accessibilityLabel("Détail de \(food.name)")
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

    @ViewBuilder
    private var content: some View {
        if let food = item.food {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s))
            layout {
                description(of: food)
                    .frame(maxWidth: .infinity, alignment: .leading)
                energy(of: food)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        } else {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                Text("Introuvable dans la base : « \(item.query) »")
                    .foregroundStyle(NoopTheme.textSecondary)
                Text("Toucher pour chercher un aliment")
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.accent)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
    }

    private func description(of food: Food) -> some View {
        let nutrients = food.nutrients(grams: item.grams)
        return VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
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
            macroLine(nutrients)
            if let said = model.saidTime(of: item) {
                Text("À \(said.formatted(.dateTime.hour().minute().locale(AppLocale.current)))")
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .monospacedDigit()
            }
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

    private func macroLine(_ nutrients: Nutrients) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(spacing: NoopTheme.Space.xs))
        return layout {
            Text("P \(nutrients.protein.gramsText)")
                .foregroundStyle(Macro.protein.color)
            Text("G \(nutrients.netCarbs.gramsText)")
                .foregroundStyle(Macro.netCarbs.color)
            Text("L \(nutrients.fat.gramsText)")
                .foregroundStyle(Macro.fat.color)
        }
        .font(.footnote.weight(.medium))
        .monospacedDigit()
    }

    private func energy(of food: Food) -> some View {
        Text(food.nutrients(grams: item.grams).kcal.kcalText)
            .font(.subheadline.weight(.semibold))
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
