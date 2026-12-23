import NoopCore
import SwiftUI

/// The values of a proposal, to correct before accepting them. Closing saves nothing.
struct CoachProposalEditor: View {
    let proposal: CoachProposal
    let message: CoachMessage

    @Environment(AppState.self) private var appState

    var body: some View {
        switch proposal.action {
        case .addSession(let session, _):
            SessionEditorView(date: session.date, session: session) { edited in
                try await appState.accept(proposal, in: message, replacing: .addSession(edited, isEstimated: false))
            }
        case .editSession(let before, let after):
            SessionEditorView(date: after.date, session: after) { edited in
                try await appState.accept(proposal, in: message, replacing: .editSession(before: before, after: edited))
            }
        default:
            CoachValuesEditor(proposal: proposal, message: message)
        }
    }
}

private struct CoachValuesEditor: View {
    let proposal: CoachProposal
    let message: CoachMessage

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    /// Nil while the values cannot be saved.
    @State private var edited: CoachAction?
    @State private var isSaving = false
    @State private var failure: String?

    init(proposal: CoachProposal, message: CoachMessage) {
        self.proposal = proposal
        self.message = message
        _edited = State(initialValue: proposal.action)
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
        case .goals(let targets):
            CoachGoalFields(initial: targets, edited: $edited)
        case .weight(let kilograms, let date):
            CoachWeightFields(
                kilograms: kilograms, date: date ?? LocalDay.key(for: message.timestamp), edited: $edited
            )
        case .editFoods(let entries, let change):
            CoachFoodFields(entries: entries, change: change, edited: $edited)
        case .journal(let date, let habits, let notes):
            CoachJournalFields(date: date, habits: habits, notes: notes, edited: $edited)
        case .remember(let category, let content):
            CoachMemoryFields(category: category, content: content, edited: $edited)
        default:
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
