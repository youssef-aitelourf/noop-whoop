import NoopCore
import SwiftUI

/// One food of a proposal. Touching it changes it, the info button shows its full detail, the cross removes it.
struct SentenceRowView: View {
    let model: SentenceProposalModel
    let row: SentenceProposalModel.Row

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsDetail = false

    private var item: ProposedFood { row.item }

    private var meal: Meal { model.meal(of: row) }

    private var tint: Tint {
        item.food == nil ? Tint(ink: NoopTheme.textPrimary, fill: NoopTheme.card) : meal.tint
    }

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
        // A food not found has nothing to color.
        .noopTintedCard(tint, padding: NoopTheme.Space.s)
        .sheet(isPresented: $showsDetail) {
            if let food = item.food {
                SentenceFoodDetailSheet(food: food, grams: item.grams, isChosen: true, meal: meal)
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
            description(of: food)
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
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s))
        return VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            layout {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    Text(verbatim: food.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(NoopTheme.textPrimary)
                    if let brand = food.brand, !brand.isEmpty {
                        Text(verbatim: brand)
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: nutrients.kcal.kcalText)
                    .font(.body.weight(.semibold).monospacedDigit())
                    .foregroundStyle(NoopTheme.textPrimary)
                    .fixedSize()
            }
            MacroText(
                quantity: item.estimated ? String(localized: "\(quantityText), estimé") : quantityText,
                nutrients: nutrients
            )
            if model.keepsOwnMeals {
                Label(meal.title, systemImage: meal.symbol)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(meal.tint.ink)
            }
            if row.isAdded {
                // Green text would fall under 4.5:1 on a tint.
                Label {
                    Text("Ajouté")
                        .foregroundStyle(NoopTheme.textPrimary)
                } icon: {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(NoopTheme.recoveryGreen)
                }
                .font(.footnote.weight(.semibold))
            }
        }
        .multilineTextAlignment(.leading)
    }

    /// "30 g", "2 × tranche"
    private var quantityText: String {
        let number = item.quantity.formatted(.number.precision(.fractionLength(0...1)).locale(AppLocale.current))
        return item.portionLabel == "g" || item.portionLabel == "ml"
            ? "\(number)\u{00A0}\(item.portionLabel)"
            : "\(number)\u{00A0}×\u{00A0}\(item.portionLabel)"
    }
}
