import Foundation
import XCTest
@testable import NoopCore

final class EnergyCalibrationTests: XCTestCase {
    private let profile = BodyProfile(birthDate: "2002-11-03", heightCm: 180, sex: .male)
    private let today = "2026-12-23"

    /// The date `days` before today.
    private func date(_ days: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let origin = calendar.date(from: DateComponents(year: 2026, month: 12, day: 23))!
        return LocalDay.key(for: calendar.date(byAdding: .day, value: -days, to: origin)!, timeZone: .gmt)
    }

    /// Every other day from 15 days ago to yesterday: 8 weigh-ins over 14 days.
    private func weighIns(_ kilograms: (Int) -> Double = { _ in 80 }) -> [WeightEntry] {
        stride(from: 15, through: 1, by: -2).map { WeightEntry(date: date($0), kilograms: kilograms($0)) }
    }

    private func meals(_ range: ClosedRange<Int> = 1...28, kcal: Double = 2500) -> [NutritionDayTotals] {
        range.map { NutritionDayTotals(date: date($0), totals: Nutrients(kcal: kcal), goal: nil, entryCount: 3) }
    }

    private func evaluate(
        _ weights: [WeightEntry], _ days: [NutritionDayTotals], total: Double = 2600
    ) -> EnergyCalibration {
        EnergyCalibration.evaluate(today: today, weights: weights, days: days) { _ in
            .init(total: total, resting: 1800)
        }
    }

    private func proposal(_ result: EnergyCalibration) throws -> EnergyCalibration.Proposal {
        guard case .ready(let proposal) = result else {
            XCTFail("\(result)")
            throw XCTSkip()
        }
        return proposal
    }

    private func progress(_ result: EnergyCalibration) throws -> EnergyCalibration.Progress {
        guard case .collecting(let progress) = result else {
            XCTFail("\(result)")
            throw XCTSkip()
        }
        return progress
    }

    // MARK: Activity and correction

    private func estimate(
        on day: String, now: Date = Date(), activity: DayActivity = .seated, correction: Double = 0
    ) throws -> (resting: Double, daily: Double) {
        let burned = try XCTUnwrap(EnergyExpenditure.estimated(
            profile: profile, kilograms: 80, date: day, now: now, steps: 0, meters: nil, sessions: [],
            timeZone: .gmt, activity: activity, correction: correction
        ))
        guard case .estimated(let resting, let daily, _, _) = burned else { throw XCTSkip("Not an estimate") }
        return (resting, daily)
    }

    func testDailyLifeFollowsTheActivity() throws {
        XCTAssertEqual(DayActivity.allCases.map(\.share), [0.2, 0.3, 0.45])
        for activity in DayActivity.allCases {
            let day = try estimate(on: date(1), activity: activity)
            XCTAssertEqual(day.daily, day.resting * activity.share, accuracy: 0.001)
        }
    }

    func testCorrectionIsScaledOnTheCurrentDayAndNeverBelowZero() throws {
        let past = try estimate(on: date(1), correction: 100)
        XCTAssertEqual(past.daily, past.resting * 0.2 + 100, accuracy: 0.001)
        let noon = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-23T12:00:00Z"))
        let half = try estimate(on: today, now: noon, correction: 100)
        XCTAssertEqual(half.daily, half.resting * 0.2 + 50, accuracy: 0.001)
        // What daily life cannot absorb comes off rest: the total moves by the whole correction.
        let plain = try estimate(on: date(1))
        let low = try estimate(on: date(1), correction: -700)
        XCTAssertEqual(low.daily, 0)
        XCTAssertEqual(low.resting, plain.resting + plain.daily - 700, accuracy: 0.001)
        XCTAssertEqual(try estimate(on: date(1), correction: -5000).resting, 0)
    }

    func testCorrectionIsIgnoredOnMeasuredDays() throws {
        let measured = EnergyBurned.measured(sport: 300, rest: 2200)
        let corrected = EnergyExpenditure.estimated(
            profile: profile, kilograms: 80, date: date(1), steps: 0, meters: nil, sessions: [], correction: 400
        )
        XCTAssertEqual(EnergyExpenditure.resolve(whoop: measured, estimated: corrected), measured)
    }

    // MARK: Calibration

