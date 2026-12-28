import NoopCore
import SwiftUI

/// What a proposal would change.
struct CoachProposalDetail: View {
    let proposal: CoachProposal
    let day: String

    @Environment(AppState.self) private var appState

    private var isPending: Bool { proposal.status == .pending }

    var body: some View {
        switch proposal.action {
        case .goals(let targets):
            CoachProposalTable(rows: goalRows(targets))
        case .weight(let kilograms, let date):
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                note(Text("Pour le \(CoachWording.day(date ?? day))"))
                CoachProposalTable(rows: [weightRow(kilograms, on: date ?? day)])
            }
        case .food(let text, let date, let meal):
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                line(text)
                if date != nil || meal != nil {
                    let when = [date.map(CoachWording.day), meal?.title].compactMap { $0 }.joined(separator: " · ")
                    note(Text("Pour : \(when)"))
                }
                note(Text("Vérifie les quantités et les calories avant de les ajouter."))
            }
        case .editFoods(let entries, let change):
            CoachFoodChangeList(entries: entries, change: change)
        case .deleteFoods(let entries):
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                ForEach(entries) { line(CoachWording.food($0)) }
            }
        case .deleteWeight(let entry):
            line("\(CoachWording.weight(entry.kilograms)), \(CoachWording.day(entry.date))")
        case .addSession(let session, let isEstimated):
            CoachSessionSummary(session: session, isEstimated: isEstimated)
        case .editSession(let before, let after):
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                note(Text("Avant : \(CoachWording.session(before))"))
                CoachSessionSummary(session: after, isEstimated: false)
            }
        case .deleteSession(let session):
            line(CoachWording.session(session))
        case .journal(let date, let habits, let notes):
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                note(Text("Pour le \(CoachWording.day(date))"))
                ForEach(CoachWording.habits(habits), id: \.self) { line($0) }
                if let notes { line(notes) }
            }
        case .remember(let category, let content):
            memory(category, content)
        case .forget(let item):
            memory(item.category, item.content)
        case .addAlarm(let alarm):
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                line(alarm.label.isEmpty ? alarm.formattedTime : "\(alarm.formattedTime) · \(alarm.label)")
                note(Text(alarm.repeatSummaryFR))
            }
        case .toggleAlarm(let alarm, let isEnabled):
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                line(alarm.label.isEmpty ? alarm.formattedTime : "\(alarm.formattedTime) · \(alarm.label)")
                note(Text(isEnabled ? "Sera activée et armée sur le WHOOP" : "Sera désactivée"))
            }
        case .deleteAlarm(let alarm):
            line(alarm.label.isEmpty ? alarm.formattedTime : "\(alarm.formattedTime) · \(alarm.label)")
        case .stepGoal(let steps):
            if let steps {
                line(String(localized: "\(steps) pas par jour"))
            } else {
                line(String(localized: "Revenir aux pas habituels"))
            }
        }
    }

    private func line(_ text: String) -> some View {
        Text(verbatim: text)
            .monospacedDigit()
            .foregroundStyle(NoopTheme.textPrimary)
    }

    private func note(_ text: Text) -> some View {
        text
            .font(.subheadline)
            .foregroundStyle(NoopTheme.textSecondary)
    }

    private func memory(_ category: CoachMemoryCategory, _ content: String) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Label(category.label, systemImage: category.sfSymbol)
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
            line(content)
        }
        .accessibilityElement(children: .combine)
    }

    /// The goal it would replace. Once decided, the comparison no longer makes sense.
    private func goalRows(_ targets: MacroTargets) -> [CoachProposalTable.Row] {
        let current = isPending ? appState.nutrition.goal(on: day)?.targets : nil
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

    private func weightRow(_ kilograms: Double, on date: String) -> CoachProposalTable.Row {
        let last = isPending ? appState.weights.last { $0.date <= date } : nil
        return CoachProposalTable.Row(
            name: String(localized: "Poids (kg)"), unit: "kg", before: last?.kilograms, after: kilograms, decimals: 1
        )
    }
}
