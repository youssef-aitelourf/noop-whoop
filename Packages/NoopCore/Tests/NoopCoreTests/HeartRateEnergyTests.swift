import XCTest
@testable import NoopCore

final class HeartRateEnergyTests: XCTestCase {
    private let day = "2026-12-22"
    private let profile = BodyProfile(birthDate: "2002-11-03", heightCm: 180, sex: .male)

    private func energy(_ kilograms: Double = 80, sex: BodyProfile.Sex = .male, max: Int? = nil) throws -> HeartRateEnergy {
        var profile = profile
        profile.sex = sex
        return try XCTUnwrap(HeartRateEnergy(
            body: StrapBody(profile: profile, kilograms: kilograms, maxHeartRate: max), on: day
        ))
    }

    func testMaxHeartRateFollowsTheAgeUnlessEntered() {
        XCTAssertEqual(MaxHeartRate.value(for: StrapBody(profile: profile), on: day), 191)
        var older = profile
        older.birthDate = "1966-01-01"
        XCTAssertEqual(MaxHeartRate.value(for: StrapBody(profile: older), on: day), 166)
        XCTAssertEqual(MaxHeartRate.value(for: StrapBody(profile: older, maxHeartRate: 180), on: day), 180)
        XCTAssertEqual(MaxHeartRate.value(for: StrapBody(profile: older, maxHeartRate: 20), on: day), 166)
        XCTAssertEqual(MaxHeartRate.value(for: StrapBody(), on: day), 191)
    }

    func testAQuietDayIsRestAndDailyLife() throws {
        // (800 + 1125 - 120 + 5) x 1.2
        let kcal = try energy().kilojoulesPerMinute(heartRate: 60) * 1440 / 4.184
        XCTAssertEqual(kcal, 2172, accuracy: 0.01)
    }

    func testEffortDependsOnTheBody() throws {
        // -55.0969 + 0.6309 x 150 + 0.1988 x 80 + 0.2017 x 24
        XCTAssertEqual(try energy().kilojoulesPerMinute(heartRate: 150), 60.283, accuracy: 0.001)
        XCTAssertGreaterThan(try energy(95).kilojoulesPerMinute(heartRate: 150), try energy(70).kilojoulesPerMinute(heartRate: 150))
        let (male, female) = (try energy().kilojoulesPerMinute(heartRate: 150), try energy(sex: .female).kilojoulesPerMinute(heartRate: 150))
        XCTAssertLessThan(female, male)
        XCTAssertEqual(try energy(sex: .unspecified).kilojoulesPerMinute(heartRate: 150), (male + female) / 2, accuracy: 0.001)
    }

    func testEnergyRisesWithTheHeartRateWithoutAJump() throws {
        for sex in BodyProfile.Sex.allCases {
            let energy = try energy(sex: sex)
            let values = (40...191).map { energy.kilojoulesPerMinute(heartRate: $0) }
            for (before, after) in zip(values, values.dropFirst()) {
                XCTAssertGreaterThanOrEqual(after, before)
                XCTAssertLessThan(after - before, 3.5)
            }
        }
    }

    func testNoCaloriesWithoutAProfileOrAWeight() {
        XCTAssertNil(HeartRateEnergy(body: StrapBody(profile: profile), on: day))
        XCTAssertNil(HeartRateEnergy(body: StrapBody(kilograms: 80), on: day))
    }

    /// Resting all day, seen at noon: only the morning counts, as in the estimate without a strap.
    func testTodayCountsUpToNow() throws {
        let start = Calendar(identifier: .gregorian).startOfDay(for: Date(timeIntervalSince1970: 1_797_940_800))
        let samples = (0..<180).map {
            BleSensorSample(timestamp: Int64(start.timeIntervalSince1970) + 8 * 3600 + Int64($0) * 60, heartRate: 60)
        }
        func kilocalories(hour: Double) throws -> Double {
            let data = WhoopDataset.strap(
                samples: samples, body: StrapBody(profile: profile, kilograms: 80), now: start.addingTimeInterval(hour * 3600)
            )
            return try XCTUnwrap(data.cycles.first?.score?.kilojoules) / 4.184
        }
        XCTAssertEqual(try kilocalories(hour: 12), 1086, accuracy: 1)
        XCTAssertEqual(try kilocalories(hour: 30), 2172, accuracy: 1)
    }

    func testTheMaximumChangesTheStrain() {
        let run = Array(repeating: 150, count: 60)
        func strain(_ maximum: Int) -> Double {
            LocalBiometricScorer.computeStrain(heartRates: run, maxHeartRate: maximum, sampleIntervalSeconds: 60).strain
        }
        XCTAssertGreaterThan(strain(166), strain(191))
    }

    func testAStateSavedBeforeStillDecodes() throws {
        let state = try JSONDecoder().decode(PersistedNoopState.self, from: JSONEncoder().encode(PersistedNoopState()))
        XCTAssertNil(state.maxHeartRate)
    }
}
