import NoopCore
import SwiftUI

/// A change suggested by the coach. Nothing is saved until the user touches a button.
struct CoachProposalCard: View {
    let proposal: CoachProposal
    let message: CoachMessage

    /// The day of the coach message, not the day the card is accepted.
    private var day: String { LocalDay.key(for: message.timestamp) }

    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var foods: SentenceProposalModel?
    @State private var isEditing = false

    private var isSaving: Bool { appState.applyingProposals.contains(proposal.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                CoachProposalDetail(proposal: proposal, day: day)
                decision
                if proposal.status == .pending, let failure = appState.proposalFailures[proposal.id] {
                    status("exclamationmark.triangle.fill", Text(verbatim: failure), color: NoopTheme.recoveryYellow)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopTile(outline: NoopTheme.textPrimary, padding: NoopTheme.Space.screen)

            if proposal.status == .pending {
                Text("Rien ne change tant que tu n'as pas accepté.")
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
        .noopFeedback(.success, trigger: proposal.status) { _, status in status == .accepted }
        .sheet(item: $foods) { model in
            SentenceProposalView(model: model) {
                Task { try? await appState.accept(proposal, in: message) }
            }
            .statusToast()
        }
        .sheet(isPresented: $isEditing) {
            CoachProposalEditor(proposal: proposal, message: message)
                .statusToast()
        }
    }

    private var title: LocalizedStringKey {
        switch proposal.action {
        case .goals: "Nouvel objectif"
        case .weight: "Nouveau poids"
        case .food: "Aliments à noter"
        case .editFoods(_, let change):
            switch (change.date != nil, change.meal != nil, change.grams != nil) {
            case (true, false, false): "Changer le jour"
            case (false, true, false): "Changer le repas"
            default: "Modifier les aliments"
            }
        case .deleteFoods: "Supprimer des aliments"
        case .deleteWeight: "Supprimer une pesée"
        case .addSession: "Nouvelle séance"
        case .editSession: "Modifier la séance"
        case .deleteSession: "Supprimer la séance"
        case .journal: "Journal"
        case .remember: "À retenir"
        case .forget: "Oublier"
        case .addAlarm: "Nouvelle alarme WHOOP"
        case .toggleAlarm(_, let isEnabled): isEnabled ? "Activer l'alarme" : "Désactiver l'alarme"
        case .deleteAlarm: "Supprimer l'alarme"
        case .stepGoal: "Objectif de pas"
        }
    }

    // MARK: - Decision

    /// What lives on the account cannot be saved without a session.
    private var isSessionOver: Bool {
        proposal.action.needsAccount && (!appState.nutrition.isConnected || appState.nutrition.needsPassword)
    }

    @ViewBuilder
    private var decision: some View {
        switch proposal.status {
        case .pending:
            VStack(spacing: NoopTheme.Space.xs) {
                // The answer above may sound as if it were done.
                if !isSaving, !isSessionOver {
                    status("clock", Text("En attente de ton accord"), color: NoopTheme.textSecondary)
                }
                if isSessionOver {
                    status("lock.fill", Text("Session terminée. Reconnecte-toi pour accepter."))
                    Button("Se reconnecter") { appState.openSettingsFromCoach() }
                        .buttonStyle(.noopPrimary)
                    refuseButton
                } else {
                    if isSaving {
                        HStack(spacing: NoopTheme.Space.xs) {
                            ProgressView()
                            Text("Enregistrement…")
                                .foregroundStyle(NoopTheme.textSecondary)
                        }
                    }
                    Button(acceptTitle, action: accept)
                        .buttonStyle(NoopButtonStyle(kind: proposal.action.isDeletion ? .destructive : .primary))
                    secondaryButtons
                }
            }
            .disabled(isSaving)
        case .accepted:
            status("checkmark.circle.fill", Text("Accepté"))
        case .refused:
            status("xmark.circle", Text("Refusé"))
        }
    }

    @ViewBuilder
    private var secondaryButtons: some View {
        if !proposal.action.isEditable {
            refuseButton
        } else {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: NoopTheme.Space.xs))
                : AnyLayout(HStackLayout(spacing: NoopTheme.Space.xs))
            layout {
                Button("Modifier") {
                    appState.proposalFailures[proposal.id] = nil
                    isEditing = true
                }
                .buttonStyle(.noopSecondary)
                refuseButton
            }
        }
    }

    private var refuseButton: some View {
        Button("Refuser") { appState.refuse(proposal, in: message) }
            .buttonStyle(.noopSecondary)
    }

    private var acceptTitle: LocalizedStringKey {
        if proposal.action.isFoodToNote { return "Vérifier" }
        return proposal.action.isDeletion ? "Supprimer" : "Accepter"
    }

    private func status(_ symbol: String, _ text: Text, color: Color = NoopTheme.textPrimary) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xs) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            text
                .foregroundStyle(NoopTheme.textPrimary)
        }
        .font(.subheadline.weight(.semibold))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func accept() {
        if case .food(let text, let date, let meal) = proposal.action {
            let model = SentenceProposalModel(sentence: text, date: date ?? day, meal: meal)
            model.onFailure = { appState.coachFoodsFailed(proposal, in: message, detail: $0) }
            foods = model
            return
        }
        Task {
            do {
                try await appState.accept(proposal, in: message)
            } catch is CancellationError {
            } catch {
                AccessibilityNotification.Announcement(error.localizedDescription).post()
            }
        }
    }
}

/// Accepts several pending changes in order, stopping at the first failure.
struct CoachAcceptAllButton: View {
    let message: CoachMessage

    @Environment(AppState.self) private var appState
    @State private var isRunning = false

    /// Foods to note need their verification screen, deletions their own confirmation.
    private var pending: [CoachProposal] {
        let pending = (message.proposals ?? []).filter { $0.status == .pending }
        let isAllowed = pending.count >= 2
            && !pending.contains { $0.action.isDeletion || $0.action.isFoodToNote }
        return isAllowed ? pending : []
    }

    var body: some View {
        let proposals = pending
        if !proposals.isEmpty {
            let isSessionOver = proposals.contains { $0.action.needsAccount }
                && (!appState.nutrition.isConnected || appState.nutrition.needsPassword)
            Button("Tout accepter") {
                isRunning = true
                Task {
                    defer { isRunning = false }
                    for proposal in proposals {
                        do {
                            try await appState.accept(proposal, in: message)
                        } catch {
                            AccessibilityNotification.Announcement(error.localizedDescription).post()
                            break
                        }
                    }
                }
            }
            .buttonStyle(.noopPrimary)
            .disabled(isSessionOver || isRunning || proposals.contains { appState.applyingProposals.contains($0.id) })
        }
    }
}
