import Foundation
import XCTest
@testable import NoopCore

final class CoachActionTests: XCTestCase {
    private static let paris = TimeZone(identifier: "Europe/Paris")!
    private static let yesterday = "2026-12-22"
    private static let today = "2026-12-23"

    private static func instant(_ date: String, _ time: String) -> Date {
        CoachActionContext(timeZone: paris).instant(date: date, time: time)!
    }

    private static func entry(_ name: String, brand: String? = nil, date: String = yesterday, at time: String = "12:00") -> NutritionEntry {
        NutritionEntry(
            id: UUID(), date: date, meal: .lunch, eatenAt: instant(date, time), foodId: name, foodName: name, brand: brand,
            source: .ciqual, quantity: 100, portionLabel: "g", grams: 100, nutrients: .zero, per100: .zero
        )
    }

    private let foods = [
        entry("Lait", brand: "Lactel"), entry("Muesli", brand: "Bjorg"), entry("Noix de cajou"), entry("Pain"),
        entry("Philadelphia"), entry("Skyr"), entry("Miel"), entry("Riz"), entry("Poulet"),
    ]
    private let session = ManualSession(
        date: yesterday, sportId: 45, start: instant(yesterday, "18:00"), minutes: 60, steps: 120,
        exercises: [SessionExercise(name: "Squat", sets: 3, reps: "8")], note: "jambes"
    )
    private let weight = WeightEntry(date: yesterday, kilograms: 75)
    private let memory = CoachMemoryItem(category: .injury, content: "Genou droit")

    private func context(account: Bool = true, journal: Bool = true, now: String = "14:30") -> CoachActionContext {
        CoachActionContext(
            now: Self.instant(Self.today, now), timeZone: Self.paris, hasAccount: account, isJournalEnabled: journal,
            foods: foods, sessions: [session], weights: [weight], memory: [memory]
        )
    }

    private func actions(_ json: String, _ context: CoachActionContext? = nil) -> [CoachAction] {
        CoachActionParser.split("<action>\(json)</action>", context: context ?? self.context()).actions
    }

    // MARK: The user's two requests

    func testFoodsMovedToThreeMeals() {
        let answer = CoachActionParser.split("""
        Je change les repas de tes aliments d'hier.
        <action>{"type":"edit_food","items":["F1","F2","F3"],"meal":"breakfast"}</action>
        <action>{"type":"edit_food","items":["F4","F5","F6","F7"],"meal":"dîner","date":null}</action>
        <action>{"type":"edit_food","items":"F8, F9","meal":"snack"}</action>
        """, context: context())
        XCTAssertEqual(answer.text, "Je change les repas de tes aliments d'hier.")
        XCTAssertEqual(answer.actions, [
            .editFoods(Array(foods[0..<3]), change: CoachFoodChange(meal: .breakfast)),
            .editFoods(Array(foods[3..<7]), change: CoachFoodChange(meal: .dinner)),
            .editFoods(Array(foods[7...]), change: CoachFoodChange(meal: .snack)),
        ])
        XCTAssertEqual(answer.actions.first?.summary, "3 aliments, petit-déjeuner : Lait, Muesli, Noix de cajou")
    }

    func testStrengthSessionOfThisMorning() throws {
        let action = try XCTUnwrap(actions("""
        {"type":"session","sport":"musculation","date":"2026-12-23","time":"9:00","minutes":"60","exercises":[
        {"name":"Développé incliné haltères","sets":4,"reps":8,"kilograms":"lourd"},
        {"name":"Tirage vertical","sets":"4","reps":"8"},
        {"name":"Développé militaire","sets":3,"reps":"8-10","kilograms":null},
        {"name":"Élévations latérales","sets":3,"reps":"12","note":"superset"},
        {"name":"Curl","sets":3,"reps":"12","note":"superset","kilograms":"12,5"}]}
        """).first)
        guard case .addSession(let added, let isEstimated) = action else { return XCTFail("\(action)") }
        XCTAssertFalse(isEstimated)
        XCTAssertEqual(added.sportId, 45)
        XCTAssertEqual(added.date, Self.today)
        XCTAssertEqual(added.start, Self.instant(Self.today, "09:00"))
        XCTAssertEqual(added.minutes, 60)
        XCTAssertEqual(added.exercises?.count, 5)
        XCTAssertEqual(added.exercises?[0], SessionExercise(name: "Développé incliné haltères", sets: 4, reps: "8", note: "lourd"))
        XCTAssertEqual(added.exercises?[4].kilograms, 12.5)
        XCTAssertEqual(action.summary, "Musculation, 60 min, 5 exercices le 23/12")
    }

