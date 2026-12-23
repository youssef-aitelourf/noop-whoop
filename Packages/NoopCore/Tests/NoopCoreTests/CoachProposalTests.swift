import XCTest
@testable import NoopCore

final class CoachProposalTests: XCTestCase {
    private let context = CoachActionContext(hasAccount: true)

    func testProposalIsSeparatedFromTheText() {
        let reply = """
        Tu manques de protéines ces jours-ci.
        <action>{"type":"goals","protein":160,"net_carbs":200,"fat":70}</action>
        """
        let answer = CoachActionParser.split(reply, context: context)
        XCTAssertEqual(answer.text, "Tu manques de protéines ces jours-ci.")
        XCTAssertEqual(answer.actions, [.goals(MacroTargets(protein: 160, netCarbs: 200, fat: 70))])
    }

    func testWeightAndFood() {
        let answer = CoachActionParser.split("""
        Noté.<action>{"type":"weight","kilograms":74.84}</action>
        <action> {"type":"food","foods":" 2 œufs "} </action>
        """, context: context)
        XCTAssertEqual(answer.text, "Noté.")
        XCTAssertEqual(answer.actions, [.weight(74.8), .food("2 œufs")])
    }

    func testUnusableProposalsAreDropped() {
        let unusable = [
            #"{"type":"goals","protein":160}"#, #"{"type":"goals","protein":-1,"net_carbs":1,"fat":1}"#,
            #"{"type":"goals","protein":0,"net_carbs":0,"fat":0}"#, #"{"type":"weight","kilograms":7}"#,
            #"{"type":"weight"}"#, #"{"type":"food","foods":" "}"#, #"{"type":"delete"}"#, "?",
        ]
        for json in unusable {
            let answer = CoachActionParser.split("Texte <action>\(json)</action>", context: context)
            XCTAssertEqual(answer.text, "Texte", json)
            XCTAssertEqual(answer.actions, [], json)
        }
    }

    func testCutAnswerShowsNoTag() {
        let answer = CoachActionParser.split("Voilà.\n<action>{\"type\":\"goa", context: context)
        XCTAssertEqual(answer.text, "Voilà.")
        XCTAssertEqual(answer.actions, [])
    }

    func testOldConversationsStillOpen() throws {
        let message = CoachMessage(role: .assistant, content: "Bonjour", proposals: [CoachProposal(action: .weight(75))])
        let data = try JSONEncoder().encode(message)
        XCTAssertEqual(try JSONDecoder().decode(CoachMessage.self, from: data), message)

        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["proposals"] = nil
        let decoded = try JSONDecoder().decode(CoachMessage.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(decoded.proposals)
    }

    func testEmptyDaysAreNotReadAsFasting() {
        let nutrition = CoachNutritionContext(
            today: "2026-12-22", targets: .initial,
            days: [
                NutritionDayTotals(date: "2026-12-21", totals: .zero, goal: nil, entryCount: 0),
                NutritionDayTotals(date: "2026-12-22", totals: Nutrients(kcal: 640, protein: 40), goal: nil, entryCount: 2),
            ],
            todayEntries: [], burnedToday: .estimated(resting: 800, daily: 100, steps: 100, sport: 0), weightKilograms: 75
        )
        XCTAssertTrue(nutrition.promptBlock.contains("2030 kcal"))
        XCTAssertTrue(nutrition.promptBlock.contains("2026-12-21 : rien de noté"))
        XCTAssertTrue(nutrition.promptBlock.contains("Aujourd'hui, noté jusqu'ici : 640 kcal"))
        XCTAssertTrue(nutrition.promptBlock.contains("1000 kcal (estimées)"))
    }
}
