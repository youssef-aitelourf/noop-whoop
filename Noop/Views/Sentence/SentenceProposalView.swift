import NoopCore
import SwiftUI

struct SentenceProposalView: View {
    @Bindable var model: SentenceProposalModel
    /// Called once every food has been added.
    let onAdded: () -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var showsSearch = false
    @State private var isComplete = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isCorrecting: Bool

    private static let correctionID = "correction"

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                        Text(verbatim: "« \(model.sentence) »")
                            .font(.subheadline)
                            .foregroundStyle(NoopTheme.textSecondary)

                        if model.hasProposal {
                            proposal
                        } else if model.isLoading {
                            Text("Je cherche les aliments…")
                                .font(.subheadline)
                                .foregroundStyle(NoopTheme.textSecondary)
                            FoodRowsSkeleton()
                        } else {
                            failure
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, NoopTheme.Space.screen)
                    .padding(.vertical, NoopTheme.Space.m)
                }
                .onChange(of: model.correction) {
                    guard hasCorrection else { return }
                    // Once "Corriger" has taken its place, which would otherwise cover the field.
                    Task { scroll.scrollTo(Self.correctionID, anchor: .bottom) }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Proposition")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                        .disabled(model.isAdding)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if hasCorrection {
                    correctButton
                } else if model.pendingCount > 0 {
                    addButton
                }
            }
            .navigationDestination(for: SentenceProposalModel.Row.ID.self) { id in
                SentenceFoodView(model: model, rowID: id)
            }
        }
        // Half a screen shows no food at the largest text sizes.
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .interactiveDismissDisabled(model.isAdding)
        .statusToast()
        .onAppear {
            // Not a `.task`: cancelling the request would pass for a lost network.
            guard !model.hasProposal, model.errorMessage == nil else { return }
            Task { await model.load(using: appState.nutrition) }
        }
        .onDisappear {
            if !isComplete, model.addedCount > 0 { appState.showStatus(model.addedMessage) }
        }
        .sheet(isPresented: $showsSearch) {
            FoodSearchView(meal: nil, date: model.date)
                .statusToast()
        }
    }

    @ViewBuilder
    private var proposal: some View {
        if model.rows.isEmpty {
            Text("Aucun aliment reconnu.")
                .foregroundStyle(NoopTheme.textPrimary)
            searchButton
        } else {
            ForEach(model.rows) { row in
                SentenceRowView(model: model, row: row)
            }
            if model.offersMealChoice { mealPicker }
            if !model.found.isEmpty { totals }
        }

        if let message = model.errorMessage {
            errorText(message)
            if model.offersSearch { searchButton }
        }

        // Once a food is saved, a new proposal could add it a second time.
        if model.addedCount == 0 { correctionField }
    }

    @ViewBuilder
    private var failure: some View {
        if let message = model.errorMessage {
            errorText(message)
        }
        Button("Réessayer") {
            Task { await model.load(using: appState.nutrition) }
        }
        .buttonStyle(.noopSecondary)
        if model.offersSearch { searchButton }
    }

    private func errorText(_ message: String) -> some View {
        Text(verbatim: message)
            .font(.footnote)
            .foregroundStyle(NoopTheme.recoveryYellow)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var searchButton: some View {
        Button("Chercher dans la base") { showsSearch = true }
            .buttonStyle(.noopSecondary)
    }

    private var mealPicker: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                mealTitle
                Spacer()
                mealMenu
            }
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                mealTitle
                mealMenu
            }
        }
        .noopCard()
    }

    private var mealTitle: some View {
        (model.keepsOwnMeals ? Text("Repas des autres aliments") : Text("Repas"))
            .foregroundStyle(NoopTheme.textPrimary)
            .accessibilityHidden(true)
    }

    private var mealMenu: some View {
        MealMenu(meal: $model.meal)
            .disabled(model.isBusy)
    }

    private var totals: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text("Total : \(model.totals.kcal.kcalText)")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: NoopTheme.Space.m) { macros }
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) { macros }
            }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentTransition(.numericText())
        .animation(reduceMotion ? nil : .snappy, value: model.totals.kcal)
        .noopCard()
        .accessibilityElement(children: .combine)
    }

    private var macros: some View {
        ForEach(Macro.allCases) { macro in
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                Text(macro.title)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
                Text(macro.grams(in: model.totals).gramsText)
                    .foregroundStyle(macro.color)
            }
            .fixedSize()
        }
    }

    private var correctionField: some View {
        TextField("Corrige, par exemple : non, le light", text: $model.correction, axis: .vertical)
                .lineLimit(1...4)
                .submitLabel(.send)
                .disabled(model.isBusy)
                .focused($isCorrecting)
                .foregroundStyle(NoopTheme.textPrimary)
                .noopField(isFocused: isCorrecting, fill: NoopTheme.card)
                .accessibilityLabel("Correction")
                .onChange(of: model.correction) { previous, _ in
                    // The Return key of a multi-line field adds a line: here it sends.
                    if model.correction.contains(where: \.isNewline) {
                        model.correction = TypedText.withoutLineBreaks(model.correction, previous: previous)
                        if hasCorrection { correct() }
                    }
                    if model.correction.count > 500 { model.correction = String(model.correction.prefix(500)) }
                }
                .id(Self.correctionID)
    }

    private var hasCorrection: Bool {
        model.addedCount == 0 && !model.correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Takes the place of "Ajouter", so that a correction being typed is never left out.
    private var correctButton: some View {
        Button(action: correct) {
            if model.isLoading {
                ProgressView()
                    .accessibilityLabel("Je corrige…")
            } else {
                Text("Corriger")
            }
        }
        .buttonStyle(.noopPrimary)
        .disabled(model.isBusy)
        .noopActionBar()
    }

    private func correct() {
        guard !model.isBusy else { return }
        Task { await model.correct(using: appState.nutrition) }
    }

    private var addButton: some View {
        Button(action: add) {
            Group {
                if model.isAdding {
                    ProgressView()
                        .accessibilityLabel("Ajout en cours")
                } else if model.pendingCount == 1 {
                    Text("Ajouter 1 aliment")
                } else {
                    Text("Ajouter \(model.pendingCount) aliments")
                }
            }
        }
        .buttonStyle(.noopPrimary)
        .disabled(model.isBusy)
        .noopActionBar()
    }

    private func add() {
        Task {
            guard await model.add(using: appState.nutrition) else { return }
            isComplete = true
            onAdded()
            appState.showStatus(model.addedMessage)
            dismiss()
        }
    }
}
