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

    private static let correctionID = "correction"

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(verbatim: "« \(model.sentence) »")
                            .font(.subheadline)
                            .foregroundStyle(NoopTheme.textSecondary)

                        if model.hasProposal {
                            proposal
                        } else if model.isLoading {
                            ProgressView("Je cherche les aliments…")
                                .frame(maxWidth: .infinity, minHeight: 120)
                        } else {
                            failure
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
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
        .buttonStyle(.bordered)
        .frame(minHeight: 44)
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
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
    }

    private var mealPicker: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                mealTitle
                Spacer()
                mealMenu
            }
            VStack(alignment: .leading, spacing: 4) {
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

    @ViewBuilder
    private var mealMenu: some View {
        let picker = Picker("Repas", selection: $model.meal) {
            ForEach(Meal.allCases) { meal in
                Text(meal.title).tag(meal)
            }
        }
        if typeSize.isAccessibilitySize {
            // The label of a menu picker is clipped at these sizes: this one wraps.
            Menu {
                picker
            } label: {
                Text(verbatim: model.meal.title)
                    .frame(minHeight: 32)
            }
            .buttonStyle(.bordered)
            .disabled(model.isBusy)
            .accessibilityLabel(Text("Repas"))
            .accessibilityValue(Text(verbatim: model.meal.title))
        } else {
            picker
                .pickerStyle(.menu)
                .frame(minHeight: 44)
                .disabled(model.isBusy)
        }
    }

    private var totals: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Total : \(model.totals.kcal.kcalText)")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { macros }
                VStack(alignment: .leading, spacing: 4) { macros }
            }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
        .accessibilityElement(children: .combine)
    }

    private var macros: some View {
        ForEach(Macro.allCases) { macro in
            VStack(alignment: .leading, spacing: 2) {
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
        VStack(alignment: .leading, spacing: 8) {
            TextField("Corrige, par exemple : non, le light", text: $model.correction, axis: .vertical)
                .lineLimit(1...4)
                .submitLabel(.send)
                .disabled(model.isBusy)
                .foregroundStyle(NoopTheme.textPrimary)
                .frame(minHeight: 44)
                .noopCard(padding: 8)
                .accessibilityLabel("Correction")
                .onChange(of: model.correction) { previous, _ in
                    // The Return key of a multi-line field adds a line: here it sends.
                    if model.correction.contains(where: \.isNewline) {
                        model.correction = TypedText.withoutLineBreaks(model.correction, previous: previous)
                        if hasCorrection { correct() }
                    }
                    if model.correction.count > 500 { model.correction = String(model.correction.prefix(500)) }
                }

            if model.isLoading { ProgressView("Je corrige…") }
        }
        .id(Self.correctionID)
    }

    private var hasCorrection: Bool {
        model.addedCount == 0 && !model.correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Takes the place of "Ajouter", so that a correction being typed is never left out.
    private var correctButton: some View {
        Button(action: correct) {
            Text("Corriger")
                .frame(maxWidth: .infinity, minHeight: 32)
                .filledButtonLabel()
        }
        .buttonStyle(.borderedProminent)
        .disabled(model.isBusy)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(NoopTheme.background)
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
            .frame(maxWidth: .infinity, minHeight: 32)
            .filledButtonLabel()
        }
        .buttonStyle(.borderedProminent)
        .disabled(model.isBusy)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(NoopTheme.background)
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
