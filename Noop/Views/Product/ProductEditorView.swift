import NoopCore
import SwiftUI

/// A product added by hand, then its food sheet.
struct ProductEditorView: View {
    /// The scanned code the product was not found with.
    let barcode: String?
    let meal: Meal?
    let date: String
    /// Called once the food has been added to a meal.
    let close: () -> Void
    let onSaved: () -> Void
    let onDeleted: @MainActor (String) -> Void

    private enum Field: Hashable {
        case name, brand, kcal, protein, netCarbs, fat, portionName, portionGrams
    }

    private struct Saved: Hashable {
        let food: Food
        let meal: Meal

        static func == (left: Saved, right: Saved) -> Bool { left.food.id == right.food.id }
        func hash(into hasher: inout Hasher) { hasher.combine(food.id) }
    }

    @Environment(AppState.self) private var appState

    @State private var draft = ProductDraft()
    /// Kept for retries: sending again replaces the product instead of adding it twice.
    @State private var draftId = UUID()
    @State private var saved: Saved?
    @State private var isSaving = false
    @State private var errorMessage: String?
    @FocusState private var focus: Field?
    @State private var barTop = CGFloat.infinity
    @Environment(\.dynamicTypeSize) private var typeSize

    private var accountMessage: String? {
        if !appState.nutrition.isConnected {
            return String(localized: "Connecte-toi à ton compte Noop dans les réglages.")
        }
        if appState.nutrition.needsPassword {
            return String(localized: "Ta session est terminée. Saisis ton mot de passe dans les réglages.")
        }
        return nil
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LabelPhotoSection { draft.fill(from: $0) }
                    card {
                        input("Nom", $draft.name, .name)
                        input("Marque (facultatif)", $draft.brand, .brand)
                        if let barcode {
                            Text("Code-barres : \(barcode)")
                                .font(.footnote)
                                .monospacedDigit()
                                .foregroundStyle(NoopTheme.textSecondary)
                        }
                    }
                    values
                    // In the bottom bar, at these sizes they would fill the screen above the keyboard.
                    if typeSize.isAccessibilitySize { messages }
                    card {
                        heading("Portion (facultatif)")
                        input("Nom de la portion", $draft.portionName, .portionName)
                        input("Poids d'une portion, en grammes", $draft.portionGrams, .portionGrams, isDecimal: true)
                    }
                }
                .padding(16)
            }
            .safeAreaInset(edge: .bottom) {
                bottomBar
                    // The keyboard or a message can cover the field. Only when the bar moves up:
                    // following it down would fight the swipe that closes the keyboard.
                    .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).minY }) { top in
                        if top < barTop, let focus {
                            // A tall field with its title must show its input first.
                            scroll.scrollTo(focus, anchor: typeSize.isAccessibilitySize ? .bottom : .center)
                        }
                        barTop = top
                    }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle("Nouveau produit")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isSaving)
        .interactiveDismissDisabled(isSaving || !draft.isBlank)
        .navigationDestination(item: $saved) { saved in
            FoodSheet(mode: .add(saved.food, serving: nil, meal: saved.meal, date: date), onDone: close)
                .environment(\.foodDeleted, onDeleted)
        }
    }

    private var values: some View {
        card {
            heading("Valeurs nutritionnelles")
            Picker("Valeurs pour", selection: $draft.unit) {
                Text("Pour 100 g").tag(Food.Unit.grams)
                Text("Pour 100 ml").tag(Food.Unit.milliliters)
            }
            .pickerStyle(.segmented)
            input("Calories (kcal)", $draft.kcal, .kcal, isDecimal: true)
            input("Protéines (g)", $draft.protein, .protein, isDecimal: true)
            input("Glucides nets (g)", $draft.netCarbs, .netCarbs, isDecimal: true)
            input("Lipides (g)", $draft.fat, .fat, isDecimal: true)
            Text("Sur une étiquette européenne, « Glucides » exclut déjà les fibres.")
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var product: CustomFoodDraft? { draft.food(id: draftId, barcode: barcode) }

    /// What is wrong or missing before the product can be saved.
    @ViewBuilder
    private var messages: some View {
        let problems = [errorMessage ?? accountMessage].compactMap { $0 } + draft.problems
        ForEach(problems, id: \.self) { FormMessage(text: $0) }
        // Kept beside the button: under the fields, it could be out of sight.
        if draft.caloriesLookWrong {
            FormMessage(text: String(localized: "Les calories ne correspondent pas aux macros. Vérifie les valeurs."))
        }
        if product == nil, draft.problems.isEmpty, focus == nil {
            Text("Le nom, les calories et les trois macros sont nécessaires.")
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var bottomBar: some View {
        let product = product
        return VStack(alignment: .leading, spacing: 8) {
            if !typeSize.isAccessibilitySize { messages }
            // "OK" sits here: in a keyboard toolbar it lies over the button.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    closeKeyboardButton
                    saveButton(product)
                }
                VStack(alignment: .trailing, spacing: 8) {
                    closeKeyboardButton
                    saveButton(product)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(NoopTheme.background)
    }

    @ViewBuilder
    private var closeKeyboardButton: some View {
        if focus != nil {
            Button { focus = nil } label: {
                Text("OK")
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 28, minHeight: 32)
            }
            .buttonStyle(.bordered)
            .tint(NoopTheme.strainCyan)
        }
    }

    private func saveButton(_ product: CustomFoodDraft?) -> some View {
        SettingsButton(title: "Enregistrer", isProminent: true, isBusy: isSaving) {
            if let product { save(product) }
        }
        .disabled(product == nil || isSaving || accountMessage != nil)
    }

    private func card(@ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(NoopTheme.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }

    private func input(
        _ title: LocalizedStringKey, _ text: Binding<String>, _ field: Field, isDecimal: Bool = false
    ) -> some View {
        ProductTextField(title: title, text: text, field: field, focus: $focus, isDecimal: isDecimal)
            .id(field)
    }

    private func save(_ product: CustomFoodDraft) {
        guard !isSaving else { return }
        focus = nil
        isSaving = true
        errorMessage = nil
        Task {
            defer { isSaving = false }
            do {
                let food = try await appState.nutrition.saveCustomFood(product)
                onSaved()
                saved = Saved(food: food, meal: meal ?? Meal.suggested(at: Date()))
            } catch is CancellationError {
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
