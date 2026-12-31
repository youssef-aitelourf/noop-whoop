import NoopCore
import XCTest

/// The made-up naps lower the next night's need like real ones: their time asleep, capped at half the baseline.
final class SyntheticNapNeedTests: XCTestCase {
    func testNapLowersNextNightLikeRealNaps() {
        var checked = 0
        for seed in 1...6 {
            let sleeps = SyntheticWhoopGenerator.generate(scenario: .balanced, seed: UInt64(seed)).dataset.sleeps
                .sorted { $0.start < $1.start }
            for (index, night) in sleeps.enumerated() where !night.nap && index > 0 {
                let before = sleeps[index - 1]
                guard before.nap, let need = night.score?.sleepNeeded,
                      let napAsleep = before.score?.stageSummary.totalAsleepMilli else { continue }
                XCTAssertEqual(need.needFromRecentNapMilli, -min(napAsleep, need.baselineMilli / 2))
                checked += 1
            }
        }
        XCTAssertGreaterThan(checked, 0, "no made-up nap before a night")
    }
}
