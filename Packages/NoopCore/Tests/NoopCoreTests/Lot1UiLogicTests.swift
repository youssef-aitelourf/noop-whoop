import Foundation
import Testing
@testable import NoopCore

@Suite("Lot 1 — DayMoment & HomeBoardFilter")
struct Lot1UiLogicTests {

    @Test("AmbientDayPhase maps every hour 0..23 and out-of-range wrapped hours deterministically")
    func dayMomentCoversAllHours() {
        for h in 0..<24 {
            let m = AmbientDayPhase.forHour(h)
            switch h {
            case 5..<11: #expect(m == .morning)
            case 11..<17: #expect(m == .day)
            case 17..<21: #expect(m == .evening)
            default: #expect(m == .night)
            }
        }
        // Negative and >= 24 wrap safely
        #expect(AmbientDayPhase.forHour(-1) == .night)
        #expect(AmbientDayPhase.forHour(24) == .night)
        #expect(AmbientDayPhase.forHour(29) == .morning)
    }

    @Test("HomeBoardFilter hides duplicate score tiles below ThreeScoresRow while keeping fallback modes")
    func homeBoardFilterAvoidsDuplicateScoreTiles() {
        let all: [HomeCard] = [.coach, .recovery, .strain, .sleep, .steps, .macros]

        // Standard strap mode: top 3 rings shown -> recovery/strain/sleep omitted from grid below
        #expect(HomeBoardFilter.showsThreeScoresRow(hasStrapData: true, oneColumn: false))
        let standardGrid = HomeBoardFilter.cardsForGrid(all, resized: [], hasStrapData: true, oneColumn: false)
        #expect(standardGrid == [.coach, .steps, .macros])

        // Resized flags still avoid duplicating the 3 scores
        let withResized = HomeBoardFilter.cardsForGrid(all, resized: [.recovery], hasStrapData: true, oneColumn: false)
        #expect(withResized == [.coach, .steps, .macros])

        // Accessibility one-column or no strap data: no 3-ring strip -> all cards preserved
        #expect(!HomeBoardFilter.showsThreeScoresRow(hasStrapData: true, oneColumn: true))
        #expect(HomeBoardFilter.cardsForGrid(all, resized: [], hasStrapData: true, oneColumn: true) == all)
        #expect(!HomeBoardFilter.showsThreeScoresRow(hasStrapData: false, oneColumn: false))
        #expect(HomeBoardFilter.cardsForGrid(all, resized: [], hasStrapData: false, oneColumn: false) == all)
    }
}
