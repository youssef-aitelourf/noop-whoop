import XCTest
@testable import NoopCore

final class CoachLanguageTests: XCTestCase {
    func testTheLanguageOfAMessage() {
        for text in [
            "What should I eat tonight?", "How did I sleep?", "How much protein is left", "I ate two eggs and toast",
            "Did my HRV drop?", "Any tips for tomorrow's run?", "Thanks!", "Why?", "Log my weight, 75 kg", "should i train today",
        ] { XCTAssertEqual(CoachLanguage.detect(text), .english, text) }
        for text in [
            "Que manger ce soir ?", "Comment j'ai dormi ?", "J'ai mangé deux œufs", "Il me reste combien de protéines",
            "Ma VFC a baissé ?", "Merci !", "Pourquoi ?", "Note 75 kg pour ce matin", "je fais quoi demain",
        ] { XCTAssertEqual(CoachLanguage.detect(text), .french, text) }
        for text in ["ok", "HRV ?", "Strain 14", "75", "Log 75 kg", "👍"] { XCTAssertNil(CoachLanguage.detect(text), text) }
    }

    func testAShortMessageKeepsTheLanguageOfTheConversation() {
        let history = [
            CoachMessage(role: .user, content: "Que manger ce soir ?"),
            CoachMessage(role: .user, content: "What should I eat tonight?"),
            CoachMessage(role: .assistant, content: "Un vrai dîner, riche en protéines."),
        ]
        XCTAssertEqual(CoachLanguage.resolved(question: "ok", history: history), .english)
        XCTAssertEqual(CoachLanguage.resolved(question: "Et demain ?", history: history), .french)
        XCTAssertEqual(CoachLanguage.resolved(question: "ok", history: []), .current)
    }

    func testTheServerIsAskedInTheLanguageOfTheQuestion() async {
        let snapshot = NoopAnalyticsEngine.buildSnapshot(
            dataset: SyntheticWhoopGenerator.generate(scenario: .balanced, seed: 42).dataset,
            journal: [:],
            scenario: .balanced
        )
        for (question, words) in [("What should I eat tonight?", "Answer in English"), ("Que manger ce soir ?", "Réponds en français")] {
            let reply = await NoopCoachService().reply(
                userMessage: question, history: [], snapshot: snapshot, selectedDate: snapshot.latestDay.date, apiKey: nil,
                server: { instructions, _ in CoachServerReply(text: instructions, model: "test") }
            )
            XCTAssertTrue(reply.content.contains(words), question)
        }
    }
}
