import Foundation
import XCTest
@testable import NoopCore

final class DayPointTests: XCTestCase {
    private let paris = TimeZone(identifier: "Europe/Paris") ?? .gmt

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = paris
        return try XCTUnwrap(calendar.date(from: DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute
        )))
    }

    private func facts(_ moment: DayMoment, _ change: (inout DayPointFacts) -> Void) -> DayPointFacts {
        var facts = DayPointFacts(moment: moment)
        change(&facts)
        return facts
    }

    // MARK: Moments

    func testCurrentMoment() throws {
        XCTAssertNil(DayMoment.current(at: try date(2026, 12, 26, 0), timeZone: paris))
        XCTAssertNil(DayMoment.current(at: try date(2026, 12, 26, 9, 29), timeZone: paris))
        XCTAssertEqual(DayMoment.current(at: try date(2026, 12, 26, 9, 30), timeZone: paris), .morning)
        XCTAssertEqual(DayMoment.current(at: try date(2026, 12, 26, 12, 30), timeZone: paris), .midday)
        XCTAssertEqual(DayMoment.current(at: try date(2026, 12, 26, 21, 59), timeZone: paris), .afternoon)
        XCTAssertEqual(DayMoment.current(at: try date(2026, 12, 26, 23, 59), timeZone: paris), .evening)
    }

    func testNextMoment() throws {
        let morning = try date(2026, 12, 26, 9, 30)
        XCTAssertEqual(DayMoment.next(after: try date(2026, 12, 26, 8), timeZone: paris), morning)
        XCTAssertEqual(DayMoment.next(after: morning, timeZone: paris), try date(2026, 12, 26, 12, 30))
        XCTAssertEqual(DayMoment.next(after: try date(2026, 12, 26, 22), timeZone: paris), try date(2026, 12, 27, 9, 30))
    }

    func testMomentsKeepTheirTimeWhenTheClockChanges() throws {
        // Europe/Paris loses an hour on 2027-03-28 and gains one on 2026-10-25.
        for (year, month, eve) in [(2027, 3, 27), (2026, 10, 24)] {
            let next = DayMoment.next(after: try date(year, month, eve, 22), timeZone: paris)
            XCTAssertEqual(next, try date(year, month, eve + 1, 9, 30))
            XCTAssertEqual(DayMoment.current(at: next, timeZone: paris), .morning)
            XCTAssertNil(DayMoment.current(at: next.addingTimeInterval(-60), timeZone: paris))
            let day = LocalDay.key(for: next, timeZone: paris)
            XCTAssertEqual(DayMoment.morning.date(on: day, timeZone: paris), next)
        }
    }

    // MARK: History

    func testOnePointPerMomentAndReadStepsNeverReplaceATakenOne() {
        var history: DayPointHistory = [:]
        history.insert(DayPoint(moment: .morning, steps: 100), on: "2026-12-26")
        history.insert(DayPoint(moment: .morning, takenAt: Date(), steps: 200), on: "2026-12-26")
        history.insert(DayPoint(moment: .morning, steps: 300), on: "2026-12-26")
        XCTAssertEqual(history["2026-12-26"]?.count, 1)
        XCTAssertEqual(history.point(.morning, on: "2026-12-26")?.steps, 200)
    }

    func testPruneKeeps180Days() {
        let history: DayPointHistory = [
            "2026-12-26": [], "2026-06-30": [], "2026-06-29": [],
        ]
        XCTAssertEqual(history.pruned(today: "2026-12-26").keys.sorted(), ["2026-06-30", "2026-12-26"])
    }

    func testMergeKeepsOwnUnlessItOnlyReadSteps() {
        let taken = Date()
        let own: DayPointHistory = ["d": [
            DayPoint(moment: .morning, takenAt: taken, steps: 1),
            DayPoint(moment: .midday, steps: 2),
        ]]
        let copy: DayPointHistory = ["d": [
            DayPoint(moment: .morning, takenAt: taken, steps: 10),
            DayPoint(moment: .midday, takenAt: taken, steps: 20),
            DayPoint(moment: .evening, steps: 40),
        ]]
        let merged = own.merging(restored: copy)
        XCTAssertEqual(merged.point(.morning, on: "d")?.steps, 1)
        XCTAssertEqual(merged.point(.midday, on: "d")?.steps, 20)
        XCTAssertEqual(merged.point(.evening, on: "d")?.steps, 40)
    }

    func testAccountDataIsRemovedAndStepsStay() {
        let history: DayPointHistory = ["d": [DayPoint(
            moment: .midday, steps: 5, eatenKcal: 1, goalKcal: 2, protein: 3, proteinGoal: 4,
            sentence: "a", sentenceBasis: "b"
        )]]
        XCTAssertEqual(history.withoutAccountData()["d"], [DayPoint(moment: .midday, steps: 5)])
    }

    func testUsualStepsNeedThreeDaysAndLookFourteenBack() {
        var history: DayPointHistory = [:]
        history.insert(DayPoint(moment: .afternoon, steps: 4000), on: "2026-12-25")
        history.insert(DayPoint(moment: .afternoon, steps: 9000), on: "2026-12-24")
        // Too old, the day itself and another moment do not count.
        history.insert(DayPoint(moment: .afternoon, steps: 1), on: "2026-12-11")
        history.insert(DayPoint(moment: .afternoon, steps: 1), on: "2026-12-26")
        history.insert(DayPoint(moment: .morning, steps: 1), on: "2026-12-23")
        XCTAssertNil(history.usualSteps(at: .afternoon, before: "2026-12-26"))
        history.insert(DayPoint(moment: .afternoon, steps: 6000), on: "2026-12-12")
        XCTAssertEqual(history.usualSteps(at: .afternoon, before: "2026-12-26"), 6000)
    }

    func testOlderAndNewerSavedPointsAreRead() throws {
        let old = try JSONDecoder().decode(PersistedNoopState.self, from: JSONEncoder().encode(PersistedNoopState()))
        XCTAssertNil(old.dayPoints)
        XCTAssertNil(old.pointReminders)
        let newer = try JSONDecoder().decode(DayPoint.self, from: Data(#"{"moment":"night","extra":1}"#.utf8))
        XCTAssertNil(DayPointFacts(newer))
    }

    // MARK: Step goal

    func testStepGoal() {
        var steps: [String: Int] = [:]
        for day in 1...6 { steps["2026-12-0\(day)"] = 6000 + day * 100 }
        steps["2026-12-26"] = 90000
        XCTAssertNil(StepGoal.resolved(chosen: nil, steps: steps, before: "2026-12-26"))
        steps["2026-12-07"] = 6700
        // Median 6 400, to the nearest 500.
        XCTAssertEqual(
            StepGoal.resolved(chosen: nil, steps: steps, before: "2026-12-26"), StepGoal(steps: 6500, isUsual: true)
        )
        XCTAssertEqual(
            StepGoal.resolved(chosen: 8000, steps: [:], before: "2026-12-26"), StepGoal(steps: 8000, isUsual: false)
        )
    }

    // MARK: Rows and verdict

    private func full(_ moment: DayMoment) -> DayPointFacts {
        facts(moment) {
            $0.steps = 5400
            $0.stepGoal = 8000
            $0.eatenKcal = 1330
            $0.goalKcal = 2150
            $0.protein = 92
            $0.proteinGoal = 140
            $0.asleepMinutes = 400
            $0.burnedKcal = 2000
        }
    }

    func testRowsOfEachMoment() {
        XCTAssertEqual(full(.morning).rows.map(\.kind), [.night, .stepsLeft, .kcalLeft, .proteinLeft])
        XCTAssertEqual(full(.midday).rows.map(\.kind), [.stepsLeft, .kcalLeft, .proteinLeft])
        XCTAssertEqual(full(.evening).rows.map(\.kind), [.steps, .kcalEaten, .proteinEaten, .kcalBurned])
        XCTAssertEqual(full(.afternoon).rows, [
            .init(kind: .stepsLeft, value: 2600, total: 8000),
            .init(kind: .kcalLeft, value: 820, total: 2150),
            .init(kind: .proteinLeft, value: 48, total: 140),
        ])
        XCTAssertTrue(DayPointFacts(moment: .evening).rows.isEmpty)
    }

    func testGoalReachedAndOver() {
        var reached = full(.afternoon)
        reached.steps = 9000
        reached.eatenKcal = 2270
        reached.protein = 150
        XCTAssertEqual(reached.rows, [
            .init(kind: .stepsLeft, value: 0, total: 8000, isDone: true),
            .init(kind: .kcalLeft, value: 120, total: 2150, isOver: true),
            .init(kind: .proteinLeft, value: 0, total: 140, isDone: true),
        ])
    }

    func testNothingLoggedCountsOnlyInTheMorning() {
        var morning = full(.morning)
        morning.eatenKcal = 0
        morning.protein = 0
        XCTAssertEqual(morning.rows.map(\.kind), [.night, .stepsLeft, .kcalLeft, .proteinLeft])
        var noon = morning
        noon.moment = .midday
        XCTAssertEqual(noon.rows.map(\.kind), [.stepsLeft])
        XCTAssertEqual(noon.verdict.food, .nothingLogged)
    }

    func testVerdict() {
        XCTAssertEqual(full(.afternoon).verdict.steps, .left(25))
        var almost = full(.afternoon)
        almost.steps = 7950
        XCTAssertEqual(almost.verdict.steps, .left(5))
        almost.steps = 8000
        XCTAssertEqual(almost.verdict.steps, .done)
        for (eaten, expected) in [(1650, DayPointFacts.Food.meal), (1651, .light), (2000, .light), (2001, .none), (2150, .none), (2151, .over)] {
            var facts = full(.afternoon)
            facts.eatenKcal = eaten
            XCTAssertEqual(facts.verdict.food, expected, "\(eaten)")
        }
        XCTAssertEqual(full(.afternoon).verdict.night, .unknown)
        XCTAssertEqual(full(.morning).verdict.night, .normal)
        var short = full(.morning)
        short.sleepPercent = 70
        XCTAssertEqual(short.verdict.night, .short)
    }

    func testBasisFollowsTheVerdictNotTheFigures() {
        var walked = full(.afternoon)
        walked.steps = 6000
        XCTAssertEqual(walked.basis, full(.afternoon).basis)
        walked.steps = 8000
        XCTAssertNotEqual(walked.basis, full(.afternoon).basis)
        let english = AppLanguage.$override.withValue(.english) { full(.afternoon).basis }
        let french = AppLanguage.$override.withValue(.french) { full(.afternoon).basis }
        XCTAssertNotEqual(english, french)
    }

    func testPointKeepsTheFacts() {
        let facts = full(.morning)
        XCTAssertEqual(DayPointFacts(facts.point(takenAt: Date())), facts)
    }

    // MARK: Prompt

    func testPromptIsInTheAppLanguage() {
        let french = AppLanguage.$override.withValue(.french) { DayPointPrompt(full(.afternoon)) }
        XCTAssertTrue(french.instructions.contains("25 mots"))
        XCTAssertTrue(french.turn.contains("Pas restants : 2600 sur 8000."))
        let english = AppLanguage.$override.withValue(.english) { DayPointPrompt(full(.afternoon)) }
        XCTAssertTrue(english.instructions.contains("25 words"))
        XCTAssertTrue(english.turn.contains("Steps left: 2600 of 8000."))
    }

    func testCleanSentence() {
        XCTAssertEqual(DayPointPrompt.clean("\n« **Encore une marche.** »\n"), "Encore une marche.")
        XCTAssertEqual(DayPointPrompt.clean("- Encore une marche.\nPuis dîne."), "Encore une marche. Puis dîne.")
        XCTAssertNil(DayPointPrompt.clean("Marche 25 minutes."))
        XCTAssertNil(DayPointPrompt.clean("  \"\"  "))
        XCTAssertNil(DayPointPrompt.clean(String(repeating: "a", count: 201)))
        XCTAssertNil(DayPointPrompt.clean("Bravo 🎉"))
    }

    func testTheEveningNeverAsksForAWalk() {
        var facts = DayPointFacts(moment: .evening)
        facts.steps = 5000
        facts.stepGoal = 8000
        XCTAssertFalse(DayPointPrompt(facts).turn.contains("30 minutes"))
        facts.moment = .afternoon
        XCTAssertTrue(DayPointPrompt(facts).turn.contains("30 minutes"))
    }
}
