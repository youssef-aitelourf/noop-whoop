#if DEBUG
import Foundation
import NoopCore

/// Cards to look at without the AI. The foods do not exist: accepting a change to them fails.
@MainActor
enum CoachProposalSamples {
    static func messages() -> [CoachMessage] {
        let today = LocalDay.today
        let yesterday = NutritionStore.date(today, movedBy: -1) ?? today
        let foods: [(names: [String], time: String)] = [
            (["Lactel", "Bjorg", "Noix de cajou"], "10:00"),
            (["Pain complet", "Philadelphia", "Skyr", "Miel"], "14:00"),
            (["Riz", "Poulet"], "21:00"),
        ]
        let edits = foods.map { group in
            CoachProposal(action: .editFoods(
                group.names.compactMap { entry($0, on: yesterday) }, change: CoachFoodChange(time: group.time)
            ))
        }
        let session = ManualSession(
            date: today, sportId: 45, start: CoachClock.date(today, "08:00") ?? Date(), minutes: 60,
            exercises: [
                SessionExercise(name: "Développé incliné haltères", sets: 4, reps: "8", kilograms: 30, note: "lourd"),
                SessionExercise(name: "Tirage vertical", sets: 4, reps: "8"),
                SessionExercise(name: "Développé militaire", sets: 3, reps: "8-10", kilograms: 22.5),
                SessionExercise(name: "Curl biceps", sets: 3, reps: "12", kilograms: 14),
                SessionExercise(name: "Dips", sets: 3, reps: "max"),
            ]
        )
        return [
            CoachMessage(role: .assistant, content: "Exemple : trois changements d'heure.", proposals: edits),
            CoachMessage(
                role: .assistant, content: "Exemple : une séance de musculation.",
                proposals: [CoachProposal(action: .addSession(session, isEstimated: true))]
            ),
        ]
    }

    private static func entry(_ name: String, on day: String) -> NutritionEntry? {
        let nutrients = #"{"kcal":100,"protein":5,"net_carbs":10,"netCarbs":10,"fat":3,"alcohol":0}"#
        let eatenAt = (CoachClock.date(day, "14:50") ?? Date()).timeIntervalSinceReferenceDate
        let json = """
        {"id":"\(UUID().uuidString)","date":"\(day)","meal":"lunch","eatenAt":\(eatenAt),"foodId":"sample",\
        "foodName":"\(name)","source":"custom","quantity":100,"portionLabel":"g","grams":100,\
        "nutrients":\(nutrients),"per100":\(nutrients)}
        """
        return try? JSONDecoder().decode(NutritionEntry.self, from: Data(json.utf8))
    }
}
#endif
