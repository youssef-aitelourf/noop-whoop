import NoopCore
import SwiftUI

/// A change suggested by the coach, with the two buttons that decide it.
struct CoachProposalCard: View {
    let proposal: CoachProposal
    let message: CoachMessage

    /// The day of the coach message, not the day the card is accepted.
    private var day: String { LocalDay.key(for: message.timestamp) }

    @Environment(AppState.self) private var appState
    @State private var isSaving = false
    @State private var failure: String?
    @State private var foods: SentenceProposalModel?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
            detail
            decision
            if let failure {
                Text(verbatim: failure)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.recoveryYellow)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(NoopTheme.cardElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .sheet(item: $foods) { model in
            SentenceProposalView(model: model) {
                Task { try? await appState.accept(proposal, in: message) }
            }
            .statusToast()
        }
    }

    private var title: LocalizedStringKey {
        switch proposal.action {
        case .goals: "Nouvel objectif"
        case .weight: "Poids d'aujourd'hui"
        case .food: "Aliments à noter"
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch proposal.action {
        case .goals(let targets):
            VStack(alignment: .leading, spacing: 4) {
                line(String(localized: "Calories"), targets.kcal.kcalText, current?.kcal.kcalText)
                ForEach(Macro.allCases) { macro in
                    line(macro.title, macro.grams(in: targets).gramsText, current.map { macro.grams(in: $0).gramsText })
                }
            }
        case .weight(let kilograms):
            line(String(localized: "Poids"), VitalsTile.weight.format(kilograms), nil)
        case .food(let text):
            Text(verbatim: text)
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
        }
    }

    /// The goal it would replace. Once decided, the comparison no longer makes sense.
    private var current: MacroTargets? {
        proposal.status == .pending ? appState.nutrition.goal(on: day)?.targets : nil
    }

    private func line(_ name: String, _ value: String, _ before: String?) -> some View {
        DetailRow(
            name: name,
            value: value,
            remark: before.flatMap { $0 == value ? nil : String(localized: "au lieu de \($0)") }
        )
    }

    @ViewBuilder
    private var decision: some View {
        switch proposal.status {
        case .pending:
            HStack(spacing: 8) {
                Button {
                    accept()
                } label: {
                    Text(acceptTitle)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .filledButtonLabel()
                }
                .buttonStyle(.borderedProminent)
                Button {
                    appState.refuse(proposal, in: message)
                } label: {
                    Text("Refuser")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.bordered)
                .tint(NoopTheme.textSecondary)
            }
            .font(.subheadline)
            .disabled(isSaving)
        case .accepted: outcome("Accepté")
        case .refused: outcome("Refusé")
        }
    }

    private var acceptTitle: LocalizedStringKey {
        if case .food = proposal.action { "Vérifier" } else { "Accepter" }
    }

    private func outcome(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(NoopTheme.textSecondary)
    }

    private func accept() {
        failure = nil
        if case .food(let text) = proposal.action {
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
            }
        }
    }
}
