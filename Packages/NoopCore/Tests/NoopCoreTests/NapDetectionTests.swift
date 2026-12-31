import Foundation
import Testing
@testable import NoopCore

/// Naps over 24 h: 3D stillness + the strap's own sleep state (frame[84] bits 4-5).
@Suite("Nap detection over 24 h")
struct NapDetectionTests {

    enum Kind {
        case moving(hr: Int)
        case still(hr: Int, strapState: @Sendable (Int) -> Int?)
    }

    static let maxHR = 191
    static let profile = WhoopProfile(userId: 1, email: "test@noop.local", firstName: "Test", lastName: "User")
    static let body = WhoopBodyMeasurement(heightMeter: 1.78, weightKilogram: 75.0, maxHeartRate: maxHR)

    static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        return cal
    }

    /// Local midnight of 29 Dec 2026.
    static var day0: Int64 {
        Int64(calendar.date(from: DateComponents(year: 2026, month: 12, day: 29))!.timeIntervalSince1970)
    }

    static func block(_ from: Int64, _ to: Int64, _ kind: Kind, step: Int64 = 2) -> [BleSensorSample] {
        stride(from: from, to: to, by: Int(step)).map { ts in
            switch kind {
            case .moving(let hr):
                let angle = Double(ts) * 0.15
                let gx = cos(angle) * 0.7, gy = sin(angle) * 0.7, gz = 0.14
                return BleSensorSample(
                    timestamp: ts, heartRate: hr, rrIntervalsMs: [60_000 / max(1, hr)],
                    accelMagnitudeG: (gx * gx + gy * gy + gz * gz).squareRoot(),
                    accelX: gx, accelY: gy, accelZ: gz, strapSleepState: 0, source: .historical
                )
            case .still(let hr, let state):
                return BleSensorSample(
                    timestamp: ts, heartRate: hr, rrIntervalsMs: hr > 0 ? [60_000 / hr] : [],
                    accelMagnitudeG: 0.952, accelX: 0.05, accelY: 0.05, accelZ: 0.952,
                    strapSleepState: state(Int(ts)), source: .historical
                )
            }
        }
    }

    static func h(_ hours: Double) -> Int64 { day0 + Int64(hours * 3_600) }

    /// 60 % of seconds asleep (2), the rest still (1).
    static let mostlyAsleep: @Sendable (Int) -> Int? = { ts in ts % 10 < 6 ? 2 : 1 }

    static func afternoon(nap: Kind?, napFrom: Double = 15, napTo: Double = 15 + 38.0 / 60) -> [BleSensorSample] {
        block(h(12), h(napFrom), .moving(hr: 82))
            + (nap.map { block(h(napFrom), h(napTo), $0) } ?? block(h(napFrom), h(napTo), .moving(hr: 82)))
            + block(h(napTo), h(18), .moving(hr: 82))
    }

    @Test("38 still minutes at HR 63 with the strap asleep 60 % of the time give one nap")
    func detectsAfternoonNapCorroboratedByStrap() throws {
        let naps = SleepStagerV2Port.detectNaps(
            in: Self.afternoon(nap: .still(hr: 63, strapState: Self.mostlyAsleep)),
            excluding: [], maxUserHR: Self.maxHR
        )
        #expect(naps.count == 1)
        let nap = try #require(naps.first)
        #expect(abs(nap.startUnix - Self.h(15)) <= 5 * 60)
        #expect(nap.endUnix - nap.startUnix >= 30 * 60)
        #expect(nap.endUnix - nap.startUnix <= 40 * 60)
        #expect(nap.asleepMilli > 0)
        #expect(nap.asleepMilli <= Int(nap.endUnix - nap.startUnix) * 1_000)
        #expect(nap.strapAsleepFraction >= 0.5)
    }

    @Test("Without the strap sleep state (old rows) no nap is invented")
    func noNapWhenStrapStateMissing() {
        let naps = SleepStagerV2Port.detectNaps(
            in: Self.afternoon(nap: .still(hr: 63, strapState: { _ in nil })),
            excluding: [], maxUserHR: Self.maxHR
        )
        #expect(naps.isEmpty)
    }

    @Test("Without a night for 50 h, a nap across a 24 h slice limit is found once and whole")
    func napAcrossSliceLimitCountsOnce() throws {
        // Slices start at the first sample (h 0): the limit is at h 24, the nap 23:40 → 0:20.
        let samples = Self.block(Self.h(0), Self.h(23 + 40.0 / 60), .moving(hr: 82))
            + Self.block(Self.h(23 + 40.0 / 60), Self.h(24 + 20.0 / 60), .still(hr: 63, strapState: Self.mostlyAsleep))
            + Self.block(Self.h(24 + 20.0 / 60), Self.h(50), .moving(hr: 82))
        let naps = LocalBiometricScorer.detectNapsBetweenNights(samples, nights: [], maxUserHR: Self.maxHR)
        #expect(naps.count == 1)
        let nap = try #require(naps.first)
        #expect(nap.endUnix - nap.startUnix >= 30 * 60)
    }

    @Test("Two 25-min rests 8 min apart are two naps, not one of 58 min")
    func twoRestsAreTwoNaps() {
        let samples = Self.block(Self.h(12), Self.h(14), .moving(hr: 82))
            + Self.block(Self.h(14), Self.h(14 + 25.0 / 60), .still(hr: 63, strapState: Self.mostlyAsleep))
            + Self.block(Self.h(14 + 25.0 / 60), Self.h(14 + 33.0 / 60), .moving(hr: 82))
            + Self.block(Self.h(14 + 33.0 / 60), Self.h(14 + 58.0 / 60), .still(hr: 63, strapState: Self.mostlyAsleep))
            + Self.block(Self.h(14 + 58.0 / 60), Self.h(17), .moving(hr: 82))
        let naps = SleepStagerV2Port.detectNaps(in: samples, excluding: [], maxUserHR: Self.maxHR)
        #expect(naps.count == 2)
    }

    @Test("Moving 3 min in the middle of a 48-min nap keeps one nap")
    func shortStirKeepsOneNap() {
        let samples = Self.block(Self.h(12), Self.h(14), .moving(hr: 82))
            + Self.block(Self.h(14), Self.h(14 + 22.0 / 60), .still(hr: 63, strapState: Self.mostlyAsleep))
            + Self.block(Self.h(14 + 22.0 / 60), Self.h(14 + 25.0 / 60), .moving(hr: 70))
            + Self.block(Self.h(14 + 25.0 / 60), Self.h(14 + 48.0 / 60), .still(hr: 63, strapState: Self.mostlyAsleep))
            + Self.block(Self.h(14 + 48.0 / 60), Self.h(17), .moving(hr: 82))
        let naps = SleepStagerV2Port.detectNaps(in: samples, excluding: [], maxUserHR: Self.maxHR)
        #expect(naps.count == 1)
    }

    @Test("A short nap starting 2 min before a slice limit is still found")
    func shortNapJustBeforeSliceLimitIsFound() throws {
        // Limit at h 24; a 22-min nap 23:58 → 0:20, so its trimmed start falls after the limit.
        let samples = Self.block(Self.h(0), Self.h(24 - 2.0 / 60), .moving(hr: 82))
            + Self.block(Self.h(24 - 2.0 / 60), Self.h(24 + 20.0 / 60), .still(hr: 63, strapState: Self.mostlyAsleep))
            + Self.block(Self.h(24 + 20.0 / 60), Self.h(50), .moving(hr: 82))
        let naps = LocalBiometricScorer.detectNapsBetweenNights(samples, nights: [], maxUserHR: Self.maxHR)
        #expect(naps.count == 1)
    }

    @Test("Two naps at 2:30 on the night the clocks go back get two ids")
    func napIdsDifferAcrossFallBack() {
        let paris = TimeZone(identifier: "Europe/Paris")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = paris
        // 31/10/2027: 2:30 summer time (00:30 UTC), then 2:30 winter time (01:30 UTC).
        let ids = [Int64(1_824_942_600), 1_824_946_200].map { start in
            LocalBiometricScorer.buildNapSleep(
                SleepStagerV2Port.NapResult(startUnix: start, endUnix: start + 1_500, asleepMilli: 1_200_000, strapAsleepFraction: 0.7),
                cycleId: 1, userId: 1, dateStr: "2027-10-31", calendar: calendar, timeZone: paris, timezoneOffset: "+01:00"
            ).id
        }
        #expect(ids[0] != ids[1])
        #expect(ids[0] == "ble-nap-1824942600")
    }

    @Test("Two still hours at a desk with the strap awake are not a nap")
    func noNapForStillDeskWithStrapAwake() {
        let naps = SleepStagerV2Port.detectNaps(
            in: Self.afternoon(nap: .still(hr: 70, strapState: { _ in 0 }), napFrom: 14, napTo: 16),
            excluding: [], maxUserHR: Self.maxHR
        )
        #expect(naps.isEmpty)
    }

    @Test("A strap lying on a table (HR 0) is not a nap")
    func noNapForStrapOnTable() {
        let naps = SleepStagerV2Port.detectNaps(
            in: Self.afternoon(nap: .still(hr: 0, strapState: { _ in 2 })),
            excluding: [], maxUserHR: Self.maxHR
        )
        #expect(naps.isEmpty)
    }

    @Test("Still periods shorter than 20 min or longer than 3 h are not naps")
    func napDurationBounds() {
        let short = SleepStagerV2Port.detectNaps(
            in: Self.afternoon(nap: .still(hr: 63, strapState: Self.mostlyAsleep), napFrom: 15, napTo: 15.25),
            excluding: [], maxUserHR: Self.maxHR
        )
        #expect(short.isEmpty)
        let long = SleepStagerV2Port.detectNaps(
            in: Self.block(Self.h(9), Self.h(10), .moving(hr: 82))
                + Self.block(Self.h(10), Self.h(13.5), .still(hr: 63, strapState: Self.mostlyAsleep))
                + Self.block(Self.h(13.5), Self.h(15), .moving(hr: 82)),
            excluding: [], maxUserHR: Self.maxHR
        )
        #expect(long.isEmpty)
    }

    @Test("A still period within 30 min of the main sleep is not counted again")
    func noNapRightAfterOrBeforeMainSleep() {
        let night = Self.h(-1)...Self.h(7)
        let afterWake = Self.block(Self.h(7), Self.h(7.25), .moving(hr: 80))
            + Self.block(Self.h(7.25), Self.h(7.95), .still(hr: 60, strapState: Self.mostlyAsleep))
            + Self.block(Self.h(7.95), Self.h(9), .moving(hr: 80))
        #expect(SleepStagerV2Port.detectNaps(in: afterWake, excluding: [night], maxUserHR: Self.maxHR).isEmpty)

        let nextNight = Self.h(23.4)...Self.h(31)
        let beforeBed = Self.block(Self.h(21), Self.h(22.3), .moving(hr: 80))
            + Self.block(Self.h(22.3), Self.h(23.1), .still(hr: 60, strapState: Self.mostlyAsleep))
            + Self.block(Self.h(23.1), Self.h(23.4), .moving(hr: 80))
        #expect(SleepStagerV2Port.detectNaps(in: beforeBed, excluding: [nextNight], maxUserHR: Self.maxHR).isEmpty)
    }

    @Test("Need reduction is the nap time asleep, capped at half the baseline")
    func napNeedReduction() {
        #expect(LocalBiometricScorer.napNeedReductionMilli(napAsleepMilli: [], baselineMilli: 27_360_000) == 0)
        #expect(LocalBiometricScorer.napNeedReductionMilli(napAsleepMilli: [2_400_000], baselineMilli: 27_360_000) == -2_400_000)
        #expect(LocalBiometricScorer.napNeedReductionMilli(napAsleepMilli: [21_600_000], baselineMilli: 27_360_000) == -13_680_000)
    }

    // MARK: - buildDataset

    static func twoNights(nap: Bool) -> [BleSensorSample] {
        let sleeping = Kind.still(hr: 52, strapState: { _ in 2 })
        return block(h(-1), h(7), sleeping)
            + block(h(7), h(15), .moving(hr: 82))
            + (nap ? block(h(15), h(15 + 40.0 / 60), .still(hr: 63, strapState: mostlyAsleep))
                   : block(h(15), h(15 + 40.0 / 60), .moving(hr: 82)))
            + block(h(15 + 40.0 / 60), h(23), .moving(hr: 82))
            + block(h(23), h(31), sleeping)
            + block(h(31), h(33), .moving(hr: 82))
    }

    static func dataset(nap: Bool) -> WhoopDataset {
        LocalBiometricScorer.buildDataset(
            from: twoNights(nap: nap), profile: profile, bodyMeasurement: body,
            referenceDate: Date(timeIntervalSince1970: TimeInterval(h(34)))
        )
    }

    @Test("A detected nap becomes a nap sleep of its day and lowers the next night's need")
    func napReducesNextNightNeed() throws {
        let data = Self.dataset(nap: true)
        let naps = data.sleeps.filter(\.nap)
        #expect(naps.count == 1)
        let nap = try #require(naps.first)
        #expect(nap.id.hasPrefix("ble-nap-"))
        let napAsleep = try #require(nap.score?.stageSummary.totalAsleepMilli)
        #expect(napAsleep > 0)

        let nights = data.sleeps.filter { !$0.nap }.sorted { $0.start < $1.start }
        #expect(nights.count == 2)
        #expect(nights.first?.score?.sleepNeeded.needFromRecentNapMilli == 0)
        #expect(nights.last?.score?.sleepNeeded.needFromRecentNapMilli == -napAsleep)
    }

    @Test("The nap pass leaves the main nights unchanged")
    func primarySleepUnchangedByNapPass() {
        let with = Self.dataset(nap: true).sleeps.filter { !$0.nap }
        let without = Self.dataset(nap: false).sleeps.filter { !$0.nap }
        #expect(Self.dataset(nap: false).sleeps.allSatisfy { !$0.nap })
        #expect(with.map(\.start) == without.map(\.start))
        #expect(with.map(\.end) == without.map(\.end))
        #expect(with.map { $0.score?.stageSummary } == without.map { $0.score?.stageSummary })
    }

    // MARK: - Audit fixes (Gemini Neon review, 31/12/2026)

    @Test("A 20-minute nap is kept despite the 3-minute trim at each edge of the stillness window")
    func twentyMinuteNapIsKept() {
        let naps = SleepStagerV2Port.detectNaps(
            in: Self.afternoon(nap: .still(hr: 63, strapState: Self.mostlyAsleep), napFrom: 15, napTo: 15 + 21.0 / 60),
            excluding: [], maxUserHR: Self.maxHR
        )
        #expect(naps.count == 1)
    }

    @Test("Live rows without strap state do not dilute the strap-asleep share")
    func realtimeRowsDoNotDilute() {
        // Historical rows on even seconds (60 % asleep), live rows on odd seconds without state.
        let historical = Self.afternoon(nap: .still(hr: 63, strapState: Self.mostlyAsleep))
        let live = Self.block(Self.h(15) + 1, Self.h(15 + 38.0 / 60), .still(hr: 63, strapState: { _ in nil }))
        let naps = SleepStagerV2Port.detectNaps(
            in: (historical + live).sorted { $0.timestamp < $1.timestamp },
            excluding: [], maxUserHR: Self.maxHR
        )
        #expect(naps.count == 1)
        #expect((naps.first?.strapAsleepFraction ?? 0) >= 0.5)
    }

    @Test("With the last night's resting HR, a still sofa at HR 92 is not a nap even if the strap says asleep")
    func hrCapAnchoredOnRestingHR() {
        let samples = Self.afternoon(nap: .still(hr: 92, strapState: Self.mostlyAsleep))
        #expect(SleepStagerV2Port.detectNaps(in: samples, excluding: [], maxUserHR: Self.maxHR, restingHR: 52).isEmpty)
        let real = Self.afternoon(nap: .still(hr: 70, strapState: Self.mostlyAsleep))
        #expect(SleepStagerV2Port.detectNaps(in: real, excluding: [], maxUserHR: Self.maxHR, restingHR: 52).count == 1)
    }

    @Test("Naps count for at most the 24 h before the night, even after nights without the strap")
    func napWindowIsBoundedTo24h() {
        let start: Int64 = 1_000_000
        #expect(LocalBiometricScorer.napWindowStart(lastMainSleepEnd: nil, sleepStart: start) == start - 86_400)
        #expect(LocalBiometricScorer.napWindowStart(lastMainSleepEnd: start - 3 * 86_400, sleepStart: start) == start - 86_400)
        #expect(LocalBiometricScorer.napWindowStart(lastMainSleepEnd: start - 16 * 3_600, sleepStart: start) == start - 16 * 3_600)
    }

    static let strapAwake: @Sendable (Int) -> Int? = { _ in 0 }
    static let strapAsleep: @Sendable (Int) -> Int? = { _ in 2 }

    static func threeNights(nap: Bool) -> [BleSensorSample] {
        let sleeping = Kind.still(hr: 52, strapState: strapAsleep)
        // Same still hour either way (same strain); only the strap state makes it a nap.
        let stillHour = Kind.still(hr: 63, strapState: nap ? mostlyAsleep : strapAwake)
        var samples: [BleSensorSample] = []
        samples += block(h(-1), h(7), sleeping)
        samples += block(h(7), h(15), .moving(hr: 82))
        samples += block(h(15), h(16), stillHour)
        samples += block(h(16), h(25), .moving(hr: 82))
        samples += block(h(25), h(31), sleeping) // 6 h: short night
        samples += block(h(31), h(47), .moving(hr: 82))
        samples += block(h(47), h(55), sleeping)
        samples += block(h(55), h(56), .moving(hr: 82))
        return samples
    }

    @Test("A nap does not create sleep debt: the shortfall is measured against the need lowered by the nap")
    func napDoesNotCreatePhantomDebt() {
        func thirdNightDebt(_ nap: Bool) -> Int? {
            LocalBiometricScorer.buildDataset(
                from: Self.threeNights(nap: nap), profile: Self.profile, bodyMeasurement: Self.body,
                referenceDate: Date(timeIntervalSince1970: TimeInterval(Self.h(57)))
            ).sleeps.filter { !$0.nap }.sorted { $0.start < $1.start }.last?.score?.sleepNeeded.needFromSleepDebtMilli
        }
        let with = thirdNightDebt(true), without = thirdNightDebt(false)
        #expect(with != nil && without != nil)
        #expect((with ?? .max) < (without ?? .min))
    }
}
