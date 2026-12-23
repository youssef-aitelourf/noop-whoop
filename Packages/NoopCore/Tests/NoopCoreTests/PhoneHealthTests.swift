import Foundation
import XCTest
@testable import NoopCore

final class PhoneHealthTests: XCTestCase {
    private let paris = TimeZone(identifier: "Europe/Paris")!

    private func date(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)!
    }

    private func sample(_ stage: SleepStage, _ start: String, _ end: String) -> SleepSample {
        SleepSample(stage: stage, start: date(start), end: date(end))
    }

    private var emptySnapshot: DashboardSnapshot {
        NoopAnalyticsEngine.buildSnapshot(dataset: .noWhoopData(), journal: [:], scenario: .balanced)
    }

    private var whoopSnapshot: DashboardSnapshot {
        let generated = SyntheticWhoopGenerator.generate(scenario: .balanced, seed: 42).dataset
        return NoopAnalyticsEngine.buildSnapshot(
            dataset: generated.with(source: .live), journal: [:], scenario: .balanced
        )
    }

    // MARK: No example value

    func testEmptyPhoneSnapshotHoldsNoValue() {
        let snapshot = emptySnapshot
        XCTAssertEqual(snapshot.mode, .phone)
        XCTAssertTrue(snapshot.days.isEmpty)
        XCTAssertTrue(snapshot.healthMonitor.isEmpty)
        XCTAssertEqual(snapshot.latestDay.date, LocalDay.today)
        XCTAssertEqual(snapshot.latestDay.strainTarget.max, 0)
        XCTAssertEqual(snapshot.bodyMeasurement, WhoopBodyMeasurement(heightMeter: 0, weightKilogram: 0, maxHeartRate: 0))
        XCTAssertEqual(snapshot.profile.firstName, "")
        let b = snapshot.baselines
        XCTAssertEqual([b.avgRecovery, b.avgHrv, b.avgRhr, b.avgSpo2, b.avgSkinTemp, b.avgRespiratoryRate], Array(repeating: 0, count: 6))
    }

    func testEmptyPhoneTelemetryOmitsEverythingUnknown() {
        let snapshot = emptySnapshot
        let context = CoachTelemetryBuilder.build(snapshot: snapshot, selectedDate: LocalDay.today, athleteMemory: [])
        XCTAssertNil(context.recoveryZone)
        XCTAssertNil(context.strainTargetMin)
        XCTAssertNil(context.acwr)
        XCTAssertNil(context.illnessRiskLevel)
        XCTAssertNil(context.appleHealth)
        let json = CoachTelemetryBuilder.prettyJSON(context)
        for key in ["recoveryZone", "strainTarget", "acuteLoad7d", "chronicLoad28d", "acwr", "monotony",
                    "workoutsLast7dCount", "zoneDistribution7d", "illnessRiskLevel", "sleepDurationHours"] {
            XCTAssertFalse(json.contains(key), key)
        }
    }

    func testEmptyPhonePromptAndLocalAnswerInventNothing() async {
        let service = NoopCoachService()
        let snapshot = emptySnapshot
        let prompt = service.buildSystemPrompt(snapshot: snapshot, selectedDate: LocalDay.today)
        let questions = ["Bilan", "À quelle heure me coucher ?", "Quelle séance ?", "Suis-je en surentraînement ?"]
        var texts = [prompt]
        for question in questions {
            let reply = await service.reply(
                userMessage: question, history: [], snapshot: snapshot, selectedDate: LocalDay.today, apiKey: nil
            )
            texts.append(reply.content)
        }
        for text in texts {
            for invented in ["75.4", "75,4", "97", "14.5", "33.4", "54", "0.0 / 21", "bpm", "Youssef", "Zone Jaune", "Mensurations"] {
                XCTAssertFalse(text.contains(invented), "\(invented) in \(text)")
            }
        }
        XCTAssertTrue(prompt.contains("inconnu"))
    }

    func testPromptWithPhoneDataOnlyGivesWhatExistsWithItsSource() {
        let today = LocalDay.today
        let phone = CoachPhoneData(
            days: [today: PhoneHealthDay(date: today, asleepMinutes: 432, restingHeartRate: 61, hrvSdnn: 48)],
            steps: [today: 8123]
        )
        let prompt = NoopCoachService().buildSystemPrompt(
            snapshot: emptySnapshot, selectedDate: today, phone: phone
        )
        XCTAssertTrue(prompt.contains("Apple Santé"))
        XCTAssertTrue(prompt.contains("7h12"))
        XCTAssertTrue(prompt.contains("61 bpm"))
        XCTAssertTrue(prompt.contains("SDNN"))
        XCTAssertTrue(prompt.contains("8123"))
        XCTAssertFalse(prompt.contains("SpO2 :"))
    }

    // MARK: WHOOP wins

    func testWhoopWinsOverAppleHealth() throws {
        let snapshot = whoopSnapshot
        let day = snapshot.latestDay
        let phone = PhoneHealthDay(date: day.date, asleepMinutes: 1, restingHeartRate: 199, hrvSdnn: 222, activeKcal: 321)

        let reading = try XCTUnwrap(VitalsSources.reading(.rhr, day: day, phone: phone))
        XCTAssertFalse(reading.fromHealth)
        XCTAssertNotEqual(reading.value, 199)
        XCTAssertEqual(VitalsSources.reading(.rhr, day: nil, phone: phone)?.value, 199)

        let rest = try XCTUnwrap(phone.filling(day))
        XCTAssertNil(rest.asleepMinutes)
        XCTAssertNil(rest.restingHeartRate)
        XCTAssertNil(rest.hrvSdnn)
        XCTAssertEqual(rest.activeKcal, 321)

        let prompt = NoopCoachService().buildSystemPrompt(
            snapshot: snapshot, selectedDate: day.date, phone: CoachPhoneData(days: [day.date: phone])
        )
        XCTAssertFalse(prompt.contains("199"))
        XCTAssertFalse(prompt.contains("- VFC (SDNN)"))
    }

    func testHrvSeriesNeverMixesTheTwoMeasures() {
        let snapshot = whoopSnapshot
        let day = snapshot.latestDay
        let days = [day.date: day]
        let phone = ["2000-01-01": PhoneHealthDay(date: "2000-01-01", hrvSdnn: 40)]
        let dates = ["2000-01-01", day.date]

        XCTAssertEqual(Set(VitalsSources.series(.hrv, dates: dates, shown: day.date, days: days, phone: phone).keys), [day.date])
        XCTAssertEqual(Set(VitalsSources.series(.hrv, dates: dates, shown: "2000-01-01", days: days, phone: phone).keys), ["2000-01-01"])
        // Resting heart rate is the same measure in both, so the holes are filled.
        let rhr = ["2000-01-01": PhoneHealthDay(date: "2000-01-01", restingHeartRate: 60)]
        XCTAssertEqual(VitalsSources.series(.rhr, dates: dates, shown: day.date, days: days, phone: rhr).count, 2)
        XCTAssertEqual(
            VitalsSources.series(.rhr, dates: dates, shown: day.date, days: days, phone: rhr, singleSource: true).count, 1
        )
    }

    // MARK: Old saved states

    func testSavedStrapAndAccountModesBecomeMyData() {
        XCTAssertEqual(DataMode.bluetooth.choice, .phone)
        XCTAssertEqual(DataMode.live.choice, .phone)
        XCTAssertEqual(DataMode.phone.choice, .phone)
        XCTAssertEqual(DataMode.synthetic.choice, .synthetic)
    }

    func testOldStateStillDecodes() throws {
        let json = """
        {"mode":"bluetooth","scenario":"balanced","aiProvider":"auto","aiModel":"","whoopRedirectUri":"noop://callback",
         "journal":{},"coachMessages":[],
         "healthKit":{"isEnabled":true,"syncWeight":true,"syncSteps":true,"syncNutrition":true,"syncWorkouts":true}}
        """
        let state = try JSONDecoder().decode(PersistedNoopState.self, from: Data(json.utf8))
        XCTAssertEqual(state.mode, .bluetooth)
        XCTAssertNil(state.phoneDays)
        XCTAssertNil(state.realDataSince)
        XCTAssertEqual(state.healthKit?.readsVitals, true)
    }

    // MARK: Strap data without a weight

    func testStrapDataWithoutWeightGivesNoCalories() {
        let start = Int64(date("2026-12-01T12:00:00Z").timeIntervalSince1970)
        let samples = (0..<600).map { BleSensorSample(timestamp: start + Int64($0) * 10, heartRate: 110) }
        let dataset = WhoopDataset.strap(samples: samples, weight: nil)
        XCTAssertFalse(dataset.cycles.isEmpty)
        XCTAssertEqual(dataset.cycles.compactMap { $0.score?.kilojoules }.reduce(0, +), 0)
        XCTAssertEqual(dataset.bodyMeasurement, WhoopBodyMeasurement(heightMeter: 0, weightKilogram: 0, maxHeartRate: 0))
        XCTAssertGreaterThan(WhoopDataset.strap(samples: samples, weight: 70).cycles.compactMap { $0.score?.kilojoules }.reduce(0, +), 0)
    }

    func testStrapDataWinsOverTheAccountAndNothingIsEmpty() {
        let account = SyntheticWhoopGenerator.generate(scenario: .balanced, seed: 42).dataset.with(source: .live)
        let strap = account.with(source: .bluetooth)
        XCTAssertEqual(WhoopDataset.real(strap: strap, account: account).source, .bluetooth)
        XCTAssertEqual(WhoopDataset.real(strap: nil, account: account).source, .live)
        XCTAssertEqual(WhoopDataset.real(strap: .noWhoopData(), account: nil).source, .phone)
    }

    // MARK: Tiles

    func testTilesKeepTheSavedOrderAndMove() {
        let saved = ["weight", "hrv", "unknown", "steps", "hrv"]
        XCTAssertEqual(VitalsTile.visible(from: saved), [.weight, .hrv, .steps])
        XCTAssertEqual(VitalsTile.moved(.steps, by: -1, in: [.weight, .hrv, .steps]), [.weight, .steps, .hrv])
        XCTAssertEqual(VitalsTile.moved(.weight, by: -1, in: [.weight, .hrv]), [.weight, .hrv])
        XCTAssertEqual(VitalsTile.moved(.weight, by: 9, in: [.weight, .hrv, .steps]), [.hrv, .steps, .weight])
    }

    // MARK: Usual range

    func testUsualRangeNeedsSevenValues() throws {
        XCTAssertNil(VitalsSources.usualRange([1, 2, 3, 4, 5, 6]))
        let range = try XCTUnwrap(VitalsSources.usualRange([2, 4, 4, 4, 5, 5, 7, 9]))
        XCTAssertEqual(range.lowerBound, 3, accuracy: 1e-9)
        XCTAssertEqual(range.upperBound, 7, accuracy: 1e-9)
    }

    // MARK: Sleep

    func testOverlappingSleepSourcesCountOnceAndNightBelongsToWakingDay() throws {
        let nights = PhoneSleep.days(from: [
            sample(.inBed, "2026-12-01T22:00:00+01:00", "2026-12-02T07:00:00+01:00"),
            sample(.asleep, "2026-12-01T23:00:00+01:00", "2026-12-02T06:00:00+01:00"),
            sample(.core, "2026-12-01T23:00:00+01:00", "2026-12-02T02:00:00+01:00"),
            sample(.deep, "2026-12-02T01:00:00+01:00", "2026-12-02T02:00:00+01:00"),
            sample(.awake, "2026-12-02T02:00:00+01:00", "2026-12-02T02:30:00+01:00"),
            sample(.rem, "2026-12-02T02:30:00+01:00", "2026-12-02T03:00:00+01:00"),
        ], timeZone: paris)
        XCTAssertEqual(Array(nights.keys), ["2026-12-02"])
        let night = try XCTUnwrap(nights["2026-12-02"])
        XCTAssertEqual(night.asleepMinutes, 390)
        XCTAssertEqual(night.deepMinutes, 60)
        XCTAssertEqual(night.remMinutes, 30)
        XCTAssertEqual(night.coreMinutes, 120)
        XCTAssertEqual(night.awakeMinutes, 30)
    }

    func testInBedAloneIsNotSleep() {
        let nights = PhoneSleep.days(
            from: [sample(.inBed, "2026-12-01T22:00:00+01:00", "2026-12-02T07:00:00+01:00")], timeZone: paris
        )
        XCTAssertTrue(nights.isEmpty)
    }

    func testPartOfTheNightBeforeMidnightStaysWithTheWakingDay() {
        let nights = PhoneSleep.days(from: [
            sample(.asleep, "2026-12-01T22:00:00+01:00", "2026-12-01T23:30:00+01:00"),
            sample(.asleep, "2026-12-01T23:50:00+01:00", "2026-12-02T06:00:00+01:00"),
        ], timeZone: paris)
        XCTAssertEqual(nights["2026-12-02"]?.asleepMinutes, 460)
        XCTAssertNil(nights["2026-12-02"]?.deepMinutes)
        XCTAssertNil(nights["2026-12-01"])
    }

    func testCoveredHoursIgnoreOverlaps() {
        let start = date("2026-12-01T00:00:00Z")
        let intervals = [
            DateInterval(start: start, duration: 7200),
            DateInterval(start: start.addingTimeInterval(3600), duration: 7200),
        ]
        XCTAssertEqual(PhoneSleep.hours(covered: intervals), 3)
    }

    // MARK: Energy

    func testHealthEnergyNeedsBothPartsAndMostOfTheDay() {
        var day = PhoneHealthDay(date: "2026-12-01", activeKcal: 500, restingKcal: 1600, restingHours: 23)
        XCTAssertEqual(EnergyExpenditure.measured(health: day, elapsedHours: 24), .measured(sport: 500, rest: 1600))
        day.restingHours = 10
        XCTAssertNil(EnergyExpenditure.measured(health: day, elapsedHours: 24))
        XCTAssertNotNil(EnergyExpenditure.measured(health: day, elapsedHours: 12))
        day.activeKcal = nil
        XCTAssertNil(EnergyExpenditure.measured(health: day, elapsedHours: 12))
    }

    // MARK: Cache

    func testNewSyncReplacesItsWindowAndKeepsOlderDays() {
        let old = [
            "2026-10-01": PhoneHealthDay(date: "2026-10-01", restingHeartRate: 50),
            "2026-12-01": PhoneHealthDay(date: "2026-12-01", restingHeartRate: 51),
            "2026-12-02": PhoneHealthDay(date: "2026-12-02", restingHeartRate: 52),
            "2026-08-01": PhoneHealthDay(date: "2026-08-01", restingHeartRate: 53),
        ]
        let merged = PhoneHealthDay.merging(
            old, imported: ["2026-12-02": PhoneHealthDay(date: "2026-12-02", restingHeartRate: 60)],
            from: "2026-11-03", keepingFrom: "2026-09-01"
        )
        XCTAssertEqual(merged.keys.sorted(), ["2026-10-01", "2026-12-02"])
        XCTAssertEqual(merged["2026-12-02"]?.restingHeartRate, 60)
    }

    func testLastThirtyDaysCanBeOpened() {
        let days = DaySelection.lastDays(30, today: "2026-12-23", adding: ["2026-10-01", "2026-12-20"])
        XCTAssertEqual(days.count, 31)
        XCTAssertEqual(days.first, "2026-10-01")
        XCTAssertEqual(days[1], "2026-11-24")
        XCTAssertEqual(days.last, "2026-12-23")
    }
}
