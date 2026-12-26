import Foundation
import XCTest
@testable import NoopCore

final class CoachServerTests: XCTestCase {
    private var client: NoopServerClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ServerStub.self]
        return NoopServerClient(
            baseURL: URL(string: "https://noop.example.com")!, token: "t", session: URLSession(configuration: configuration)
        )
    }

    private var snapshot: DashboardSnapshot {
        NoopAnalyticsEngine.buildSnapshot(
            dataset: SyntheticWhoopGenerator.generate(scenario: .balanced, seed: 42).dataset,
            journal: [:], scenario: .balanced
        )
    }

    private var nutrition: CoachNutritionContext {
        CoachNutritionContext(
            today: "2026-12-23", targets: .initial,
            days: [NutritionDayTotals(
                date: "2026-12-23", totals: Nutrients(kcal: 66.2, protein: 12.5), goal: nil, entryCount: 1
            )],
            todayEntries: [], burnedToday: nil, weightKilograms: nil
        )
    }

    private func reply(
        _ question: String = "Bilan ?", history: [CoachMessage] = [],
        nutrition: CoachNutritionContext? = nil, page: AppPage? = nil, server: @escaping CoachServerRoute
    ) async -> CoachMessage {
        let snapshot = snapshot
        return await NoopCoachService().reply(
            userMessage: question, history: history, snapshot: snapshot, selectedDate: snapshot.latestDay.date,
            apiKey: "sk-or-v1-unused", nutrition: nutrition, server: server, page: page
        )
    }

    // MARK: Client

    func testRequestsAndAnswers() async throws {
        let state = #"{"available":true,"model":"a/b","models":[{"id":"a/b","name":"B","note":""}]}"#
        ServerStub.answer(200, state)
        let loaded = try await client.coach()
        XCTAssertEqual(loaded, CoachServerState(available: true, model: "a/b", models: [CoachModel(id: "a/b", name: "B")]))
        XCTAssertEqual(ServerStub.last?.method, "GET")
        XCTAssertEqual(ServerStub.last?.path, "/v1/coach")

        _ = try await client.setCoachModel("a/b")
        XCTAssertEqual(ServerStub.last?.method, "PUT")
        XCTAssertEqual(ServerStub.last?.json as? NSDictionary, ["model": "a/b"])

        ServerStub.answer(200, #"{"text":"Oui","model":"a/b"}"#)
        let answer = try await client.coachReply(instructions: "I", messages: [CoachTurn(role: .user, content: "Q")])
        XCTAssertEqual(answer, CoachServerReply(text: "Oui", model: "a/b"))
        XCTAssertEqual(ServerStub.last?.path, "/v1/coach/reply")
        XCTAssertEqual(ServerStub.last?.timeout, 75)
        XCTAssertEqual(
            ServerStub.last?.json as? NSDictionary,
            ["instructions": "I", "messages": [["role": "user", "content": "Q"]]]
        )

        ServerStub.answer(502, #"{"detail":"Le modèle ne répond pas. Réessaie, ou choisis un autre modèle."}"#)
        do {
            _ = try await client.coachReply(instructions: "I", messages: [])
            XCTFail("expected an error")
        } catch let error as NoopServerError {
            XCTAssertEqual(
                error, .refused(status: 502, message: "Le modèle ne répond pas. Réessaie, ou choisis un autre modèle.")
            )
        }
    }

    func testModelName() {
        let models = [CoachModel(id: "a/b", name: "Modèle B")]
        XCTAssertEqual(CoachModel.readableName("a/b", in: models), "Modèle B")
        XCTAssertEqual(CoachModel.readableName("anthropic/claude-x"), "claude-x")
    }

    // MARK: Reply

    func testReplyThroughTheServer() async {
        let sent = Sent()
        let message = await reply(nutrition: nutrition) { instructions, turns in
            sent.set(instructions, turns)
            return CoachServerReply(
                text: #"Voilà.<action>{"type":"weight","kilograms":74.8}</action>"#, model: "a/b"
            )
        }
        XCTAssertEqual(message.content, "Voilà.")
        XCTAssertEqual(message.providerUsed, NoopCoachService.serverProviderId)
        XCTAssertEqual(message.modelUsed, "a/b")
        XCTAssertEqual(message.proposals?.map(\.action), [.weight(74.8)])
        XCTAssertEqual(sent.turns, [CoachTurn(role: .user, content: "Bilan ?")])
        XCTAssertTrue(sent.instructions.contains("=== PROPOSITIONS ==="))
        XCTAssertTrue(sent.instructions.contains("66,2 kcal, protéines 12,5 g"))
    }

    func testTheServerIsToldWhichPageTheQuestionComesFrom() async {
        let sent = Sent()
        _ = await reply(page: .sleep) { instructions, turns in
            sent.set(instructions, turns)
            return CoachServerReply(text: "Oui", model: "a/b")
        }
        XCTAssertTrue(sent.instructions.contains("depuis la page « Sommeil »"))
    }

    func testMessagesAreCutToTheServerLimits() async {
        let sent = Sent()
        let long = String(repeating: "e\u{301}", count: 9000)
        let history = [
            CoachMessage(role: .user, content: long), CoachMessage(role: .assistant, content: long),
        ]
        _ = await reply(long, history: history) { instructions, turns in
            sent.set(instructions, turns)
            return CoachServerReply(text: "Oui", model: "a/b")
        }
        XCTAssertEqual(sent.turns.map(\.role), [.user, .assistant, .user])
        XCTAssertEqual(sent.turns.map { $0.content.unicodeScalars.count }, [8000, 8000, 8000])
        XCTAssertLessThanOrEqual(sent.instructions.unicodeScalars.count, CoachTurn.instructionsLimit)
    }

    func testFailureSaysWhy() async {
        let message = await reply { _, _ in
            throw NoopServerError.refused(status: 429, message: "Limite de messages au coach atteinte pour aujourd'hui. Reviens demain.")
        }
        XCTAssertEqual(message.providerUsed, NoopCoachService.localProviderId)
        XCTAssertFalse(message.content.hasPrefix("_Note"), message.content)
        XCTAssertTrue(message.content.contains(
            "\n\n_Note : Limite de messages au coach atteinte pour aujourd'hui. Reviens demain. Réponse générée"
        ), message.content)

        // An English question, in the app in French.
        let english = await reply("How did I sleep?") { _, _ in
            throw NoopServerError.refused(status: 503, message: "Le coach n'est pas activé sur ton serveur.")
        }
        XCTAssertTrue(english.content.contains("\n\n_Note: The coach is not enabled on your server."), english.content)
    }

    // MARK: Figures

    func testEatenFigures() {
        let values = [66.2, 336, 0.04, -0.04, 1606.8]
        let written = { (language: AppLanguage) in
            values.map {
                NutritionFigure.text($0, locale: language.locale)
                    .replacingOccurrences(of: "\u{202F}", with: " ")
                    .replacingOccurrences(of: "\u{00A0}", with: " ")
            }
        }
        XCTAssertEqual(written(.french), ["66,2", "336", "0", "0", "1 606,8"])
        XCTAssertEqual(written(.english), ["66.2", "336", "0", "0", "1,606.8"])
        XCTAssertEqual(NutritionFigure.text(1606.8, locale: AppLanguage.french.locale, grouping: false), "1606,8")
    }
}

private final class Sent: @unchecked Sendable {
    private let lock = NSLock()
    private var value: (instructions: String, turns: [CoachTurn]) = ("", [])

    var instructions: String { lock.withLock { value.instructions } }
    var turns: [CoachTurn] { lock.withLock { value.turns } }

    func set(_ instructions: String, _ turns: [CoachTurn]) {
        lock.withLock { value = (instructions, turns) }
    }
}

/// Answers every request the same way and remembers the last one.
private final class ServerStub: URLProtocol, @unchecked Sendable {
    struct Request {
        let method: String
        let path: String
        let timeout: TimeInterval
        let json: Any?
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var reply = (status: 200, body: "")
    nonisolated(unsafe) private static var seen: Request?

    static var last: Request? { lock.withLock { seen } }

    static func answer(_ status: Int, _ body: String) {
        lock.withLock { reply = (status, body) }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var body = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                body.append(buffer, count: read)
            }
            stream.close()
        }
        let answer = Self.lock.withLock {
            Self.seen = Request(
                method: request.httpMethod ?? "", path: request.url?.path ?? "", timeout: request.timeoutInterval,
                json: try? JSONSerialization.jsonObject(with: body)
            )
            return Self.reply
        }
        let response = HTTPURLResponse(
            url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
