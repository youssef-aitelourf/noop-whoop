import XCTest
@testable import NoopCore

final class NutritionTests: XCTestCase {
    private let paris = TimeZone(identifier: "Europe/Paris")!

    private func date(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }

    func testCaloriesFollowTheMacros() {
        XCTAssertEqual(MacroTargets.initial.kcal, 2030)
        XCTAssertEqual(MacroTargets(protein: 155, netCarbs: 200, fat: 70).kcal, 2050)
    }

    func testMealFollowsTheHour() {
        let expected: [(String, Meal)] = [
            ("2026-12-22T09:59:00Z", .breakfast), ("2026-12-22T10:00:00Z", .lunch),
            ("2026-12-22T14:00:00Z", .snack), ("2026-12-22T17:29:00Z", .snack),
            ("2026-12-22T17:30:00Z", .dinner), ("2026-12-22T22:30:00Z", .dinner),
        ]
        for (time, meal) in expected {
            XCTAssertEqual(Meal.suggested(at: date(time), timeZone: paris), meal, time)
        }
    }

    func testSharesAlwaysAddUpTo100() throws {
        let shares = try XCTUnwrap(MacroShares(Nutrients(protein: 9, netCarbs: 9, fat: 4)))
        XCTAssertEqual([shares.protein, shares.netCarbs, shares.fat, shares.alcohol], [34, 33, 33, 0])
        for protein in stride(from: 0.0, to: 30, by: 1.7) {
            for fat in stride(from: 0.3, to: 30, by: 2.3) {
                let shares = try XCTUnwrap(MacroShares(Nutrients(protein: protein, netCarbs: 11.1, fat: fat, alcohol: 0.7)))
                XCTAssertEqual(shares.protein + shares.netCarbs + shares.fat + shares.alcohol, 100)
            }
        }
        XCTAssertNil(MacroShares(.zero))
    }

    func testLiquidsAreCountedByVolume() {
        let oil = Food(
            id: "ciqual:1", source: .ciqual, name: "Huile d'olive", unit: .milliliters, gramsPerMl: 0.92,
            per100: Nutrients(kcal: 828, fat: 92)
        )
        XCTAssertEqual(oil.defaultServing.quantity, 100)
        XCTAssertEqual(oil.defaultServing.portion, FoodPortion(label: "ml", grams: 0.92))
        XCTAssertEqual(oil.nutrients(grams: 9.2).kcal, 82.8, accuracy: 0.001)
    }

    func testServerAddress() {
        XCTAssertEqual(NoopServerClient.baseURL(from: " noop.example.com/ ")?.absoluteString, "https://noop.example.com")
        XCTAssertEqual(NoopServerClient.baseURL(from: "http://localhost:8000")?.absoluteString, "http://localhost:8000")
        for refused in ["", "http://noop.example.com", "noop", "https://a:b@noop.example.com", "ftp://noop.example.com"] {
            XCTAssertNil(NoopServerClient.baseURL(from: refused), refused)
        }
    }

    func testServerFormats() throws {
        let json = """
        {"date":"2026-12-22","entries":[{"id":"6f0f6a0e-2f0b-4f4e-9d1a-0a4f7a3f1c55","date":"2026-12-22",
        "meal":"lunch","eaten_at":"2026-12-22T11:30:00.250000Z","food_id":"off:1","food_name":"Fromage","brand":null,
        "source":"off","quantity":2,"portion_label":"portion","grams":30,
        "nutrients":{"kcal":67.5,"protein":1,"net_carbs":2,"fat":6,"alcohol":0},
        "per_100":{"kcal":225,"protein":3,"net_carbs":6,"fat":20,"alcohol":0}}],
        "totals":{"kcal":67.5,"protein":1,"net_carbs":2,"fat":6,"alcohol":0},
        "goal":{"start_date":"2026-12-20","protein":150,"net_carbs":200,"fat":70,"kcal":2030}}
        """
        let day = try NoopServerClient.decoder.decode(NutritionDay.self, from: Data(json.utf8))
        XCTAssertEqual(day.entries(of: .lunch).first?.per100.kcal, 225)
        XCTAssertEqual(day.goal?.targets, .initial)
        // An older server, or a day kept by an older version, does not say when the food was logged.
        XCTAssertNil(day.entries.first?.createdAt)
        let dated = json.replacingOccurrences(of: "\"food_id\"", with: "\"created_at\":\"2026-12-22T13:53:22.004925Z\",\"food_id\"")
        XCTAssertNotNil(try NoopServerClient.decoder.decode(NutritionDay.self, from: Data(dated.utf8)).entries.first?.createdAt)

        let patch = try NoopServerClient.encoder.encode(EntryPatch(portionLabel: "g", grams: 45))
        XCTAssertEqual(
            try JSONSerialization.jsonObject(with: patch) as? NSDictionary, ["portion_label": "g", "grams": 45]
        )
    }

    // MARK: Calories burned

    private let profile = BodyProfile(birthDate: "1996-06-15", heightCm: 180, sex: .male)

    func testAge() {
        XCTAssertEqual(EnergyExpenditure.age(birthDate: "1996-06-15", on: "2026-06-14"), 29)
        XCTAssertEqual(EnergyExpenditure.age(birthDate: "1996-06-15", on: "2026-06-15"), 30)
        XCTAssertNil(EnergyExpenditure.age(birthDate: "?", on: "2026-06-15"))
    }

