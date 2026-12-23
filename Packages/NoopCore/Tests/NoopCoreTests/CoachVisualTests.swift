import Foundation
import XCTest
@testable import NoopCore

final class CoachVisualTests: XCTestCase {
    private func requests(_ json: String) -> [CoachVisualRequest] {
        CoachShowParser.split("Texte <show>\(json)</show>").requests
    }

    private func points(_ values: [Double?]) -> [TrendPoint] {
        let dates = TrendSeries.points(ending: "2026-12-23", count: values.count) { _ in nil }.map(\.date)
        return zip(dates, values).map { TrendPoint(date: $0, value: $1) }
    }

    private var data: CoachVisualData {
        CoachVisualData(
            series: [
                .recovery: points(Array(repeating: 60, count: 30)),
                .sleep: points(Array(repeating: nil, count: 29) + [7]),
                .strain: points(Array(repeating: 9, count: 29) + [nil]),
            ],
            ranges: [.recovery: 50...70],
            eatenToday: Nutrients(kcal: 500), targets: .initial
        )
    }

    private var snapshot: DashboardSnapshot {
        NoopAnalyticsEngine.buildSnapshot(
            dataset: SyntheticWhoopGenerator.generate(scenario: .balanced, seed: 42).dataset,
            journal: [:], scenario: .balanced
        )
    }

    // MARK: Parser

