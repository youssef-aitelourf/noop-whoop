import Foundation
import XCTest
@testable import NoopCore

final class CoachRemediationTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!

    private func at(_ day: String, _ time: String) -> Date {
        CoachActionContext(timeZone: utc).instant(date: day, time: time)!
    }

    private func entry(_ day: String, _ time: String, grams: Double = 100) -> NutritionEntry {
        NutritionEntry(
            id: UUID(), date: day, meal: .dinner, eatenAt: at(day, time), foodId: "riz", foodName: "Riz", brand: nil,
            source: .ciqual, quantity: grams, portionLabel: "g", grams: grams, nutrients: .zero, per100: .zero
        )
    }

    private func draft(_ entries: [NutritionEntry], _ change: CoachFoodChange, grams: String = "100") -> CoachFoodDraft {
        CoachFoodDraft(entries: entries, change: change, gramsText: grams, timeZone: utc)
    }

    // MARK: Food draft

    func testQuantityTypedBackGivesTheProposalBack() {
        let original = CoachFoodChange(grams: 35)
        var draft = draft([entry("2026-12-20", "12:00")], original, grams: "35")
        let now = at("2026-12-23", "20:00")
        draft.gramsText = "3"
        XCTAssertEqual(draft.change(now: now)?.grams, 3)
        draft.gramsText = ""
        XCTAssertNil(draft.change(now: now))
        draft.gramsText = "35"
        XCTAssertEqual(draft.change(now: now), original)
    }

    func testAnotherDayKeepsEachFoodsTime() {
        var draft = draft(
            [entry("2026-12-22", "12:00"), entry("2026-12-22", "19:00")], CoachFoodChange(meal: .lunch)
        )
        let now = at("2026-12-23", "20:00")
        draft.day = "2026-12-21"
        XCTAssertEqual(draft.change(now: now), CoachFoodChange(date: "2026-12-21", meal: .lunch))
        XCTAssertEqual(draft.clock(now: now), at("2026-12-21", "12:00"))
        draft.day = "2026-12-22"
        XCTAssertEqual(draft.change(now: now), CoachFoodChange(meal: .lunch))
    }

    func testAMealMovedToTodayIsNeverInTheFuture() {
        var draft = draft([entry("2026-12-22", "21:00")], CoachFoodChange())
        let now = at("2026-12-23", "08:30")
        draft.day = "2026-12-23"
        XCTAssertEqual(draft.clock(now: now), now)
        XCTAssertEqual(draft.change(now: now), CoachFoodChange(date: "2026-12-23", time: "08:30"))
        draft.day = "2026-12-22"
        XCTAssertEqual(draft.change(now: now), CoachFoodChange())
    }

    func testAPickedTimePutBackGivesTheProposalBack() {
        let original = CoachFoodChange(time: "13:00")
        var draft = draft([entry("2026-12-22", "21:00")], original)
        let now = at("2026-12-23", "20:00")
        draft.pick(at("2026-12-22", "14:15"), now: now)
        XCTAssertEqual(draft.change(now: now)?.time, "14:15")
        draft.pick(at("2026-12-22", "13:00"), now: now)
        XCTAssertEqual(draft.change(now: now), original)
    }

    func testFoodsOfSeveralDaysStayOnTheirDay() {
        let draft = draft(
            [entry("2026-12-21", "21:00"), entry("2026-12-22", "12:00")], CoachFoodChange(meal: .lunch)
        )
        XCTAssertEqual(draft.change(now: at("2026-12-23", "08:00")), CoachFoodChange(meal: .lunch))
    }

    // MARK: Grams

    func testGramsShowADecimalOnlyWhenWholeGramsMislead() {
        XCTAssertEqual(CoachGrams.decimals(before: 35.4, after: 35.6), 1)
        XCTAssertEqual(CoachGrams.decimals(before: 35.6, after: 36.4), 1)
        XCTAssertEqual(CoachGrams.decimals(before: 35, after: 35.2), 1)
        XCTAssertEqual(CoachGrams.decimals(before: 100, after: 150), 0)
        XCTAssertEqual(CoachGrams.decimals(before: 100.4, after: 150), 0)
        XCTAssertEqual(CoachGrams.decimals(before: 35.4, after: 35.4), 0)
    }

    // MARK: AI services

    private var snapshot: DashboardSnapshot {
        NoopAnalyticsEngine.buildSnapshot(
            dataset: SyntheticWhoopGenerator.generate(scenario: .balanced, seed: 42).dataset,
            journal: [:], scenario: .balanced
        )
    }

    private func ask(_ provider: AiProvider, history: [CoachMessage] = []) async -> CoachMessage {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ProviderStub.self]
        let snapshot = snapshot
        return await NoopCoachService(session: URLSession(configuration: configuration)).reply(
            userMessage: "Bilan ?", history: history, snapshot: snapshot,
            selectedDate: snapshot.latestDay.date, apiKey: "secret-key-1234", provider: provider
        )
    }

    private func body() throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: ProviderStub.sent.body) as? [String: Any])
    }

    func testAnthropicRequestAndCutAnswer() async throws {
        ProviderStub.answer(#"{"content":[{"type":"thinking","thinking":""},{"type":"text","text":"Voici.\n<action>{\"type\":\"remember\",\"content\":\"A\"}</action>\n<action>{\"type\":\"remem"}],"stop_reason":"max_tokens"}"#)
        let reply = await ask(.anthropic)
        XCTAssertEqual(reply.content, "Voici.\n\n_La réponse a été coupée avant la fin._")
        XCTAssertEqual(reply.proposals?.map(\.action), [.remember(.note, "A")])
        let body = try body()
        XCTAssertEqual(body["model"] as? String, "claude-sonnet-5-6")
        XCTAssertEqual(body["max_tokens"] as? Int, 16000)
        XCTAssertNil(body["temperature"])
    }

    func testCutInsideATagShowsNoRawText() async {
        for end in ["<act", "<show>{\\\"type\\\":", "</"] {
            ProviderStub.answer(#"{"choices":[{"message":{"content":"Voici. \#(end)"},"finish_reason":"length"}]}"#)
            let reply = await ask(.openai)
            XCTAssertEqual(reply.content, "Voici.\n\n_La réponse a été coupée avant la fin._", end)
            XCTAssertNil(reply.proposals)
        }
    }

    func testGeminiKeyIsInAHeaderAndCutIsSaid() async throws {
        ProviderStub.answer(#"{"candidates":[{"content":{"parts":[{"text":"Voici."}]},"finishReason":"MAX_TOKENS"}]}"#)
        let reply = await ask(.gemini)
        XCTAssertTrue(reply.content.hasSuffix("_La réponse a été coupée avant la fin._"))
        XCTAssertEqual(ProviderStub.sent.headers["x-goog-api-key"], "secret-key-1234")
        XCTAssertFalse(ProviderStub.sent.url.contains("secret"))
        let configuration = try XCTUnwrap(try body()["generationConfig"] as? [String: Any])
        XCTAssertNil(configuration["temperature"])
        XCTAssertEqual(configuration["maxOutputTokens"] as? Int, 16000)
    }

    func testEachFailureGivesItsReason() async {
        let cases: [(AiProvider, Int, String, String)] = [
            (.anthropic, 401, "", "Clé d'accès refusée"),
            (.openai, 403, "", "Clé d'accès refusée"),
            (.gemini, 400, #"{"error":{"message":"API key not valid."}}"#, "Clé d'accès refusée"),
            (.openrouter, 402, "", "Crédit épuisé"),
            (.openai, 429, "", "limite atteinte"),
            (.anthropic, 404, "", "inconnu chez"),
            (.anthropic, 529, "", "surchargé"),
            (.openai, 400, "boom", "erreur 400"),
        ]
        for (provider, status, raw, expected) in cases {
            ProviderStub.answer(raw, status: status)
            let reply = await ask(provider)
            XCTAssertEqual(reply.providerUsed, NoopCoachService.localProviderId)
            XCTAssertTrue(reply.content.contains(expected), "\(status): \(reply.content)")
            XCTAssertFalse(reply.content.contains("secret"))
            XCTAssertFalse(reply.content.contains("boom"))
        }
        for (code, expected) in [(URLError.Code.notConnectedToInternet, "Pas de connexion"), (.timedOut, "trop de temps")] {
            ProviderStub.fail(code)
            let reply = await ask(.openai)
            XCTAssertTrue(reply.content.contains(expected), reply.content)
        }
    }

    func testTheLocalNoteIsNotSentBack() async throws {
        ProviderStub.answer("", status: 401)
        let local = await ask(.openai)
        XCTAssertTrue(local.content.contains("_Note"))
        ProviderStub.answer(#"{"choices":[{"message":{"content":"Ok."},"finish_reason":"stop"}]}"#)
        _ = await ask(.openai, history: [CoachMessage(role: .user, content: "Avant"), local])
        let messages = try XCTUnwrap(try body()["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 4)
        XCTAssertFalse((messages[2]["content"] as? String ?? "_Note").contains("_Note"))
    }
}

/// Answers every request with what the test set.
private final class ProviderStub: URLProtocol, @unchecked Sendable {
    struct Sent {
        var url = ""
        var headers: [String: String] = [:]
        var body = Data()
    }

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var status = 200
        var reply = ""
        var failure: URLError.Code?
        var sent = Sent()
    }

    private static let state = State()

    static var sent: Sent { state.lock.withLock { state.sent } }

    static func answer(_ reply: String, status: Int = 200) {
        state.lock.withLock { (state.reply, state.status, state.failure) = (reply, status, nil) }
    }

    static func fail(_ code: URLError.Code) {
        state.lock.withLock { state.failure = code }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while case let read = stream.read(&buffer, maxLength: buffer.count), read > 0 {
                body.append(buffer, count: read)
            }
            stream.close()
        }
        let (status, reply, failure) = Self.state.lock.withLock {
            Self.state.sent = Sent(
                url: request.url!.absoluteString, headers: request.allHTTPHeaderFields ?? [:], body: body
            )
            return (Self.state.status, Self.state.reply, Self.state.failure)
        }
        if let failure {
            client?.urlProtocol(self, didFailWithError: URLError(failure))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
