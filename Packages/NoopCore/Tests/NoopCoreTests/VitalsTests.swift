import Foundation
import XCTest
@testable import NoopCore

final class VitalsTests: XCTestCase {
    private let reference = Date(timeIntervalSince1970: 1_765_800_000) // 2025-12-15 13:00 +01:00

    private func snapshot(journal: [String: JournalEntry] = [:]) -> DashboardSnapshot {
        let generated = SyntheticWhoopGenerator.generate(scenario: .balanced, seed: 42, referenceDate: reference)
        return NoopAnalyticsEngine.buildSnapshot(dataset: generated.dataset, journal: journal, scenario: .balanced)
    }

    private func day(
        recovery: WhoopRecovery? = nil,
        cycle: WhoopCycle? = nil,
        sleep: WhoopSleep? = nil,
        workouts: [WhoopWorkout] = [],
        calories: Int = 0
    ) -> DaySummary {
        DaySummary(
            date: "2025-12-15", cycleId: 1, recovery: recovery, cycle: cycle, sleep: sleep, naps: [],
            workouts: workouts, journal: nil, recoveryZone: .yellow,
            strainTarget: NoopAnalyticsEngine.strainTarget(for: 55), sleepDurationMilli: 0,
            sleepNeededMilli: 0, sleepDebtMilli: 0, caloriesBurned: calories
        )
    }

    // MARK: Weight

    func testWeightParsing() {
        XCTAssertEqual(WeightLog.parse("74,8"), 74.8)
        XCTAssertEqual(WeightLog.parse(" 74.8 kg "), 74.8)
        XCTAssertEqual(WeightLog.parse("30"), 30)
        XCTAssertEqual(WeightLog.parse("300"), 300)
        for invalid in ["", "abc", "748", "29,9", "300,1", "-70", "7 4", "nan", "inf", "1e2"] {
            XCTAssertNil(WeightLog.parse(invalid), invalid)
        }
    }

    func testWeightUpsertReplacesSameDayAndSorts() {
        var log = WeightLog.upserting(WeightEntry(date: "2025-12-15", kilograms: 75), into: [])
        log = WeightLog.upserting(WeightEntry(date: "2025-12-10", kilograms: 76), into: log)
        log = WeightLog.upserting(WeightEntry(date: "2025-12-15", kilograms: 74.8), into: log)
        XCTAssertEqual(log.map(\.date), ["2025-12-10", "2025-12-15"])
        XCTAssertEqual(log.last?.kilograms, 74.8)
        XCTAssertEqual(WeightLog.value(on: "2025-12-12", in: log), 76)
        XCTAssertEqual(WeightLog.value(on: "2025-12-20", in: log), 74.8)
        XCTAssertNil(WeightLog.value(on: "2025-12-09", in: log))
    }

    func testDatasetWeightReplacementKeepsEverythingElse() {
        let dataset = SyntheticWhoopGenerator.generate(scenario: .balanced, seed: 42, referenceDate: reference).dataset
        let updated = dataset.replacingWeight(68.2)
        XCTAssertEqual(updated.bodyMeasurement.weightKilogram, 68.2)
        XCTAssertEqual(updated.bodyMeasurement.heightMeter, dataset.bodyMeasurement.heightMeter)
        XCTAssertEqual(updated.replacingWeight(dataset.bodyMeasurement.weightKilogram), dataset)
    }

    // MARK: Trends

    func testTrendSeriesKeepsGapsAndCrossesMonths() {
        let values = ["2025-02-27": 1.0, "2025-03-02": 4.0]
        let points = TrendSeries.points(ending: "2025-03-02", count: 5) { values[$0] }
        XCTAssertEqual(points.map(\.date), ["2025-02-26", "2025-02-27", "2025-02-28", "2025-03-01", "2025-03-02"])
        XCTAssertEqual(points.map(\.value), [nil, 1, nil, nil, 4])
        XCTAssertTrue(TrendSeries.points(ending: "pas une date", count: 7) { _ in 1 }.isEmpty)
    }

    // MARK: Readings

    func testReadingsNeverTurnAbsenceIntoZero() {
        let empty = day()
        for metric in VitalsMetric.allCases {
            XCTAssertEqual(VitalsReader.reading(metric, in: empty), .missing)
        }
        for tile in VitalsTile.allCases {
            XCTAssertNil(VitalsReader.value(tile, in: empty), tile.rawValue)
        }
        let pending = WhoopRecovery(
            cycleId: 1, sleepId: "s", userId: 1, createdAt: "", updatedAt: "", scoreState: .pendingScore, score: nil
        )
        XCTAssertEqual(VitalsReader.reading(.recovery, in: day(recovery: pending)), .pending)
    }

    func testReadingsFollowTheRequestedDay() throws {
        let days = snapshot().days
        let first = try XCTUnwrap(days.first)
        XCTAssertEqual(VitalsReader.value(.hrv, in: first), first.recovery?.score?.hrvRmssdMilli)
        XCTAssertEqual(VitalsReader.value(.calories, in: first), Double(first.caloriesBurned))
        let recovery = try XCTUnwrap(first.recovery?.score?.recoveryScore)
        XCTAssertEqual(VitalsReader.reading(.recovery, in: first), .value(recovery))
    }