    func testEachType() {
        XCTAssertEqual(requests(#"{"type":"trend","metrics":["recovery","skin_temp"],"days":14}"#), [.trend([.recovery, .skinTemperature], days: 14)])
        XCTAssertEqual(requests(#"{"type":"figures","metrics":["net_carbs"]}"#), [.figures([.netCarbs])])
        XCTAssertEqual(requests(#"{"type":"macros"}"#), [.macros])
        XCTAssertEqual(
            requests(#"{"type":"plan","title":"Séance","steps":[{"label":"A","detail":"1"},{"label":"B"}]}"#),
            [.plan(title: "Séance", steps: [CoachPlanStep(label: "A", detail: "1"), CoachPlanStep(label: "B", detail: "")])]
        )
    }

    func testLimits() throws {
        XCTAssertEqual(requests(#"{"type":"trend","metrics":["hrv","rhr","sleep"],"days":20}"#), [.trend([.hrv, .rhr], days: 14)])
        XCTAssertEqual(requests(#"{"type":"trend","metrics":["hrv"],"days":365}"#), [.trend([.hrv], days: 30)])
        XCTAssertEqual(requests(#"{"type":"trend","metrics":["hrv"]}"#), [.trend([.hrv], days: 7)])
        XCTAssertEqual(
            requests(#"{"type":"figures","metrics":["hrv","hrv","rhr","sleep","steps","weight"]}"#),
            [.figures([.hrv, .rhr, .sleep, .steps])]
        )
        let long = String(repeating: "a", count: 100)
        let steps = Array(repeating: #"{"label":"\#(long)","detail":"\#(long)"}"#, count: 8).joined(separator: ",")
        guard case .plan(let title, let cut)? = requests(#"{"type":"plan","title":"\#(long)","steps":[\#(steps)]}"#).first
        else { return XCTFail("no plan") }
        XCTAssertEqual([title.count, cut.count, cut[0].label.count, cut[0].detail.count], [60, 6, 40, 80])
        XCTAssertEqual(requests(#"{"type":"plan","title":"T","steps":[{"label":"A"}]}"#), [])
    }

    func testUnusableTagsAreDropped() {
        for json in [
            #"{"type":"figures","metrics":["mood"]}"#, #"{"type":"trend","metrics":[]}"#, #"{"type":"pie"}"#,
            #"{"type":"plan","steps":[{"label":"A"},{"label":"B"}]}"#, "?",
        ] {
            let answer = CoachShowParser.split("Texte <show>\(json)</show>")
            XCTAssertEqual(answer.text, "Texte", json)
            XCTAssertEqual(answer.requests, [], json)
        }
        XCTAssertEqual(requests(#"{"type":"figures","metrics":["mood","hrv"]}"#), [.figures([.hrv])])
    }

    func testCutTagNeverShows() {
        let answer = CoachShowParser.split("Voilà.\n<show>{\"type\":\"tre")
        XCTAssertEqual(answer.text, "Voilà.")
        XCTAssertEqual(answer.requests, [])
    }

    func testMixedWithActionsInAnyOrder() {
        let show = #"<show>{"type":"macros"}</show>"#
        let action = #"<action>{"type":"weight","kilograms":75}</action>"#
        for reply in ["Un.\n\n\(show)\n\n\(action)\n\nDeux.", "Un.\n\n\(action)\n\n\(show)\n\nDeux."] {
            let proposed = CoachActionParser.split(reply, context: CoachActionContext())
            let shown = CoachShowParser.split(proposed.text)
            XCTAssertEqual(proposed.actions, [.weight(75)])
            XCTAssertEqual(shown.requests, [.macros])
            XCTAssertEqual(shown.text, "Un.\n\nDeux.")
        }
    }

    // MARK: Resolver

    func testResolving() {
        XCTAssertEqual(
            data.visual(for: .trend([.recovery, .sleep], days: 7)),
            .trend([.init(metric: .recovery, points: points(Array(repeating: 60, count: 7)))])
        )
        XCTAssertEqual(
            data.visual(for: .figures([.recovery, .strain, .hrv])),
            .figures([.init(metric: .recovery, value: 60, range: 50...70)])
        )
        XCTAssertEqual(data.visual(for: .macros), .macros(eaten: Nutrients(kcal: 500), targets: .initial))
    }

    func testMissingDataMeansNoVisual() {
        XCTAssertNil(data.visual(for: .trend([.sleep], days: 30)))
        XCTAssertNil(data.visual(for: .trend([.hrv], days: 7)))
        XCTAssertNil(data.visual(for: .figures([.strain])))
        XCTAssertNil(CoachVisualData().visual(for: .macros))
    }

    func testAtMostTwoVisualsAndUnusableOnesTakeNoPlace() {
        let drawn = data.visuals(for: [.figures([.hrv]), .macros, .figures([.sleep]), .figures([.recovery])])
        XCTAssertEqual(drawn, [
            .macros(eaten: Nutrients(kcal: 500), targets: .initial), .figures([.init(metric: .sleep, value: 7)]),
        ])
    }

    // MARK: Messages

    func testMessagesWithAndWithoutVisuals() throws {
        let message = CoachMessage(role: .assistant, content: "Oui", visuals: data.visuals(for: [.macros]))
        let encoded = try JSONEncoder().encode(message)
        XCTAssertEqual(try JSONDecoder().decode(CoachMessage.self, from: encoded), message)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        old["visuals"] = nil
        XCTAssertNil(try JSONDecoder().decode(CoachMessage.self, from: JSONSerialization.data(withJSONObject: old)).visuals)
    }

    func testReplyDrawsKeepsASentenceAndRemembers() async {
        let snapshot = snapshot
        let data = data
        let first = await NoopCoachService().reply(
            userMessage: "Bilan ?", history: [], snapshot: snapshot, selectedDate: snapshot.latestDay.date,
            apiKey: nil,
            server: { _, _ in CoachServerReply(text: #"<show>{"type":"figures","metrics":["recovery"]}</show>"#, model: "a/b") },
            visualData: data
        )
        XCTAssertEqual(first.content, "Regarde ci-dessous.")
        XCTAssertEqual(first.visuals?.count, 1)

        let turns = Turns()
        let second = await NoopCoachService().reply(
            userMessage: "Et ?", history: [CoachMessage(role: .user, content: "Bilan ?"), first],
            snapshot: snapshot, selectedDate: snapshot.latestDay.date, apiKey: nil,
            server: { _, sent in
                turns.value = sent
                return CoachServerReply(text: "Oui", model: "a/b")
            }
        )
        XCTAssertNil(second.visuals)
        XCTAssertTrue(turns.value[1].content.contains("[Affiché : chiffres du jour : récupération]"), turns.value[1].content)
    }

    // MARK: Instructions

    func testRulesAreSentWithoutNutritionAndNeverCut() async {
        let snapshot = snapshot
        let data = data
        let memory = [CoachMemoryItem(id: "m", category: .note, content: String(repeating: "x", count: 60_000), createdAt: Date())]
        for athleteMemory in [[], memory] {
            let sent = Turns()
            _ = await NoopCoachService().reply(
                userMessage: "Bilan ?", history: [], snapshot: snapshot, selectedDate: snapshot.latestDay.date,
                apiKey: nil, athleteMemory: athleteMemory,
                server: { instructions, _ in
                    sent.instructions = instructions
                    return CoachServerReply(text: "Oui", model: "a/b")
                },
                visualData: data
            )
            XCTAssertLessThanOrEqual(sent.instructions.unicodeScalars.count, CoachTurn.instructionsLimit)
            XCTAssertTrue(sent.instructions.contains("=== FORME DE LA RÉPONSE"))
            XCTAssertTrue(sent.instructions.contains("- recovery (récupération) : 30, dont le jour choisi, moyenne 30 jours"))
            XCTAssertTrue(sent.instructions.contains("Marche 30 minutes et couche-toi tôt."))
            // Without an account, only what lives on the iPhone can be changed.
            XCTAssertTrue(sent.instructions.contains("=== PROPOSITIONS ==="))
            XCTAssertFalse(sent.instructions.contains(#""type":"food""#))
        }
    }

    func testOnlyUsableToolsAreOffered() {
        let empty = CoachAnswerStyle.instructions(CoachVisualData())
        XCTAssertTrue(empty.contains(#""type":"plan""#))
        for type in ["trend", "figures", "macros"] { XCTAssertFalse(empty.contains("\"type\":\"\(type)\""), type) }
        let full = CoachAnswerStyle.instructions(data)
        for type in ["trend", "figures", "macros", "plan"] { XCTAssertTrue(full.contains("\"type\":\"\(type)\""), type) }
        XCTAssertFalse(full.contains("- hrv ("))
    }

    // MARK: Local engine

    func testLocalAnswersAreShortAndDrawn() async {
        let questions = [
            "Bilan", "Quelle séance ?", "À quelle heure me coucher ?", "Suis-je en surentraînement ?",
            "Quel impact ont mes habitudes ?",
        ]
        var series: [CoachMetric: [TrendPoint]] = [:]
        for metric in CoachMetric.allCases { series[metric] = points(Array(repeating: 10, count: 30)) }
        let data = CoachVisualData(series: series)
        for scenario in SyntheticScenario.allCases {
            let generated = SyntheticWhoopGenerator.generate(scenario: scenario, seed: 42)
            let snapshot = NoopAnalyticsEngine.buildSnapshot(
                dataset: generated.dataset, journal: generated.journal, scenario: scenario
            )
            for question in questions {
                let reply = await NoopCoachService().reply(
                    userMessage: question, history: [], snapshot: snapshot,
                    selectedDate: snapshot.latestDay.date, apiKey: nil, visualData: data
                )
                let words = reply.content.split { $0.isWhitespace }.filter { $0.contains { $0.isLetter || $0.isNumber } }
                XCTAssertLessThan(words.count, 60, reply.content)
                XCTAssertLessThanOrEqual(reply.content.prefix { $0 != "\n" }.split(separator: " ").count, 12, reply.content)
                XCTAssertFalse(reply.visuals?.isEmpty ?? true, question)
                XCTAssertLessThanOrEqual(reply.visuals?.count ?? 0, 2)
                XCTAssertFalse(reply.content.contains("#"))
                if ProcessInfo.processInfo.environment["PRINT_LOCAL"] != nil {
                    print("\(scenario) | \(question)\n\(reply.content)\n\(reply.visuals ?? [])\n".prefix(600))
                }
            }
        }
    }
}

private final class Turns: @unchecked Sendable {
    var value: [CoachTurn] = []
    var instructions = ""
}

final class CoachVisualWeightTests: XCTestCase {
    func testWeightFigureIsTheLastWeighIn() {
        let points = [TrendPoint(date: "2026-12-21", value: 74.5), TrendPoint(date: "2026-12-22", value: nil)]
        let data = CoachVisualData(series: [.weight: points, .hrv: points])
        XCTAssertEqual(data.visual(for: .figures([.weight, .hrv])), .figures([.init(metric: .weight, value: 74.5)]))
    }
}