    func testStableWeightMeasuresWhatIsEaten() throws {
        let result = try proposal(evaluate(weighIns(), meals()))
        XCTAssertEqual(result.measured, 2500, accuracy: 0.001)
        XCTAssertEqual(result.estimate, 2600, accuracy: 0.001)
        XCTAssertEqual(result.margin, 0, accuracy: 0.001)
        XCTAssertEqual(result.correction, -100, accuracy: 0.001)
    }

    /// 0.05 kg lost a day is 385 kcal a day taken from the body, on top of the 2500 eaten.
    func testLosingWeightMeansBurningMoreThanEaten() throws {
        let result = try proposal(evaluate(weighIns { 79 + 0.05 * Double($0) }, meals()))
        XCTAssertEqual(result.measured, 2885, accuracy: 0.001)
        XCTAssertEqual(result.correction, 285, accuracy: 0.001)
    }

    func testTooFewWeighIns() throws {
        let counts = try progress(evaluate(Array(weighIns().prefix(5)), meals()))
        XCTAssertEqual(counts.weighIns, 5)
    }

    func testWeighInsTooClose() throws {
        let weights = (1...14).map { WeightEntry(date: date($0), kilograms: 80) }
        let counts = try progress(evaluate(weights, meals()))
        XCTAssertEqual(counts.weighInSpan, 13)
    }

    func testTooFewFoodDays() throws {
        // 15 days from the first to the last weigh-in: 12 are needed.
        let counts = try progress(evaluate(weighIns(), meals(1...11)))
        XCTAssertEqual(counts.foodDays, 11)
        XCTAssertEqual(counts.foodDaysNeeded, 12)
    }

    func testTodayAndOlderThanTheWindowAreExcluded() throws {
        let counts = try progress(evaluate(
            [WeightEntry(date: today, kilograms: 80), WeightEntry(date: date(29), kilograms: 80)],
            meals(0...0)
        ))
        XCTAssertEqual(counts.weighIns, 0)
        XCTAssertEqual(counts.foodDays, 0)
        let extreme = meals() + [NutritionDayTotals(date: today, totals: Nutrients(kcal: 9000), goal: nil, entryCount: 1)]
        XCTAssertEqual(try proposal(evaluate(weighIns(), extreme)).measured, 2500, accuracy: 0.001)
    }

    func testIncompleteFoodDaysAreExcluded() throws {
        // 1000 kcal is under 60 % of the 1800 kcal of rest: two days are left out, 13 remain.
        let days = meals(3...28) + meals(1...2, kcal: 1000)
        XCTAssertEqual(try proposal(evaluate(weighIns(), days)).measured, 2500, accuracy: 0.001)
        let empty = (1...15).map { NutritionDayTotals(date: date($0), totals: Nutrients(kcal: 2500), goal: nil, entryCount: 0) }
        XCTAssertEqual(try progress(evaluate(weighIns(), empty)).foodDays, 0)
    }

    func testNoisyWeightsProposeNothing() {
        let noisy = weighIns { ($0 / 2).isMultiple(of: 2) ? 81 : 79 }
        guard case .tooVariable(let margin) = evaluate(noisy, meals()) else { return XCTFail() }
        XCTAssertGreaterThan(margin, EnergyCalibration.largestMargin)
    }

    func testImplausibleResultIsRefused() {
        guard case .implausible(let measured, let estimate) = evaluate(weighIns(), meals(kcal: 1500)) else {
            return XCTFail()
        }
        XCTAssertEqual(measured, 1500, accuracy: 0.001)
        XCTAssertEqual(estimate, 2600, accuracy: 0.001)
    }

    // MARK: Saved state

    func testOlderAndNewerSavedStatesStillLoad() throws {
        var saved = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(PersistedNoopState())) as? [String: Any]
        )
        XCTAssertNil(saved["dayActivity"])
        XCTAssertNil(saved["energyCorrection"])
        saved["dayActivity"] = "flying"
        let state = try JSONDecoder().decode(
            PersistedNoopState.self, from: JSONSerialization.data(withJSONObject: saved)
        )
        XCTAssertNil(state.dayActivity.flatMap(DayActivity.init))

        let correction = EnergyCorrection(kilocaloriesPerDay: -120, appliedOn: today)
        let kept = try JSONDecoder().decode(
            PersistedNoopState.self,
            from: JSONEncoder().encode(PersistedNoopState(dayActivity: "standing", energyCorrection: correction))
        )
        XCTAssertEqual(kept.dayActivity, "standing")
        XCTAssertEqual(kept.energyCorrection, correction)
    }
}
