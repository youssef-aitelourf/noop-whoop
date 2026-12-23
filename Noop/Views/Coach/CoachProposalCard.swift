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
    @State private var isSaving = false
    @State private var failure: String?
    @State private var foods: SentenceProposalModel?
    @State private var isEditing = false

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                detail
                decision
                if let failure {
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
        }
    }

    // MARK: - What would change

    @ViewBuilder
    private var detail: some View {
        switch proposal.action {
        case .goals(let targets):
            CoachProposalTable(rows: goalRows(targets))
        case .weight(let kilograms, _):
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                Text("Pour le \(NoopTheme.formatShortDate(day))")
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
                CoachProposalTable(rows: [weightRow(kilograms)])
            }
        case .food(let text, _, _):
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                Text(verbatim: text)
                    .foregroundStyle(NoopTheme.textPrimary)
                Text("Vérifie les quantités et les calories avant de les ajouter.")
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
    }

    /// The goal it would replace. Once decided, the comparison no longer makes sense.
    private func goalRows(_ targets: MacroTargets) -> [CoachProposalTable.Row] {
        let current = proposal.status == .pending ? appState.nutrition.goal(on: day)?.targets : nil
        let macros = Macro.allCases.map { macro in
            CoachProposalTable.Row(
                macro: macro, name: macro.title, unit: "g",
                before: current.map { macro.grams(in: $0) }, after: macro.grams(in: targets)
            )
        }
        let calories = CoachProposalTable.Row(
            name: String(localized: "Calories"), unit: "kcal", before: current?.kcal, after: targets.kcal
        )
        return macros + [calories]
    }

    private func weightRow(_ kilograms: Double) -> CoachProposalTable.Row {
        let last = proposal.status == .pending ? appState.weights.last { $0.date <= day } : nil
        return CoachProposalTable.Row(
            name: String(localized: "Poids (kg)"), unit: "kg", before: last?.kilograms, after: kilograms, decimals: 1
        )
    }

    // MARK: - Decision

    /// A goal is saved on the account: without a session it cannot be.
    private var isSessionOver: Bool {
        guard case .goals = proposal.action else { return false }
        return !appState.nutrition.isConnected || appState.nutrition.needsPassword
    }

    @ViewBuilder
    private var decision: some View {
        switch proposal.status {
        case .pending:
            VStack(spacing: NoopTheme.Space.xs) {
                if isSessionOver {
                    status("lock.fill", Text("Session terminée. Reconnecte-toi pour accepter."))
                    Button("Se reconnecter") { appState.showSettings = true }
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
                        .buttonStyle(.noopPrimary)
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
        // Foods are corrected on the verification screen.
        if case .food = proposal.action {
            refuseButton
        } else {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: NoopTheme.Space.xs))
                : AnyLayout(HStackLayout(spacing: NoopTheme.Space.xs))
            layout {
                Button("Modifier") {
                    failure = nil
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
        if case .food = proposal.action { "Vérifier" } else { "Accepter" }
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
        failure = nil
        if case .food(let text, _, _) = proposal.action {
            foods = SentenceProposalModel(sentence: text, date: day)
            return
        }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await appState.accept(proposal, in: message)
            } catch {
                failure = error.localizedDescription
                AccessibilityNotification.Announcement(error.localizedDescription).post()
            }
        }
    }
}