    func testFractionsUseEachScaleAndClamp() {
        XCTAssertEqual(VitalsReader.fraction(.strain, value: 0), 0)
        XCTAssertEqual(VitalsReader.fraction(.strain, value: 10.5), 0.5)
        XCTAssertEqual(VitalsReader.fraction(.strain, value: 21), 1)
        XCTAssertEqual(VitalsReader.fraction(.recovery, value: 78), 0.78)
        XCTAssertEqual(VitalsReader.fraction(.sleep, value: 140), 1)
        XCTAssertEqual(VitalsReader.fraction(.sleep, value: .nan), 0)
    }

    // MARK: Day selection

    func testTodayStaysReachableWithoutSensorData() {
        let days = ["2025-12-11", "2025-12-12"]
        XCTAssertEqual(DaySelection.available(dataDays: days, today: "2025-12-15"), days + ["2025-12-15"])
        XCTAssertEqual(DaySelection.available(dataDays: days, today: "2025-12-12"), days)
        XCTAssertEqual(DaySelection.available(dataDays: [], today: "2025-12-15"), ["2025-12-15"])
    }

    func testSelectionFollowsTheLatestDayButKeepsAPastOne() {
        func after(_ selected: String, today: String = "2025-12-13") -> String {
            DaySelection.afterRefresh(
                selected: selected, previousLatest: "2025-12-12",
                dataDays: ["2025-12-11", "2025-12-12", "2025-12-13"], today: today
            )
        }
        XCTAssertEqual(after("2025-12-12"), "2025-12-13")
        XCTAssertEqual(after("2025-12-11"), "2025-12-11")
        XCTAssertEqual(after("2025-12-15", today: "2025-12-15"), "2025-12-15")
        XCTAssertEqual(after("2025-12-14", today: "2025-12-15"), "2025-12-13")
    }

    func testLocalDayUsesTheGivenTimeZone() {
        let lateEvening = Date(timeIntervalSince1970: 1_765_839_600) // 2025-12-15 23:00 UTC
        XCTAssertEqual(LocalDay.key(for: lateEvening, timeZone: .gmt), "2025-12-15")
        XCTAssertEqual(LocalDay.key(for: lateEvening, timeZone: TimeZone(secondsFromGMT: 3600)!), "2025-12-16")
    }

    func testEmptyDayHasNoReading() {
        let day = NoopAnalyticsEngine.emptyDay(date: "2025-12-15")
        XCTAssertEqual(day.date, "2025-12-15")
        XCTAssertTrue(VitalsMetric.allCases.allSatisfy { VitalsReader.reading($0, in: day) == .missing })
    }

    // MARK: Example data freshness

    func testExampleDataGoesStaleOvernight() {
        let latest = snapshot().latestDay.date
        XCTAssertFalse(SyntheticWhoopGenerator.isStale(latestDay: latest, now: reference))
        XCTAssertTrue(SyntheticWhoopGenerator.isStale(latestDay: latest, now: reference.addingTimeInterval(86_400)))
    }

    // MARK: Saved state

    func testOldStateFileKeepsConversationsAndUnknownTilesAreIgnored() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("noop-old-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = NoopPersistence(fileURL: url)
        try store.saveState(PersistedNoopState(
            aiModel: "mon-modele",
            coachMessages: [CoachMessage(role: .user, content: "Bonjour")]
        ))

        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        for key in ["weights", "stepsByDay", "vitalsTiles", "journalEnabled"] { json.removeValue(forKey: key) }
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        let old = store.loadState()
        XCTAssertEqual(old.aiModel, "mon-modele")
        XCTAssertEqual(old.coachMessages.map(\.content), ["Bonjour"])
        XCTAssertNil(old.weights)
        XCTAssertEqual(VitalsTile.visible(from: old.vitalsTiles), VitalsTile.defaults)

        json["vitalsTiles"] = ["weight", "carte-du-futur", "calories"]
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        let future = store.loadState()
        XCTAssertEqual(future.coachMessages.count, 1)
        XCTAssertEqual(VitalsTile.visible(from: future.vitalsTiles), [.weight, .calories])
        XCTAssertEqual(VitalsTile.visible(from: []), [])
    }

    // MARK: Coach without a journal

    func testCoachDoesNotMentionTheJournalWhenItIsOff() async {
        let snapshot = snapshot()
        let service = NoopCoachService()
        let prompt = service.buildSystemPrompt(snapshot: snapshot, selectedDate: snapshot.latestDay.date)
        XCTAssertFalse(prompt.lowercased().contains("journal"))
        let reply = await service.reply(
            userMessage: "Fais-moi un bilan", history: [], snapshot: snapshot,
            selectedDate: snapshot.latestDay.date, apiKey: nil, provider: .auto, customModel: nil
        )
        XCTAssertFalse(reply.content.lowercased().contains("journal"), reply.content)
    }
}
