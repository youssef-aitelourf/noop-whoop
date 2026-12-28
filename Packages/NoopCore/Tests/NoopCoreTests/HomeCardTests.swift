import XCTest
@testable import NoopCore

final class HomeCardTests: XCTestCase {
    func testNewInstallShowsTheDefaults() {
        XCTAssertEqual(HomeCard.visible(saved: nil, tiles: nil), [.liveWorkout, .coach, .recovery, .sleep, .steps, .meals])
    }

    func testSavedTilesFollowWhatWasAlwaysShown() {
        XCTAssertEqual(
            HomeCard.visible(saved: nil, tiles: ["weight", "carte-du-futur", "calories"]),
            [.coach, .recovery, .sleep, .meals, .sessions, .weight, .calories]
        )
        // Every tile removed stays removed.
        XCTAssertEqual(HomeCard.visible(saved: nil, tiles: []), [.coach, .recovery, .sleep, .meals, .sessions])
    }

    func testSavedCardsWinAndSkipUnknownAndRepeatedNames() {
        XCTAssertEqual(
            HomeCard.visible(saved: ["hrv", "carte-du-futur", "coach", "hrv"], tiles: ["weight"]), [.hrv, .coach]
        )
        XCTAssertEqual(HomeCard.visible(saved: [], tiles: ["weight"]), [])
    }

    func testEveryTileIsACard() {
        for tile in VitalsTile.allCases {
            XCTAssertEqual(HomeCard(rawValue: tile.rawValue)?.tile, tile)
        }
        XCTAssertEqual(HomeCard.allCases.compactMap(\.tile).count, VitalsTile.allCases.count)
    }

    func testMoveStopsAtTheEnds() {
        let cards: [HomeCard] = [.coach, .hrv, .steps]
        XCTAssertEqual(HomeCard.moved(.steps, by: -1, in: cards), [.coach, .steps, .hrv])
        XCTAssertEqual(HomeCard.moved(.coach, by: -1, in: cards), cards)
        XCTAssertEqual(HomeCard.moved(.coach, by: 9, in: cards), [.hrv, .steps, .coach])
        XCTAssertEqual(HomeCard.moved(.meals, by: 1, in: cards), cards)
    }

    func testHalfCardsGoByTwoAndALonelyOneTakesItsRow() {
        XCTAssertEqual(
            HomeItem.rows([.coach, .steps, .meals, .hrv, .sleep, .strain, .calories, .rhr]),
            [
                [.card(.coach)], [.card(.steps), .card(.meals)], [.card(.hrv)], [.card(.sleep)],
                [.card(.strain), .card(.calories)], [.card(.rhr)],
            ]
        )
        XCTAssertEqual(HomeItem.rows([.steps, .meals], oneColumn: true), [[.card(.steps)], [.card(.meals)]])
        XCTAssertEqual(HomeItem.rows([]), [])
    }

    func testAResizedCardTakesItsOtherWidth() {
        XCTAssertEqual(
            HomeItem.rows([.sleep, .weight, .steps, .meals], resized: [.sleep, .weight, .steps]),
            [[.card(.sleep), .card(.weight)], [.card(.steps)], [.card(.meals)]]
        )
        // Every card has both: these two go down to half a row.
        XCTAssertEqual(HomeItem.rows([.coach, .night], resized: [.coach, .night]), [[.card(.coach), .card(.night)]])
    }

    func testEveryCardTakesBothSizes() {
        for card in HomeCard.allCases {
            XCTAssertNotEqual(card.size(resized: []), card.size(resized: [card]), card.rawValue)
        }
        XCTAssertEqual(HomeCard.coach.size(resized: []), .large)
        XCTAssertEqual(HomeCard.steps.size(resized: []), .small)
        XCTAssertEqual(HomeCard.steps.size(resized: [.steps]), .large)
        XCTAssertEqual(HomeCardSize.small.days, 3)
        XCTAssertEqual(HomeCardSize.large.days, 7)
    }

    func testWithoutStrapDataOneTileStandsForRecoveryAndStrain() {
        XCTAssertEqual(
            HomeItem.rows([.sleep, .strain, .steps, .recovery], hasStrapData: false),
            [[.card(.sleep)], [.strap], [.card(.steps)]]
        )
        XCTAssertEqual(HomeItem.rows([.sleep], hasStrapData: false), [[.card(.sleep)]])
    }

    func testStateSavedBeforeTheHomeCardsStillLoads() throws {
        let state = PersistedNoopState(vitalsTiles: ["weight"], homeCards: ["coach"])
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        json.removeValue(forKey: "homeCards")
        json.removeValue(forKey: "resizedCards")
        let old = try JSONDecoder().decode(PersistedNoopState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.homeCards)
        XCTAssertNil(old.resizedCards)
        XCTAssertEqual(old.vitalsTiles, ["weight"])
    }

    func testTheFirstSuggestedQuestionIsAboutThePage() {
        var input = CoachAdvice.Input()
        input.asleepMinutes = 420
        input.steps = 3000
        input.eatenKcal = 800
        XCTAssertEqual(CoachAdvice(input, page: .home).questions.first, .daySummary)
        XCTAssertEqual(CoachAdvice(input, page: .activity).questions.first, .moveMore)
        XCTAssertEqual(CoachAdvice(input, page: .sleep).questions.first, .explainSleep)
        XCTAssertEqual(CoachAdvice(input, page: .nutrition).questions.first, .calories)
        XCTAssertEqual(CoachAdvice(input, page: .sleep).questions.count, 3)
        XCTAssertEqual(Set(CoachAdvice(input, page: .sleep).questions).count, 3)
        XCTAssertEqual(CoachAdvice(CoachAdvice.Input(), page: .sleep).questions.first, .trackSleep)
    }
}
