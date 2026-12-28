import Foundation
import NoopCore

// The history shows every value, where `CoachAction.summary` keeps one line.
extension CoachAction {
    var historyTitle: String {
        switch self {
        case .goals(let targets):
            String(localized: "Objectif : \(CoachWording.targets(targets))")
        case .weight(let kilograms, let date):
            [String(localized: "Poids : \(CoachWording.weight(kilograms))"), date.map(CoachWording.day)]
                .compactMap { $0 }.joined(separator: ", ")
        case .food(let text, let date, let meal):
            [String(localized: "Aliments : \(text)"), date.map(CoachWording.day), meal?.title]
                .compactMap { $0 }.joined(separator: ", ")
        case .editFoods(let entries, let change):
            String(localized: "Aliments modifiés") + "\n" + entries.map { entry in
                let changes = CoachWording.changes(CoachFoodEdit(entry, change))
                    .map { "\($0.before) → \($0.after)" }.joined(separator: ", ")
                return "\(entry.foodName) : \(changes)"
            }
            .joined(separator: "\n")
        case .deleteFoods(let entries):
            String(localized: "Aliments supprimés") + "\n" + entries.map(\.foodName).joined(separator: ", ")
        case .deleteWeight(let entry):
            String(localized: "Pesée supprimée") + ", \(CoachWording.day(entry.date))"
        case .addSession(let session, _):
            String(localized: "Séance ajoutée") + "\n" + CoachWording.session(session) + Self.exercises(session)
        case .editSession(_, let after):
            String(localized: "Séance modifiée") + "\n" + CoachWording.session(after) + Self.exercises(after)
        case .deleteSession:
            String(localized: "Séance supprimée")
        case .journal(let date, let habits, let notes):
            ([String(localized: "Journal du \(CoachWording.day(date))")] + CoachWording.habits(habits)
                + [notes].compactMap { $0 }).joined(separator: "\n")
        case .remember(let category, let content):
            String(localized: "Mémoire : \(category.label)") + "\n" + content
        case .forget(let item):
            String(localized: "Note oubliée : \(item.category.label)")
        case .addAlarm(let alarm):
            String(localized: "Alarme ajoutée : \(alarm.formattedTime) (\(alarm.repeatSummaryFR))")
        case .toggleAlarm(let alarm, let isEnabled):
            isEnabled
                ? String(localized: "Alarme activée : \(alarm.formattedTime)")
                : String(localized: "Alarme désactivée : \(alarm.formattedTime)")
        case .deleteAlarm(let alarm):
            String(localized: "Alarme supprimée : \(alarm.formattedTime)")
        case .stepGoal(let steps):
            steps.map { String(localized: "Objectif de pas : \($0) pas/jour") }
                ?? String(localized: "Objectif de pas : pas habituels")
        }
    }

    private static func exercises(_ session: ManualSession) -> String {
        (session.exercises ?? []).map { "\n\($0.name) \($0.summary)" }.joined()
    }
}
