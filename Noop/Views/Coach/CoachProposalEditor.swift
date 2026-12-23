import NoopCore
import SwiftUI

/// The values of a proposal, to correct before accepting them. Closing saves nothing.
struct CoachProposalEditor: View {
    let proposal: CoachProposal
    let message: CoachMessage

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var targets: MacroTargets
    @State private var weightText: String
    @State private var isSaving = false
    @State private var failure: String?
    @FocusState private var isWeightFocused: Bool

    init(proposal: CoachProposal, message: CoachMessage) {
        self.proposal = proposal
        self.message = message
        var targets = MacroTargets.initial
        var weightText = ""
        switch proposal.action {
        case .goals(let proposed): targets = proposed
        case .weight(let kilograms, _): weightText = kilograms.appFormatted(decimals: 1)
        case .food: break
        }
        _targets = State(initialValue: targets)
        _weightText = State(initialValue: weightText)
    }

    /// Nil while the values cannot be saved.
    private var edited: CoachAction? {
        switch proposal.action {
        case .goals: targets.kcal > 0 ? .goals(targets) : nil
        case .weight: WeightLog.parse(weightText).map(CoachAction.weight)
        case .food: nil
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                    fields
                    if let failure {
                        FormMessage(text: failure)
                    }
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                SettingsButton(title: "Accepter", isProminent: true, isBusy: isSaving, action: save)
                    .disabled(edited == nil || isSaving)
                    .noopActionBar()
            }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Modifier")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                        .disabled(isSaving)
                }
            }
        }
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(isSaving)
    }

    @ViewBuilder
    private var fields: some View {
        switch proposal.action {
        case .goals:
            MacroGoalEditor(targets: $targets)
            if targets.kcal <= 0 {
                FormMessage(text: String(localized: "Choisis au moins quelques grammes."))
            }
        case .weight:
            HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xs) {
                TextField("Poids", text: $weightText)
                    .keyboardType(.decimalPad)
                    .focused($isWeightFocused)
                    .font(.largeTitle.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                    .noopField(isFocused: isWeightFocused)
                    .accessibilityLabel("Poids en kilogrammes")
                Text(verbatim: "kg")
                    .font(.title3)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .accessibilityHidden(true)
            }
            if edited == nil {
                FormMessage(text: String(localized: "Entre un poids entre 30 et 300 kg."))
            }
        case .food:
            EmptyView()
        }
    }

    private func save() {
        guard let edited, !isSaving else { return }
        isSaving = true
        failure = nil
        Task {
            defer { isSaving = false }
            do {
                try await appState.accept(proposal, in: message, replacing: edited)
                dismiss()
            } catch {
                failure = error.localizedDescription
                AccessibilityNotification.Announcement(error.localizedDescription).post()
            }
        }
    }
}
