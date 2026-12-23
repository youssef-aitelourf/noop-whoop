import NoopCore
import SwiftUI

/// Content of the food sheet, to add a food or to change an entry.
struct FoodForm: View {
    private let mode: FoodSheet.Mode
    private let onDone: () -> Void
    private let initialChoice: ServingChoice
    private let initialMeal: Meal
    private let initialTime: Date

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.foodAdded) private var foodAdded
    @Environment(\.foodDeleted) private var foodDeleted

    @State private var food: Food?
    @State private var choice: ServingChoice
    @State private var meal: Meal
    @State private var time: Date
    /// One per opening: sending again after a cut cannot add the food twice.
    @State private var draftId = UUID()
    @State private var isSaving = false
    @State private var isDeleting = false
    @State private var isStarring = false
    @State private var confirmsDeletion = false
    @State private var confirmsProductDeletion = false
    @State private var errorMessage: String?
    @FocusState private var isEditingQuantity: Bool

    init(mode: FoodSheet.Mode, onDone: @escaping () -> Void) {
        self.mode = mode
        self.onDone = onDone
        let loaded: Food?
        switch mode {
        case let .add(added, serving, suggested, date):
            loaded = added
            initialChoice = ServingChoice(food: added, last: serving)
            initialMeal = suggested
            initialTime = Self.moment(on: date, at: Date())
        case let .edit(entry):
            loaded = nil
            initialChoice = ServingChoice(entry: entry)
            initialMeal = entry.meal
            initialTime = entry.eatenAt
        }
        _food = State(initialValue: loaded)
        _choice = State(initialValue: initialChoice)
        _meal = State(initialValue: initialMeal)
        _time = State(initialValue: initialTime)
    }

    private var entry: NutritionEntry? {
        if case let .edit(entry) = mode { entry } else { nil }
    }

    private var day: String {
        switch mode {
        case let .add(_, _, _, date): date
        case let .edit(entry): entry.date
        }
    }

    private var nutrition: NutritionStore { appState.nutrition }

    private var isBusy: Bool { isSaving || isDeleting }

    private var accountMessage: String? {
        if !nutrition.isConnected {
            return String(localized: "Connecte-toi à ton compte Noop dans les réglages.")
        }
        if nutrition.needsPassword {
            return String(localized: "Ta session est terminée. Saisis ton mot de passe dans les réglages.")
        }
        return nil
    }

    /// The values saved with the entry when changing one, the food base's when adding.
    private var per100: Nutrients { entry?.per100 ?? food?.per100 ?? .zero }

    private var nutrients: Nutrients? {
        guard let grams = choice.grams else { return nil }
        if let entry { return entry.per100.scaled(by: grams / 100) }
        return food?.nutrients(grams: grams)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                header
                FoodFigures(nutrients: nutrients, shares: MacroShares(per100))
                QuantityCard(choice: $choice, isEditing: $isEditingQuantity)
                MealTimeCard(day: day, meal: $meal, time: $time)
                if entry != nil {
                    SettingsButton(title: "Supprimer", isBusy: isDeleting, role: .destructive) {
                        confirmsDeletion = true
                    }
                    .disabled(isBusy || accountMessage != nil)
                }
            }
            .padding(.horizontal, NoopTheme.Space.screen)
            .padding(.vertical, NoopTheme.Space.m)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(NoopTheme.background.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) { bottomBar }
        .navigationTitle(entry == nil ? Text("Ajouter") : Text("Modifier"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isBusy)
        .interactiveDismissDisabled(isBusy)
        .toolbar { toolbar }
        .confirmationDialog("Supprimer cet aliment ?", isPresented: $confirmsDeletion, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { delete() }
            Button("Annuler", role: .cancel) {}
        }
        .confirmationDialog(
            "Supprimer ce produit ?", isPresented: $confirmsProductDeletion, titleVisibility: .visible
        ) {
            Button("Supprimer", role: .destructive) { deleteProduct() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Les repas déjà enregistrés gardent leurs valeurs.")
        }
        .task { await loadFood() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text(verbatim: entry?.foodName ?? food?.name ?? "")
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let brand = entry?.brand ?? food?.brand {
                Text(verbatim: brand)
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            if let origin = entry?.source ?? food?.source {
                Text("Source : \(origin.title)")
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
    }

    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            if let message = errorMessage ?? accountMessage {
                Text(verbatim: message)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.recoveryYellow)
            }
            Button(action: save) {
                HStack(spacing: NoopTheme.Space.xs) {
                    if isSaving {
                        ProgressView()
                    }
                    if entry == nil {
                        Text("Ajouter")
                    } else {
                        Text("Enregistrer")
                    }
                }
            }
            .buttonStyle(.noopPrimary)
            .disabled(!canSave)
        }
        .noopActionBar()
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if entry != nil {
            ToolbarItem(placement: .cancellationAction) {
                Button("Fermer") { dismiss() }
                    .disabled(isBusy)
            }
        }
        if let food {
            ToolbarItem(placement: .primaryAction) {
                let isFavorite = nutrition.isFavorite(food.id)
                Button {
                    star(food, !isFavorite)
                } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(isFavorite ? Text("Retirer des favoris") : Text("Ajouter aux favoris"))
                .disabled(isStarring || accountMessage != nil)
            }
        }
        if entry == nil, food?.source == .custom {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Supprimer ce produit", role: .destructive) { confirmsProductDeletion = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityHidden(true)
                }
                .accessibilityLabel(Text("Autres actions"))
                .disabled(isBusy || accountMessage != nil)
            }
        }
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("OK") { isEditingQuantity = false }
        }
    }

    // MARK: Changes

    /// Only what differs from the entry as it was opened.
    private var patch: EntryPatch {
        var patch = EntryPatch()
        guard let entry else { return patch }
        if choice.quantity != initialChoice.quantity || choice.portion.label != initialChoice.portion.label {
            patch.quantity = choice.quantity
            patch.portionLabel = Self.label(choice.portion)
            patch.grams = choice.grams
        }
        if meal != initialMeal { patch.meal = meal }
        let chosen = Self.moment(on: entry.date, at: time)
        if chosen != Self.moment(on: entry.date, at: initialTime) { patch.eatenAt = chosen }
        return patch
    }

    private var canSave: Bool {
        !isBusy && accountMessage == nil && choice.quantity != nil && (entry == nil || patch != EntryPatch())
    }

    private func loadFood() async {
        // Without the food, the entry's own portion and grams are still there.
        guard let entry, food == nil, let loaded = try? await nutrition.food(id: entry.foodId) else { return }
        food = loaded
        choice.offer(loaded.servings)
    }

    private func star(_ food: Food, _ isFavorite: Bool) {
        isStarring = true
        errorMessage = nil
        Task {
            defer { isStarring = false }
            await attempt { try await nutrition.setFavorite(isFavorite, food: food) }
        }
    }

    private func save() {
        guard canSave, let quantity = choice.quantity, let grams = choice.grams else { return }
        isEditingQuantity = false
        isSaving = true
        errorMessage = nil
        let changes = patch
        Task {
            defer { isSaving = false }
            let saved = await attempt {
                switch mode {
                case let .add(added, _, _, date):
                    try await add(EntryDraft(
                        id: draftId, date: date, meal: meal, eatenAt: min(Self.moment(on: date, at: time), Date()),
                        foodId: added.id, quantity: quantity,
                        portionLabel: Self.label(choice.portion), grams: grams
                    ))
                case let .edit(entry):
                    try await nutrition.update(entry, with: changes)
                }
            }
            if saved { finish() }
        }
    }

    private func add(_ draft: EntryDraft) async throws {
        let saved = try await nutrition.add(draft)
        // An earlier try whose answer was lost wins on the server: send what changed since.
        var fix = EntryPatch()
        if saved.meal != draft.meal { fix.meal = draft.meal }
        if abs(saved.eatenAt.timeIntervalSince(draft.eatenAt)) >= 1 { fix.eatenAt = draft.eatenAt }
        if saved.portionLabel != draft.portionLabel || abs(saved.quantity - draft.quantity) > 0.001
            || abs(saved.grams - draft.grams) > 0.001 {
            fix.quantity = draft.quantity
            fix.portionLabel = draft.portionLabel
            fix.grams = draft.grams
        }
        if fix != EntryPatch() { try await nutrition.update(saved, with: fix) }
    }

    private func delete() {
        guard let entry, !isBusy else { return }
        isDeleting = true
        errorMessage = nil
        Task {
            defer { isDeleting = false }
            if await attempt({ try await nutrition.delete(entry) }) { finish() }
        }
    }

    private func deleteProduct() {
        guard let food, !isBusy else { return }
        isDeleting = true
        errorMessage = nil
        Task {
            defer { isDeleting = false }
            let deleted = await attempt {
                do {
                    try await nutrition.deleteCustomFood(id: food.id)
                } catch NoopServerError.refused(status: 404, _) {
                    // Already deleted, by a first try whose answer was lost.
                }
            }
            if deleted { foodDeleted(food.id) }
        }
    }

    private func finish() {
        if entry == nil {
            foodAdded(meal)
            onDone()
        } else {
            onDone()
            dismiss()
        }
    }

    /// Whether the request went through. What was typed stays when it did not.
    @discardableResult
    private func attempt(_ request: () async throws -> Void) async -> Bool {
        do {
            try await request()
            return true
        } catch is CancellationError {
            return false
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// The server refuses a label longer than 60 characters.
    private static func label(_ portion: FoodPortion) -> String {
        String(portion.label.prefix(60))
    }

    /// The given day at the local hour and minute of `clock`.
    private static func moment(on day: String, at clock: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let numbers = day.split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3 else { return clock }
        var parts = calendar.dateComponents([.hour, .minute], from: clock)
        parts.year = numbers[0]
        parts.month = numbers[1]
        parts.day = numbers[2]
        return calendar.date(from: parts) ?? clock
    }
}
