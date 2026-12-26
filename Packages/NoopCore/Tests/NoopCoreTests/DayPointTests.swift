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

    private func traces(at hour: Int, _ minute: Int = 0, _ change: (inout DayTraces) throws -> Void = { _ in }) throws -> DayTraces {
        var traces = DayTraces(day: "2026-12-26", now: try date(2026, 12, 26, hour, minute))
        traces.timeZone = paris
        try change(&traces)
        return traces
    }

    func testNothingHappenedNothingToSay() throws {
        for hour in [0, 8, 13, 17, 23] { XCTAssertTrue(try traces(at: hour).events.isEmpty) }
    }

    func testMomentsComeInTheOrderTheyHappened() throws {
        let day = try traces(at: 22, 30) {
            $0.wokeAt = try date(2026, 12, 26, 7, 10)
            // Before the breakfast, though typed in the evening.
            $0.sessionEnds = [try date(2026, 12, 26, 7, 50)]
            $0.foods = [
                (.dinner, try date(2026, 12, 26, 20, 5)), (.breakfast, try date(2026, 12, 26, 8, 20)),
                (.lunch, try date(2026, 12, 26, 13)),
            ]
            $0.stepGoalReachedAt = try date(2026, 12, 26, 18)
            $0.bedtime = 11 * 60
        }
        XCTAssertEqual(day.events.map(\.moment), [.wake, .session, .breakfast, .lunch, .steps, .dinner, .end])
        XCTAssertEqual(day.events.last?.at, try date(2026, 12, 26, 22))
        XCTAssertNil(day.nextChange)
    }

    func testFoodsAddedTogetherAreOneMeal() throws {
        let day = try traces(at: 16) {
            $0.foods = [
                (.breakfast, try date(2026, 12, 26, 8)), (.breakfast, try date(2026, 12, 26, 8, 3)),
                (.breakfast, try date(2026, 12, 26, 8, 40)),
                // Forgotten, added much later: no new breakfast.
                (.breakfast, try date(2026, 12, 26, 15)),
                (.snack, try date(2026, 12, 26, 10)), (.snack, try date(2026, 12, 26, 15, 30)),
                // Another day.
                (.lunch, try date(2026, 12, 25, 13)),
            ]
        }
        XCTAssertEqual(day.events, [
            DayEvent(.breakfast, at: try date(2026, 12, 26, 8, 40)), DayEvent(.snack, at: try date(2026, 12, 26, 15, 30)),
        ])
    }

    func testWakingUp() throws {
        // The first opening stands for it until the night is known.
        let opened = try date(2026, 12, 26, 9)
        XCTAssertEqual(try traces(at: 9) { $0.firstOpening = opened }.events, [DayEvent(.wake, at: opened)])
        let woke = try date(2026, 12, 26, 7, 10)
        XCTAssertEqual(try traces(at: 9) { $0.firstOpening = opened; $0.wokeAt = woke }.events, [DayEvent(.wake, at: woke)])
        XCTAssertFalse(DayTraces.isMorning(try date(2026, 12, 26, 3, 59), timeZone: paris))
        XCTAssertTrue(DayTraces.isMorning(try date(2026, 12, 26, 4), timeZone: paris))
        XCTAssertFalse(DayTraces.isMorning(try date(2026, 12, 26, 12), timeZone: paris))
    }

    func testASessionCountsOnceOver() throws {
        let end = try date(2026, 12, 26, 18)
        XCTAssertTrue(try traces(at: 17, 59) { $0.sessionEnds = [end] }.events.isEmpty)
        XCTAssertEqual(try traces(at: 18) { $0.sessionEnds = [end] }.events, [DayEvent(.session, at: end)])
    }

    func testTheEndOfTheDayFollowsTheUsualBedtime() throws {
        func end(_ bedtime: Int?, dinner: Date? = nil) throws -> Date? {
            try traces(at: 12) {
                $0.bedtime = bedtime
                if let dinner { $0.foods = [(.dinner, dinner)] }
            }.nextChange
        }
        XCTAssertEqual(try end(11 * 60 + 15), try date(2026, 12, 26, 22, 15))
        // Neither in the afternoon nor past eleven.
        XCTAssertEqual(try end(8 * 60), try date(2026, 12, 26, 20))
        XCTAssertEqual(try end(14 * 60), try date(2026, 12, 26, 23))
        // Without a night, after the dinner. Without a dinner, never.
        XCTAssertEqual(try end(nil, dinner: try date(2026, 12, 26, 20, 30)), try date(2026, 12, 26, 21, 30))
        XCTAssertNil(try end(nil))
        // Once seen, it stays where it was.
        let seen = try date(2026, 12, 26, 21)
        XCTAssertEqual(try traces(at: 23) { $0.endedAt = seen; $0.bedtime = 14 * 60 }.events, [DayEvent(.end, at: seen)])
    }

    func testUsualBedtimeAroundMidnight() throws {
        let nights = [try date(2026, 12, 23, 23, 30), try date(2026, 12, 25, 0, 30), try date(2026, 12, 25, 23, 50)]
        XCTAssertEqual(DayTraces.usualBedtime(nights, timeZone: paris), 11 * 60 + 50)
        XCTAssertNil(DayTraces.usualBedtime(Array(nights.dropLast()), timeZone: paris))
    }

    func testTheNightKeepsItsBounds() throws {
        let start = try date(2026, 12, 25, 23), end = try date(2026, 12, 26, 7)
        let nap = try date(2026, 12, 26, 15)
        let nights = PhoneSleep.days(from: [
            SleepSample(stage: .inBed, start: start.addingTimeInterval(-1800), end: end.addingTimeInterval(1800)),
            SleepSample(stage: .core, start: start, end: end),
            SleepSample(stage: .core, start: nap, end: nap.addingTimeInterval(1800)),
        ], timeZone: paris)
        XCTAssertEqual(nights["2026-12-26"]?.asleepAt, start)
        XCTAssertEqual(nights["2026-12-26"]?.wokeAt, end)
        XCTAssertEqual(nights["2026-12-26"]?.asleepMinutes, 510)
    }

    func testMomentsOfAPastDayOldAndNew() throws {
        let day = "2026-12-25"
        var history: DayPointHistory = [:]
        history.insert(DayPoint(moment: .evening, takenAt: try date(2026, 12, 25, 22)), on: day)
        history.insert(DayPoint(moment: .morning, takenAt: try date(2026, 12, 25, 23)), on: day)
        XCTAssertEqual(history.moments(on: day), [.morning, .evening])
        var natural: DayPointHistory = [:]
        natural.insert(DayPoint(moment: .dinner, happenedAt: try date(2026, 12, 25, 20), takenAt: Date()), on: day)
        natural.insert(DayPoint(moment: .wake, happenedAt: try date(2026, 12, 25, 7), takenAt: Date()), on: day)
        XCTAssertEqual(natural.moments(on: day), [.wake, .dinner])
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

    func testMealsLeaveWithTheAccount() {
        let history: DayPointHistory = ["d": [DayPoint(moment: .lunch, steps: 5), DayPoint(moment: .session, steps: 6)]]
        XCTAssertEqual(history.withoutAccountData()["d"], [DayPoint(moment: .session, steps: 6)])
    }

    func testOlderAndNewerSavedPointsAreRead() throws {
        let old = try JSONDecoder().decode(PersistedNoopState.self, from: JSONEncoder().encode(PersistedNoopState()))
        XCTAssertNil(old.dayPoints)
        let newer = try JSONDecoder().decode(DayPoint.self, from: Data(#"{"moment":"later","extra":1}"#.utf8))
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
        XCTAssertEqual(full(.wake).rows, full(.morning).rows)
        XCTAssertEqual(full(.end).rows, full(.evening).rows)
        XCTAssertEqual(full(.lunch).rows.map(\.kind), [.kcalLeft, .proteinLeft, .stepsLeft])
        XCTAssertEqual(full(.steps).rows.map(\.kind), [.steps, .kcalLeft, .proteinLeft])
        var session = full(.session)
        session.sessionMinutes = 45
        XCTAssertEqual(session.rows.map(\.kind), [.sessions, .stepsLeft, .kcalLeft, .proteinLeft])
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
        var facts = DayPointFacts(moment: .end)
        facts.steps = 5000
        facts.stepGoal = 8000
        XCTAssertFalse(DayPointPrompt(facts).turn.contains("30 minutes"))
        facts.moment = .afternoon
        XCTAssertTrue(DayPointPrompt(facts).turn.contains("30 minutes"))
    }
}
