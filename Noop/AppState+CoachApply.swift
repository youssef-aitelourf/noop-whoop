import Foundation
import NoopCore

enum CoachApplyError: LocalizedError {
    case foodGone(String)
    case foodsGone
    case foodTooLarge(String)
    case sessionGone
    case weightGone
    case weightOutOfRange
    case memoryGone
    case alarmGone

    var errorDescription: String? {
        switch self {
        case .foodGone(let name): String(localized: "« \(name) » n'existe plus. Il a peut-être été supprimé.")
        case .foodsGone: String(localized: "Ces aliments ont déjà été supprimés ou déplacés.")
        case .foodTooLarge(let name): String(localized: "La quantité de « \(name) » est trop grande.")
        case .sessionGone: String(localized: "Cette séance n'existe plus.")
        case .weightGone: String(localized: "Cette pesée n'existe plus.")
        case .weightOutOfRange: String(localized: "Entre un poids entre 30 et 300 kg.")
        case .memoryGone: String(localized: "Cette note n'existe plus dans la mémoire.")
        case .alarmGone: String(localized: "Cette alarme n'existe plus.")
        }
    }
}

extension AppState {
    func apply(_ action: CoachAction, of proposal: CoachProposal, in message: CoachMessage) async throws {
        switch action {
        case .goals(let targets):
            try await nutrition.saveGoal(targets)
            showStatus(String(localized: "Objectif changé"))
        case .weight(let kilograms, let date):
            guard WeightLog.validRange.contains(kilograms) else { throw CoachApplyError.weightOutOfRange }
            saveWeight(kilograms, on: date ?? LocalDay.key(for: message.timestamp))
        case .deleteWeight(let entry):
            guard weights.contains(where: { $0.date == entry.date }) else { throw CoachApplyError.weightGone }
            deleteWeight(on: entry.date)
            showStatus(String(localized: "Pesée supprimée"))
        // Noted by the verification screen.
        case .food:
            break
        case .editFoods(let entries, let change):
            try await editFoods(entries, change)
        case .deleteFoods(let entries):
            try await deleteFoods(entries, proposalId: proposal.id)
        case .addSession(var session, _):
            if session.steps == 0 {
                session = session.counting(await StepCounter.steps(from: session.start, to: session.end))
            }
            saveSession(session)
        case .editSession(let before, var after):
            guard let current = sessions.first(where: { $0.id == before.id }) else { throw CoachApplyError.sessionGone }
            // The iPhone forgets old steps: keep the count while the times do not change.
            if current.start == after.start, current.minutes == after.minutes {
                after = after.counting(current.steps)
            } else {
                after = after.counting(await StepCounter.steps(from: after.start, to: after.end))
            }
            // A sync may have brought calories since the suggestion was made.
            saveSession(after.keepingAppleHealth(of: current))
        case .deleteSession(let session):
            guard sessions.contains(where: { $0.id == session.id }) else { throw CoachApplyError.sessionGone }
            deleteSession(id: session.id)
            showStatus(String(localized: "Séance supprimée"))
        case .journal(let date, let habits, let notes):
            let entry = journalEntries[date]
            saveJournal(
                date: date,
                habits: (entry?.habits ?? [:]).merging(habits) { _, new in new },
                notes: notes ?? entry?.notes ?? ""
            )
        case .remember(let category, let content):
            try saveMemory(category: category, content: content)
        case .forget(let item):
            guard coachMemory.contains(where: { $0.id == item.id }) else { throw CoachApplyError.memoryGone }
            try removeMemory(id: item.id)
        case .addAlarm(let alarm):
            saveStrapAlarm(alarm)
            showStatus(String(localized: "Alarme \(alarm.formattedTime) ajoutée"))
        case .toggleAlarm(let alarm, let isEnabled):
            guard var current = strapAlarms.alarms.first(where: { $0.id == alarm.id }) else {
                throw CoachApplyError.alarmGone
            }
            current.isEnabled = isEnabled
            saveStrapAlarm(current)
            showStatus(isEnabled ? String(localized: "Alarme \(current.formattedTime) activée") : String(localized: "Alarme \(current.formattedTime) désactivée"))
        case .deleteAlarm(let alarm):
            guard strapAlarms.alarms.contains(where: { $0.id == alarm.id }) else {
                throw CoachApplyError.alarmGone
            }
            deleteStrapAlarm(id: alarm.id)
            showStatus(String(localized: "Alarme supprimée"))
        case .stepGoal(let steps):
            setStepGoal(steps)
            showStatus(String(localized: "Objectif de pas enregistré"))
        }
    }

    /// Stops at the first failure. Trying again only sends the same values once more.
    private func editFoods(_ entries: [NutritionEntry], _ change: CoachFoodChange) async throws {
        let edits = entries.map { CoachFoodEdit($0, change) }
        if let large = edits.first(where: { $0.changesGrams && ($0.grams > 5000 || $0.quantity > 10_000) }) {
            throw CoachApplyError.foodTooLarge(large.entry.foodName)
        }
        for edit in edits {
            guard let patch = edit.patch else { continue }
            do {
                try await nutrition.update(edit.entry, with: patch)
            } catch NoopServerError.refused(status: 404, _) {
                throw CoachApplyError.foodGone(edit.entry.foodName)
            }
        }
        showStatus(String(localized: "Aliments modifiés"))
    }

    private func deleteFoods(_ entries: [NutritionEntry], proposalId: String) async throws {
        // Only on a first try: after a failed one, foods already gone are expected.
        if !attemptedDeletions.contains(proposalId) {
            for date in Set(entries.map(\.date)) { try await nutrition.loadDay(date) }
            let allGone = entries.allSatisfy { entry in
                nutrition.days[entry.date].map { day in !day.entries.contains { $0.id == entry.id } } ?? false
            }
            if allGone { throw CoachApplyError.foodsGone }
            attemptedDeletions.insert(proposalId)
        }
        for entry in entries { try await nutrition.delete(entry) }
        showStatus(String(localized: "Aliments supprimés"))
    }

    /// What a changed or removed value was, in words.
    func previousValue(of action: CoachAction, in message: CoachMessage) -> String? {
        switch action {
        case .goals:
            return nutrition.goal(on: LocalDay.today).map { CoachWording.targets($0.targets) }
        case .weight(_, let date):
            let day = date ?? LocalDay.key(for: message.timestamp)
            return weights.first { $0.date == day }.map { CoachWording.weight($0.kilograms) }
        case .deleteWeight(let entry):
            return CoachWording.weight(entry.kilograms)
        case .editFoods(let entries, _), .deleteFoods(let entries):
            return entries.map(CoachWording.food).joined(separator: "\n")
        case .editSession(let before, _):
            return CoachWording.session(before)
        case .deleteSession(let session):
            return CoachWording.session(session)
        case .journal(let date, let habits, let notes):
            guard let entry = journalEntries[date] else { return nil }
            var lines = CoachWording.habits(entry.habits.filter { habits[$0.key] != nil })
            if notes != nil, !entry.notes.isEmpty { lines.append(entry.notes) }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        case .forget(let item):
            return item.content
        case .toggleAlarm(let alarm, _), .deleteAlarm(let alarm):
            return "\(alarm.formattedTime) (\(alarm.repeatSummaryFR))"
        case .stepGoal:
            return stepGoal.map { "\($0) pas" }
        case .food, .addSession, .remember, .addAlarm:
            return nil
        }
    }
}

extension ManualSession {
    var end: Date { start.addingTimeInterval(Double(minutes) * 60) }

    func counting(_ steps: Int) -> ManualSession {
        var session = self
        session.steps = steps
        return session
    }
}