    func testPastDayWithoutStrap() throws {
        let run = ManualSession(date: "2026-12-21", sportId: 0, start: date("2026-12-21T17:00:00Z"), minutes: 30, steps: 5000)
        let burned = try XCTUnwrap(EnergyExpenditure.estimated(
            profile: profile, kilograms: 80, date: "2026-12-21", now: date("2026-12-22T11:00:00Z"),
            steps: 10000, meters: 8000, sessions: [run], timeZone: paris
        ))
        guard case .estimated(let resting, let daily, let walking, let sport) = burned else { return XCTFail("Not an estimate") }
        // 800 + 1125 - 150 + 5 ; 0.589 x 80 x 8 km, half of it during the run ; (9 - 1) x 80 x 0.5 h
        XCTAssertEqual(resting, 1780)
        XCTAssertEqual(daily, 356, accuracy: 0.001)
        XCTAssertEqual(walking, 188.5, accuracy: 0.1)
        XCTAssertEqual(sport, 320)
    }

    private func walking(steps: Int, meters: Double?) throws -> Double {
        let burned = try XCTUnwrap(EnergyExpenditure.estimated(
            profile: BodyProfile(birthDate: "1996-12-22", heightCm: 178, sex: .male), kilograms: 74.5,
            date: "2026-12-21", now: date("2026-12-22T11:00:00Z"), steps: steps, meters: meters, sessions: [], timeZone: paris
        ))
        guard case .estimated(_, _, let walking, _) = burned else { throw XCTSkip("Not an estimate") }
        return walking
    }

    /// 10 000 steps are 7.37 km at this height. 0.5 kcal per kg and km gave 275.
    func testTenThousandSteps() throws {
        XCTAssertEqual(try walking(steps: 10000, meters: nil), 325.6, accuracy: 0.5)
    }

    /// Steps of the watch, distance of an iPhone left at home: 2 km cannot be 10 000 steps.
    func testADistanceTooShortForTheStepsIsNotUsed() throws {
        XCTAssertEqual(try walking(steps: 10000, meters: 2000), try walking(steps: 10000, meters: nil))
        XCTAssertEqual(try walking(steps: 10000, meters: 6500), 287.2, accuracy: 0.5)
        XCTAssertEqual(try walking(steps: 0, meters: 1000), 44.2, accuracy: 0.5)
    }

    func testTodayCountsRestOnlyUpToNow() throws {
        let burned = try XCTUnwrap(EnergyExpenditure.estimated(
            profile: profile, kilograms: 80, date: "2026-12-22", now: date("2026-12-22T11:00:00Z"),
            steps: 0, meters: nil, sessions: [], timeZone: paris
        ))
        XCTAssertEqual(burned.total, 890 * 1.2, accuracy: 0.001)
    }

    func testUnspecifiedSexIsTheAverage() {
        let values = BodyProfile.Sex.allCases.map {
            EnergyExpenditure.restingPerDay(kilograms: 80, heightCm: 180, age: 30, sex: $0)
        }
        XCTAssertEqual(values[2], (values[0] + values[1]) / 2)
    }

    func testMeasuredTotalIsNotCountedTwice() {
        let burned = EnergyExpenditure.measured(cycleKilojoules: 10460, workoutKilojoules: [2092])
        XCTAssertEqual(burned, .measured(sport: 500, rest: 2000))
        XCTAssertNil(EnergyExpenditure.measured(cycleKilojoules: 0, workoutKilojoules: []))
    }

    func testStrapWornForPartOfTheDayDoesNotReplaceTheEstimate() {
        let estimated = EnergyBurned.estimated(resting: 1700, daily: 340, steps: 100, sport: 0)
        XCTAssertEqual(EnergyExpenditure.best(measured: .measured(sport: 0, rest: 300), estimated: estimated), estimated)
        let full = EnergyBurned.measured(sport: 300, rest: 2000)
        XCTAssertEqual(EnergyExpenditure.best(measured: full, estimated: estimated), full)
        XCTAssertEqual(EnergyExpenditure.best(measured: full, estimated: nil), full)
    }

    func testGoalOfADay() {
        let goals = [("2026-12-20", 150.0), ("2026-12-22", 160)].map {
            NutritionGoal(startDate: $0.0, protein: $0.1, netCarbs: 200, fat: 70, kcal: 0)
        }
        XCTAssertEqual(NutritionGoal.applying(on: "2026-12-01", from: goals)?.protein, 150)
        XCTAssertEqual(NutritionGoal.applying(on: "2026-12-21", from: goals)?.protein, 150)
        XCTAssertEqual(NutritionGoal.applying(on: "2026-12-25", from: goals.reversed())?.protein, 160)
        XCTAssertNil(NutritionGoal.applying(on: "2026-12-25", from: []))
    }

    func testAChangedEntryKeepsItsPlace() throws {
        func entry(_ name: String, grams: Double, id: UUID = UUID()) throws -> NutritionEntry {
            let json = """
            {"id":"\(id)","date":"2026-12-22","meal":"dinner","eaten_at":"2026-12-22T19:00:00Z","food_id":"ciqual:1",
             "food_name":"\(name)","source":"ciqual","quantity":\(grams),"portion_label":"g","grams":\(grams),
             "nutrients":{"kcal":\(grams),"protein":0,"net_carbs":0,"fat":0,"alcohol":0},
             "per_100":{"kcal":100,"protein":0,"net_carbs":0,"fat":0,"alcohol":0}}
            """
            return try NoopServerClient.decoder.decode(NutritionEntry.self, from: Data(json.utf8))
        }
        let id = UUID()
        let day = try NutritionDay(date: "2026-12-22", entries: [entry("A", grams: 10, id: id), entry("B", grams: 20)])
        let changed = try day.replacing(entry("A", grams: 30, id: id))
        XCTAssertEqual(changed.entries.map(\.grams), [30, 20])
        XCTAssertEqual(changed.totals.kcal, 50)
    }
}
