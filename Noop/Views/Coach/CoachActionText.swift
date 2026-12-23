import Foundation
import NoopCore

// Temporary: the history title of an action, until the core's `CoachAction.summary` replaces it.
extension CoachAction {
    var historyTitle: String {
        switch self {
        case .goals(let targets):
            String(localized: "Objectif : \(CoachWording.targets(targets))")
        case .weight(let kilograms, let date):
            [String(localized: "Poids : \(CoachWording.weight(kilograms))"), date.map(CoachWording.day)]
                .compactMap { $0 }.joined(separator: ", ")
        case .food(let text, let date, let time):
            [String(localized: "Aliments : \(text)"), date.map(CoachWording.day), time]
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
        }
    }

    private static func exercises(_ session: ManualSession) -> String {
        (session.exercises ?? []).map { "\n\($0.name) \($0.summary)" }.joined()
    }
}
