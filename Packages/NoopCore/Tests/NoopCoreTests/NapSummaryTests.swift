import Foundation
import Testing
@testable import NoopCore

@Suite("NapSummary — what the screens show of a nap")
struct NapSummaryTests {

    static func sleep(id: String, start: String, end: String, nap: Bool, asleepMilli: Int = 2_100_000) -> WhoopSleep {
        WhoopSleep(
            id: id, cycleId: 1, userId: 1, createdAt: end, updatedAt: end, start: start, end: end,
            timezoneOffset: "+01:00", nap: nap, scoreState: .scored,
            score: WhoopSleepScore(
                stageSummary: WhoopSleepStageSummary(
                    totalInBedTimeMilli: 2_400_000, totalAwakeTimeMilli: 2_400_000 - asleepMilli,
                    totalNoDataTimeMilli: 0, totalLightSleepTimeMilli: asleepMilli,
                    totalSlowWaveSleepTimeMilli: 0, totalRemSleepTimeMilli: 0,
                    sleepCycleCount: 1, disturbanceCount: 0
                ),
                sleepNeeded: WhoopSleepNeeded(baselineMilli: 0, needFromSleepDebtMilli: 0, needFromRecentStrainMilli: 0, needFromRecentNapMilli: 0),
                respiratoryRate: nil, sleepPerformancePercentage: 88, sleepConsistencyPercentage: nil,
                sleepEfficiencyPercentage: 87.5, stages: nil
            )
        )
    }

    @Test("A nap gives its start, end and time asleep")
    func readsNap() throws {
        let nap = try #require(NapSummary(Self.sleep(id: "n1", start: "2026-12-29T14:30:00+01:00", end: "2026-12-29T15:10:00+01:00", nap: true)))
        #expect(nap.id == "n1")
        #expect(nap.end.timeIntervalSince(nap.start) == 2_400)
        #expect(nap.asleepMilli == 2_100_000)
    }

    @Test("A main night, an unreadable date or a nap without score give nothing")
    func rejectsOthers() {
        #expect(NapSummary(Self.sleep(id: "s", start: "2026-12-29T00:00:00+01:00", end: "2026-12-29T07:00:00+01:00", nap: false)) == nil)
        #expect(NapSummary(Self.sleep(id: "x", start: "hier", end: "2026-12-29T15:10:00+01:00", nap: true)) == nil)
        let s = Self.sleep(id: "u", start: "2026-12-29T14:30:00+01:00", end: "2026-12-29T15:10:00+01:00", nap: true)
        let unscored = WhoopSleep(id: s.id, cycleId: s.cycleId, userId: s.userId, createdAt: s.createdAt, updatedAt: s.updatedAt,
                                  start: s.start, end: s.end, timezoneOffset: s.timezoneOffset, nap: true, scoreState: .unscorable, score: nil)
        #expect(NapSummary(unscored) == nil)
    }

    @Test("Naps of a list come in the order they happened")
    func sortsByStart() {
        let naps = NapSummary.list([
            Self.sleep(id: "late", start: "2026-12-29T17:00:00+01:00", end: "2026-12-29T17:30:00+01:00", nap: true),
            Self.sleep(id: "night", start: "2026-12-29T00:00:00+01:00", end: "2026-12-29T07:00:00+01:00", nap: false),
            Self.sleep(id: "early", start: "2026-12-29T13:00:00+01:00", end: "2026-12-29T13:40:00+01:00", nap: true),
        ])
        #expect(naps.map(\.id) == ["early", "late"])
    }
}