    func testReplyProposesWithoutNutritionContext() async {
        let snapshot = NoopAnalyticsEngine.buildSnapshot(
            dataset: SyntheticWhoopGenerator.generate(scenario: .balanced, seed: 1).dataset, journal: [:], scenario: .balanced
        )
        let actionContext = context()
        let message = await NoopCoachService().reply(
            userMessage: "Le lactel était au petit-déjeuner", history: [], snapshot: snapshot,
            selectedDate: snapshot.latestDay.date, apiKey: nil,
            server: { instructions, _ in
                XCTAssertTrue(instructions.contains("=== PROPOSITIONS ==="))
                XCTAssertTrue(instructions.contains("F1 déjeuner : Lait (Lactel), 100 g"), instructions)
                return CoachServerReply(text: #"<action>{"type":"edit_food","items":["F1"],"meal":"breakfast"}</action>"#, model: "a/b")
            },
            actions: actionContext
        )
        XCTAssertEqual(message.content, "Voici ma proposition.")
        XCTAssertEqual(message.proposals?.map(\.action), [.editFoods([foods[0]], change: CoachFoodChange(meal: .breakfast))])
    }

    // MARK: Session times

    private func added(_ fields: String, now: String = "14:30") -> (ManualSession, Bool)? {
        guard case .addSession(let session, let isEstimated)? = actions(#"{"type":"session","sport":45\#(fields)}"#, context(now: now)).first
        else { return nil }
        return (session, isEstimated)
    }

    func testMissingTimeAndDurationAreEstimated() {
        let past = added(#","date":"2026-12-22""#)
        XCTAssertEqual(past?.0.start, Self.instant(Self.yesterday, "18:00"))
        // "This morning", without a time; "?" is the placeholder of the instructions, copied as is.
        let morning = added(#","date":"\#(Self.yesterday)","moment":"morning","time":"?""#)
        XCTAssertEqual(morning?.0.start, Self.instant(Self.yesterday, "09:00"))
        XCTAssertEqual(morning?.1, true)
        XCTAssertEqual(past?.0.minutes, 60)
        XCTAssertEqual(past?.1, true)

        XCTAssertEqual(added("")?.0.start, Self.instant(Self.today, "13:30"))
        let justDone = added(#","time":"13:50""#)
        XCTAssertEqual(justDone?.0.minutes, 40)
        XCTAssertEqual(justDone?.1, true)
        XCTAssertNil(added(#","time":"14:00","minutes":60"#))
        XCTAssertNil(added(#","time":"18:00""#))
    }

    // MARK: Other actions

    func testEveryOtherAction() {
        XCTAssertEqual(actions(#"{"type":"weight","kilograms":"74,84","date":"2026-12-20"}"#), [.weight(74.8, date: "2026-12-20")])
        XCTAssertEqual(actions(#"{"type":"delete_weight","item":"W1"}"#), [.deleteWeight(weight)])
        XCTAssertEqual(
            actions(#"{"type":"food","foods":["2 œufs","pain"],"date":"2026-12-22","time":"20h30"}"#),
            [.food("2 œufs, pain", date: Self.yesterday, meal: .dinner)]
        )
        XCTAssertEqual(actions(#"{"type":"food","foods":"pain","time":"20h","meal":"snack"}"#), [.food("pain", meal: .snack)])
        XCTAssertEqual(actions(#"{"type":"food","foods":"pain","time":"?"}"#), [.food("pain")])
        XCTAssertEqual(actions(#"{"type":"delete_food","item":"f2"}"#), [.deleteFoods([foods[1]])])
        XCTAssertEqual(
            actions(#"{"type":"edit_food","items":["F1"],"meal":"Petit-déjeuner","grams":"250"}"#),
            [.editFoods([foods[0]], change: CoachFoodChange(meal: .breakfast, grams: 250))]
        )
        XCTAssertEqual(actions(#"{"type":"delete_session","items":["S1"]}"#), [.deleteSession(session)])
        let longer = ManualSession(
            id: session.id, date: session.date, sportId: 45, start: session.start, minutes: 75, steps: 120,
            exercises: session.exercises, note: "jambes"
        )
        XCTAssertEqual(
            actions(#"{"type":"edit_session","item":"S1","minutes":75,"exercises":[]}"#),
            [.editSession(before: session, after: longer)]
        )
        XCTAssertEqual(
            actions(#"{"type":"journal","date":"2026-12-22","habits":{"alcohol":true,"sauna":"non"}}"#),
            [.journal(date: Self.yesterday, habits: [.alcohol: true, .sauna: false], notes: nil)]
        )
        XCTAssertEqual(
            actions(#"{"type":"remember","category":"Objectif","content":" 80 kg "}"#), [.remember(.goal, "80 kg")]
        )
        XCTAssertEqual(actions(#"{"type":"forget","item":"M1"}"#), [.forget(memory)])
    }

    func testUnusableSuggestionsAreDropped() {
        let unusable = [
            #"{"type":"edit_food","items":["F1","F99"],"meal":"snack"}"#,
            #"{"type":"edit_food","items":["S1"],"meal":"snack"}"#,
            #"{"type":"edit_food","items":["F1"]}"#,
            #"{"type":"edit_food","items":["F1"],"meal":"lunch"}"#,
            #"{"type":"edit_food","items":["F1","F2"],"grams":50}"#,
            #"{"type":"edit_food","items":["F1"],"grams":0}"#,
            #"{"type":"edit_food","items":["F1"],"time":"10:00"}"#,
            #"{"type":"weight","kilograms":75,"date":"2026-12-24"}"#,
            #"{"type":"weight","kilograms":75,"date":"2025-12-21"}"#,
            #"{"type":"weight","kilograms":75,"date":"2026-11-31"}"#,
            #"{"type":"session","sport":"curling"}"#,
            #"{"type":"session","sport":45,"minutes":4}"#,
            #"{"type":"edit_session","item":"S1","minutes":60}"#,
            #"{"type":"journal","habits":{}}"#,
            #"{"type":"remember","content":" "}"#,
            #"{"type":"forget","item":"M2"}"#,
        ]
        for json in unusable {
            XCTAssertEqual(actions(json), [], json)
        }
    }

    func testAccountAndJournalAreRequired() {
        XCTAssertEqual(actions(#"{"type":"food","foods":"pain"}"#, context(account: false)), [])
        XCTAssertEqual(actions(#"{"type":"journal","habits":{"alcohol":true}}"#, context(journal: false)), [])
        XCTAssertEqual(actions(#"{"type":"weight","kilograms":75}"#, context(account: false)), [.weight(75)])
    }

    func testSixSuggestionsAtMost() {
        let reply = (1...8).map { #"<action>{"type":"weight","kilograms":7\#($0)}</action>"# }.joined()
        XCTAssertEqual(CoachActionParser.split(reply, context: context()).actions.count, 6)
    }

    // MARK: Prompt

    func testPromptOffersOnlyWhatIsUsable() {
        let empty = CoachActionPrompt.block(CoachActionContext())
        for type in ["food", "goals", "delete_weight", "edit_session", "journal", "forget"] {
            XCTAssertFalse(empty.contains("\"type\":\"\(type)\""), type)
        }
        XCTAssertTrue(empty.contains("\"type\":\"session\""))
        XCTAssertTrue(empty.contains("45 Musculation"))

        var full = context()
        full.recentDecisions = [.decision(.refused, proposalId: "p", action: .weight(75))]
        let block = CoachActionPrompt.block(full)
        XCTAssertTrue(block.contains("Maintenant : mercredi 2026-12-23, 14:30. Hier : 2026-12-22."), block)
        XCTAssertTrue(block.contains("S1 2026-12-22 18:00, 60 min, Musculation : Squat 3x8 (jambes)"), block)
        XCTAssertTrue(block.contains("W1 2026-12-22 75 kg"), block)
        XCTAssertTrue(block.contains("M1 [Blessure / Douleur] Genou droit"), block)
        XCTAssertTrue(block.contains("- refusée : Poids 75.0 kg"), block)
    }

    /// The rules are never cut, so the fullest lists must still leave room for measurements.
    func testFullListsFitInTheInstructions() {
        let long = String(repeating: "é", count: 500)
        let exercise = SessionExercise(name: String(long.prefix(80)), sets: 4, reps: "8-10", kilograms: 100, note: long)
        var full = context()
        full.foods = (0..<500).map { _ in Self.entry(long, brand: long) }
        full.sessions = (0..<30).map { _ in
            ManualSession(
                date: Self.yesterday, sportId: 48, start: session.start, minutes: 600,
                exercises: Array(repeating: exercise, count: 30), note: long
            )
        }
        full.weights = Array(repeating: weight, count: 30)
        full.memory = (0..<100).map { _ in CoachMemoryItem(category: .injury, content: long) }
        full.recentDecisions = (0..<10).map { _ in .decision(.accepted, proposalId: "p", action: .remember(.note, long)) }
        XCTAssertLessThan(CoachActionPrompt.block(full).unicodeScalars.count, 30_000)
    }

    func testEnglishPrompt() {
        AppLanguage.$override.withValue(.english) {
            let block = CoachActionPrompt.block(context())
            XCTAssertTrue(block.contains("=== SUGGESTIONS ==="))
            XCTAssertTrue(block.contains("Now: Wednesday 2026-12-23, 14:30."), block)
            XCTAssertFalse(block.contains("séance"), block)
        }
    }

    // MARK: Saved data

    func testDataOfThePreviousVersionStillDecodes() throws {
        let decoder = JSONDecoder()
        func action(_ json: String) throws -> CoachAction { try decoder.decode(CoachAction.self, from: Data(json.utf8)) }
        XCTAssertEqual(try action(#"{"weight":{"_0":74.8}}"#), .weight(74.8))
        XCTAssertEqual(try action(#"{"food":{"_0":"2 œufs"}}"#), .food("2 œufs"))
        // Meals had a time until 0.1.47.
        XCTAssertEqual(try action(#"{"food":{"_0":"2 œufs","time":"10:00"}}"#), .food("2 œufs"))
        XCTAssertEqual(try action(#"{"editFoods":{"_0":[],"change":{"time":"10:00"}}}"#), .editFoods([], change: CoachFoodChange()))
        let old = try decoder.decode(ManualSession.self, from: Data("""
        {"id":"6F1C2A52-0C1B-4B57-9E0B-2F6C2B7A9D11","date":"2026-12-20","sportId":45,"start":800000000,"minutes":50,"steps":0}
        """.utf8))
        XCTAssertNil(old.exercises)
        XCTAssertNil(old.note)
    }

    func testEveryActionAndHistoryLineSurvivesSaving() throws {
        let actions: [CoachAction] = [
            .goals(.initial), .weight(75, date: Self.today), .food("pain", date: Self.today, meal: .snack),
            .editFoods(foods, change: CoachFoodChange(date: Self.today, meal: .snack, grams: 10)),
            .deleteFoods(foods), .deleteWeight(weight), .addSession(session, isEstimated: true),
            .editSession(before: session, after: session), .deleteSession(session),
            .journal(date: Self.today, habits: [.alcohol: true], notes: "ok"), .remember(.goal, "80 kg"), .forget(memory),
        ]
        let data = try JSONEncoder().encode(actions)
        XCTAssertEqual(try JSONDecoder().decode([CoachAction].self, from: data), actions)

        let events = actions.map {
            CoachLogEvent.decision(.failed, proposalId: "p", action: $0, before: "avant", detail: "hors ligne")
        } + [CoachLogEvent.message(CoachMessage(role: .assistant, content: "Oui", proposals: actions.map { CoachProposal(action: $0) }))]
        XCTAssertEqual(try JSONDecoder().decode([CoachLogEvent].self, from: JSONEncoder().encode(events)), events)
        XCTAssertFalse(actions.contains { $0.summary.isEmpty })
    }
}
