import Foundation
import NoopCore
import SwiftUI

extension AppState {
    /// What the coach may refer to and change. With the examples, nothing of my data can be edited or removed.
    func coachActionContext() async -> CoachActionContext {
        var hasAccount = nutrition.isConnected && !nutrition.needsPassword
        guard !showsExamples else { return CoachActionContext(hasAccount: hasAccount) }
        await history.load()

        let today = LocalDay.today
        let dates = (0 ..< 7).compactMap { NutritionStore.date(today, movedBy: -$0) }
        if hasAccount {
            // Together. Offline, the days kept on the iPhone stay.
            let loads = dates.map { date in Task { try? await nutrition.loadDay(date) } }
            for load in loads { _ = await load.value }
            hasAccount = nutrition.isConnected && !nutrition.needsPassword
        }
        let foods = hasAccount
            ? dates.flatMap { nutrition.days[$0]?.entries ?? [] }
            : []
        let lately = CoachPhoneData(weights: weights, sessions: sessions).recent(today: today)
        return CoachActionContext(
            hasAccount: hasAccount,
            isJournalEnabled: journalEnabled,
            foods: foods,
            sessions: Array(lately.sessions.sorted { $0.start > $1.start }.prefix(30)),
            weights: Array(lately.weights.sorted { $0.date > $1.date }.prefix(30)),
            memory: coachMemory,
            alarms: strapAlarms.alarms,
            recentDecisions: history.recentDecisions(10)
        )
    }

    // MARK: Proposals

    func accept(_ proposal: CoachProposal, in message: CoachMessage) async throws {
        try await accept(proposal, in: message, replacing: proposal.action)
    }

    /// The same, with the values the user corrected. Nothing happens for a proposal already decided or being saved.
    func accept(_ proposal: CoachProposal, in message: CoachMessage, replacing action: CoachAction) async throws {
        guard !applyingProposals.contains(proposal.id), isPending(proposal, in: message) else { return }
        // Read now: the conversation can be cleared while saving.
        let isFiled = coachMessages.contains { $0.id == message.id }
        let aboutExamples = isExample(message)
        let before = previousValue(of: action, in: message)
        applyingProposals.insert(proposal.id)
        defer { applyingProposals.remove(proposal.id) }
        proposalFailures[proposal.id] = nil

        func file(_ outcome: CoachLogEvent.Outcome, detail: String? = nil) {
            guard isFiled else { return }
            history.append(
                .decision(outcome, proposalId: proposal.id, action: action, before: before, detail: detail),
                on: message, isExample: aboutExamples
            )
        }
        do {
            try await apply(action, of: proposal, in: message)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            proposalFailures[proposal.id] = error.localizedDescription
            file(.failed, detail: error.localizedDescription)
            throw error
        }
        setStatus(.accepted, of: proposal, in: message, action: action)
        file(.accepted)
    }

    func refuse(_ proposal: CoachProposal, in message: CoachMessage) {
        guard !applyingProposals.contains(proposal.id), isPending(proposal, in: message) else { return }
        proposalFailures[proposal.id] = nil
        setStatus(.refused, of: proposal, in: message)
        guard coachMessages.contains(where: { $0.id == message.id }) else { return }
        history.append(
            .decision(.refused, proposalId: proposal.id, action: proposal.action),
            on: message, isExample: isExample(message)
        )
    }

    /// A food to note that the verification screen could not save.
    func coachFoodsFailed(_ proposal: CoachProposal, in message: CoachMessage, detail: String) {
        guard coachMessages.contains(where: { $0.id == message.id }) else { return }
        history.append(
            .decision(.failed, proposalId: proposal.id, action: proposal.action, detail: detail),
            on: message, isExample: isExample(message)
        )
    }

    private func isPending(_ proposal: CoachProposal, in message: CoachMessage) -> Bool {
        let current = (coachMessages + sampleCoachMessages).first { $0.id == message.id }?
            .proposals?.first { $0.id == proposal.id }
        return (current ?? proposal).status == .pending
    }

    private func setStatus(
        _ status: CoachProposal.Status, of proposal: CoachProposal, in message: CoachMessage, action: CoachAction? = nil
    ) {
        func change(_ messages: inout [CoachMessage]) -> Bool {
            guard let place = messages.firstIndex(where: { $0.id == message.id }),
                  let index = messages[place].proposals?.firstIndex(where: { $0.id == proposal.id })
            else { return false }
            messages[place].proposals?[index].status = status
            if let action { messages[place].proposals?[index].action = action }
            return true
        }
        if change(&coachMessages) { persist() } else { _ = change(&sampleCoachMessages) }
    }

    // MARK: History

    /// What was said about the examples never leaves the iPhone.
    func isExample(_ message: CoachMessage) -> Bool {
        showsExamples || message.timestamp < realDataSince ?? .distantPast
    }

    func syncCoachHistory() {
        Task {
            await history.load()
            history.backfill(coachMessages) { isExample($0) }
            history.synchronize()
        }
    }
}
