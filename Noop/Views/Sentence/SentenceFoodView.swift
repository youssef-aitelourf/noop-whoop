import NoopCore
import SwiftUI

/// Changes one food of a proposal: its quantity, its full nutritional detail, or a replacement from the base.
struct SentenceFoodView: View {
    let model: SentenceProposalModel
    let rowID: SentenceProposalModel.Row.ID

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var amountText = ""
    @State private var searchQuery = ""
    @State private var searchResults: [Food] = []
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var detailFood: Food?
    @FocusState private var focus: Field?

    private enum Field { case amount, search }

    private var item: ProposedFood? { model.rows.first { $0.id == rowID }?.item }

    private var usesMilliliters: Bool {
        guard let item else { return false }
        return item.portionLabel == "ml" || item.food?.unit == .milliliters
    }

    var body: some View {
        ScrollView {
            if let item {
                VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                    if item.food != nil { quantityCard(for: item) }

                    searchCard

                    if isSearching {
                        SentenceRowsSkeleton()
                    } else if let searchError {
                        Text(verbatim: searchError)
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.recoveryYellow)
                    }

                    let displayed = displayedCandidates(for: item)
                    if displayed.isEmpty && !isSearching {
                        EmptyStateView(symbol: "magnifyingglass", message: "Aucun aliment trouvé.")
                            .padding(.vertical, NoopTheme.Space.l)
                    } else {
                        ForEach(displayed) { food in
                            choice(food, of: item)
                        }
                    }
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.m)
            }
        }
        .noopKeyboard()
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle(Text(verbatim: item?.query ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let item {
                amountText = Self.text(displayAmount(for: item))
                if item.food == nil && SentenceProposalModel.candidates(of: item).isEmpty {
                    searchQuery = item.query
                }
            }
        }
        .onChange(of: amountText) {
            guard let item,
                  amountText != Self.text(displayAmount(for: item)),
                  let value = Double(amountText.replacingOccurrences(of: ",", with: ".")),
                  value > 0
            else { return }
            let density = (item.food?.unit == .milliliters && (item.food?.gramsPerMl ?? 0) > 0)
                ? (item.food?.gramsPerMl ?? 1)
                : 1
            let grams = usesMilliliters ? value * density : value
            model.setGrams(grams, for: rowID)
        }
        .task(id: searchQuery) {
            await runSearch()
        }
        .sheet(item: $detailFood) { food in
            if let item {
                let weight = effectiveWeight(for: food, item: item)
                let isChosen = food.id == item.food?.id
                SentenceFoodDetailSheet(
                    food: food,
                    grams: weight,
                    isChosen: isChosen,
                    meal: model.meal(of: item),
                    onChoose: isChosen ? nil : {
                        model.choose(food, for: rowID)
                        dismiss()
                    }
                )
            }
        }
    }

    private func quantityCard(for item: ProposedFood) -> some View {
        let label: LocalizedStringKey = usesMilliliters ? "Quantité en ml" : "Quantité en grammes"
        return VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
                .accessibilityHidden(true)
            TextField("Quantité", text: $amountText)
                .keyboardType(.decimalPad)
                .focused($focus, equals: .amount)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textPrimary)
                .noopField(isFocused: focus == .amount)
                .accessibilityLabel(label)
        }
        .noopCard()
    }

    private var searchCard: some View {
        HStack(spacing: NoopTheme.Space.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(NoopTheme.textSecondary)
            TextField("Chercher un autre aliment…", text: $searchQuery)
                .focused($focus, equals: .search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(NoopTheme.textPrimary)
                .submitLabel(.search)
                .accessibilityLabel("Chercher un autre aliment…")
            if !searchQuery.isEmpty {
                Button { searchQuery = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(NoopTheme.textSecondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .padding(.vertical, -NoopTheme.Space.xs)
                }
                .accessibilityLabel("Effacer la recherche")
            }
        }
        .noopField(isFocused: focus == .search, fill: NoopTheme.card)
    }

    private func displayedCandidates(for item: ProposedFood) -> [Food] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count >= 2 {
            return searchResults
        }
        return SentenceProposalModel.candidates(of: item)
    }

    private func choice(_ food: Food, of item: ProposedFood) -> some View {
        let isChosen = food.id == item.food?.id
        let weight = effectiveWeight(for: food, item: item)
        let nutrients = food.nutrients(grams: weight)
        let weightText = formattedWeight(weight, food: food)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s))

        return HStack(alignment: .center, spacing: NoopTheme.Space.xs) {
            Button {
                if !isChosen { model.choose(food, for: rowID) }
                dismiss()
            } label: {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    layout {
                        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                            Text(verbatim: food.name)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(NoopTheme.textPrimary)
                            HStack(spacing: NoopTheme.Space.xs) {
                                if let brand = food.brand, !brand.isEmpty {
                                    Text(verbatim: brand)
                                    Text("·")
                                        .accessibilityHidden(true)
                                }
                                Text(food.source.title)
                            }
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(verbatim: nutrients.kcal.kcalText)
                            .font(.body.weight(.semibold).monospacedDigit())
                            .foregroundStyle(NoopTheme.textPrimary)
                            .fixedSize()
                    }
                    MacroText(quantity: weightText, nutrients: nutrients)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityAddTraits(isChosen ? .isSelected : [])

            Button { detailFood = food } label: {
                Image(systemName: "info.circle")
                    .font(.title3)
                    .foregroundStyle(NoopTheme.accent)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Détail de \(food.name)")
        }
        .noopTintedCard(model.meal(of: item).tint, padding: NoopTheme.Space.s)
        .overlay {
            if isChosen {
                RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
                    .strokeBorder(NoopTheme.accent, lineWidth: 2)
            }
        }
    }

    private func runSearch() async {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            searchResults = []
            searchError = nil
            isSearching = false
            return
        }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        isSearching = true
        searchError = nil
        defer { isSearching = false }
        do {
            searchResults = try await appState.nutrition.search(trimmed)
        } catch is CancellationError {
        } catch {
            searchError = error.localizedDescription
        }
    }

    private func displayAmount(for item: ProposedFood) -> Double {
        if usesMilliliters, let food = item.food, food.unit == .milliliters, food.gramsPerMl > 0 {
            return item.grams / food.gramsPerMl
        }
        return item.grams
    }

    private func effectiveWeight(for food: Food, item: ProposedFood) -> Double {
        item.grams > 0 ? item.grams : food.defaultServing.quantity * food.defaultServing.portion.grams
    }

    private func formattedWeight(_ grams: Double, food: Food) -> String {
        if food.unit == .milliliters, food.gramsPerMl > 0 {
            let ml = grams / food.gramsPerMl
            let number = ml.formatted(.number.precision(.fractionLength(0...1)).locale(AppLocale.current))
            return "\(number)\u{00A0}ml"
        }
        return grams.gramsText
    }

    private static func text(_ amount: Double) -> String {
        amount.formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(AppLocale.current))
    }
}
