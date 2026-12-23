import XCTest
@testable import NoopCore

final class CoachAdviceTests: XCTestCase {
    private func input(_ change: (inout CoachAdvice.Input) -> Void) -> CoachAdvice.Input {
        var input = CoachAdvice.Input()
        change(&input)
        return input
    }

    private func advice(_ change: (inout CoachAdvice.Input) -> Void) -> CoachAdvice {
        CoachAdvice(input(change))
    }

    /// A green day with its target, 13.5 to 17.
    private func strapDay(strain: Double, hour: Int = 12) -> CoachAdvice {
        advice {
            $0.recovery = 78
            $0.target = NoopAnalyticsEngine.strainTarget(for: 78)
            $0.strain = strain
            $0.hour = hour
        }
    }

    func testWithNothingItSaysSoAndStillOffersQuestions() {
        for isPast in [false, true] {
            let advice = advice { $0.isPast = isPast }
            XCTAssertEqual(advice.kind, .noData)
            XCTAssertEqual(advice.measures, [])
            XCTAssertEqual(advice.questions, [.capabilities, .trackSleep, .anySession])
        }
    }

    func testAGoalAloneIsNotAMeasure() {
        XCTAssertEqual(advice { $0.goalKcal = 2_000 }.kind, .noData)
    }

    func testAPastDayIsReviewedNotAdvised() {
        let advice = advice {
            $0.isPast = true
            $0.recovery = 20
            $0.steps = 100
        }
        XCTAssertEqual(advice.kind, .pastDay)
        XCTAssertEqual(advice.questions.first, .reviewDay)
        XCTAssertFalse(advice.questions.contains(.todaySession))
        XCTAssertFalse(advice.questions.contains(.moveMore))
    }

    func testALowRecoveryComesBeforeTheTarget() {
        let advice = advice {
            $0.recovery = 20
            $0.target = NoopAnalyticsEngine.strainTarget(for: 20)
            $0.strain = 2
        }
        XCTAssertEqual(advice.kind, .lowRecovery)
        XCTAssertTrue(advice.questions.contains(.improveRecovery))
    }

    func testStrainAgainstTheTarget() {
        XCTAssertEqual(strapDay(strain: 18).kind, .overTarget)
        XCTAssertEqual(strapDay(strain: 17).kind, .targetReached)
        XCTAssertEqual(strapDay(strain: 13.5).kind, .targetReached)
        XCTAssertEqual(strapDay(strain: 11.2).kind, .underTarget)
        XCTAssertEqual(strapDay(strain: 11.2, hour: 22).kind, .lateUnderTarget)
    }

    func testRecoveryWithoutStrainYet() {
        XCTAssertEqual(advice { $0.recovery = 80 }.kind, .readyHigh)
        XCTAssertEqual(advice { $0.recovery = 50 }.kind, .readyModerate)
        XCTAssertEqual(advice { $0.recovery = 80; $0.hour = 22 }.kind, .measuresOnly)
    }

    func testAStrainWithoutRecoveryHasNoTarget() {
        let advice = advice {
            $0.strain = 4
            $0.target = StrainTarget(min: 10, max: 14, labelFr: "")
        }
        XCTAssertEqual(advice.kind, .measuresOnly)
    }

    func testAShortNightIsJudgedOnTheNeedWhenKnown() {
        XCTAssertEqual(advice { $0.asleepMinutes = 420; $0.sleepPercent = 84 }.kind, .shortNight)
        XCTAssertEqual(advice { $0.asleepMinutes = 300; $0.sleepPercent = 85 }.kind, .measuresOnly)
        XCTAssertEqual(advice { $0.asleepMinutes = 359 }.kind, .shortNight)
        XCTAssertEqual(advice { $0.asleepMinutes = 360 }.kind, .measuresOnly)
        XCTAssertFalse(input { $0.steps = 10 }.isShortNight)
    }

    func testStepsAgainstTheUsualDay() {
        func kind(_ steps: Int, hour: Int, usual: ClosedRange<Double>? = 6_000 ... 9_000) -> CoachAdvice.Kind {
            advice { $0.steps = steps; $0.hour = hour; $0.usualSteps = usual }.kind
        }
        XCTAssertEqual(kind(2_000, hour: 18), .fewerSteps)
        XCTAssertEqual(kind(2_000, hour: 9), .measuresOnly)
        XCTAssertEqual(kind(7_000, hour: 9), .usualSteps)
        XCTAssertEqual(kind(2_000, hour: 18, usual: nil), .measuresOnly)
    }

    func testCaloriesLeftNeedAGoalAndSomethingNoted() {
        XCTAssertEqual(advice { $0.eatenKcal = 900; $0.goalKcal = 2_000 }.kind, .caloriesLeft)
        XCTAssertEqual(advice { $0.eatenKcal = 2_100; $0.goalKcal = 2_000 }.kind, .measuresOnly)
        XCTAssertEqual(advice { $0.burnedKcal = 900; $0.goalKcal = 2_000 }.kind, .measuresOnly)
    }

    func testAtMostThreeMeasuresTheStrapFirst() {
        let advice = advice {
            $0.recovery = 78
            $0.strain = 11
            $0.asleepMinutes = 370
            $0.steps = 4_000
            $0.burnedKcal = 1_800
        }
        XCTAssertEqual(advice.measures, [.recovery, .strain, .sleep])
    }

    func testPhoneDataOnlyNeverAsksAboutRecovery() {
        let advice = advice {
            $0.asleepMinutes = 400
            $0.steps = 4_000
            $0.burnedKcal = 1_800
            $0.journalEnabled = true
            $0.hour = 18
        }
        XCTAssertEqual(advice.measures, [.sleep, .steps, .calories])
        XCTAssertEqual(advice.questions, [.explainSleep, .moveMore, .calories])
    }

    func testTheEveningAsksAboutDinnerAndTomorrow() {
        let advice = advice {
            $0.recovery = 78
            $0.asleepMinutes = 370
            $0.goalKcal = 2_000
            $0.hour = 17
        }
        XCTAssertEqual(advice.questions, [.dinner, .tomorrowSession, .explainSleep])
    }
}
