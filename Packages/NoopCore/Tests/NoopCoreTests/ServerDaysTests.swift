import Foundation
import XCTest
@testable import NoopCore

/// The day scores computed by Vigie, and the frozen Swift copy used when they cannot be trusted.
final class ServerDaysTests: XCTestCase {
    // MARK: Fixture

    /// Synthetic days written by NoopCore itself (`whoop_days` format): no real data.
    private static let fixture: Data = {
        let url = Bundle.module.url(forResource: "days", withExtension: "json", subdirectory: "Fixtures")!
        return try! Data(contentsOf: url)
    }()

    private static let fixtureDays: [DaySummary] = try! JSONDecoder().decode([DaySummary].self, from: fixture)

    private static func response(days: String, computedAt: String = #""2027-01-01T12:12:00Z""#, stale: Bool = false) -> Data {
        Data(#"{"days":\#(days),"computed_at":\#(computedAt),"algo_version":"swift-frozen-1","stale":\#(stale)}"#.utf8)
    }

    private static func date(_ text: String) -> Date {
        try! Date(text, strategy: .iso8601)
    }

    private func server(_ days: [DaySummary]?, at computedAt: String = "2027-01-01T12:00:00Z") -> ServerDaysResponse {
        ServerDaysResponse(days: days, computedAt: Self.date(computedAt), algoVersion: "swift-frozen-1", stale: false)
    }

    private func journal(_ date: String) -> JournalEntry {
        JournalEntry(date: date, habits: [:], notes: "Note \(date)", updatedAt: "\(date)T21:00:00Z")
    }

    private func replacingJournal(_ day: DaySummary, _ journal: JournalEntry?) -> DaySummary {
        DaySummary(
            date: day.date, cycleId: day.cycleId, recovery: day.recovery, cycle: day.cycle, sleep: day.sleep,
            naps: day.naps, workouts: day.workouts, journal: journal, recoveryZone: day.recoveryZone,
            strainTarget: day.strainTarget, sleepDurationMilli: day.sleepDurationMilli,
            sleepNeededMilli: day.sleepNeededMilli, sleepDebtMilli: day.sleepDebtMilli,
            caloriesBurned: day.caloriesBurned
        )
    }

    // MARK: Decoding

    func testDecodesWhoopDaysFormat() throws {
        let days = String(decoding: Self.fixture, as: UTF8.self)
        let decoded = try ServerDaysResponse.decode(Self.response(days: days))
        XCTAssertEqual(decoded.days, Self.fixtureDays)
        XCTAssertEqual(decoded.days?.count, 7)
        XCTAssertEqual(decoded.computedAt, Self.date("2027-01-01T12:12:00Z"))
        XCTAssertEqual(decoded.algoVersion, "swift-frozen-1")
        XCTAssertFalse(decoded.stale)
    }

    /// Rust writes whole floats as `95.0`, integers included when they went through a float.
    func testDecodesWholeValuedDoubles() throws {
        let text = String(decoding: Self.fixture, as: UTF8.self)
        let regex = try NSRegularExpression(pattern: #"(:\s*)(-?\d+)(\s*[,\n\r}])"#)
        let floats = regex.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1$2.0$3"
        )
        XCTAssertTrue(floats.contains(#""caloriesBurned" : 2065.0"#))
        XCTAssertTrue(floats.contains(#""spo2_percentage" : 95.0"#))
        let decoded = try ServerDaysResponse.decode(Self.response(days: floats))
        XCTAssertEqual(decoded.days, Self.fixtureDays)
    }

    func testDecodesComputedAtWithFractionsAndOffset() throws {
        let fractions = try ServerDaysResponse.decode(Self.response(days: "[]", computedAt: #""2027-01-01T12:12:00.250Z""#))
        XCTAssertEqual(fractions.computedAt?.timeIntervalSince1970 ?? 0, Self.date("2027-01-01T12:12:00Z").timeIntervalSince1970 + 0.25, accuracy: 0.001)
        for digits in ["2027-01-01T12:12:00.250000Z", "2027-01-01T12:12:00.250000000Z", "2027-01-01T12:12:00.250000+00:00"] {
            let decoded = try ServerDaysResponse.decode(Self.response(days: "[]", computedAt: "\"\(digits)\""))
            XCTAssertEqual(decoded.computedAt?.timeIntervalSince1970 ?? 0, Self.date("2027-01-01T12:12:00Z").timeIntervalSince1970 + 0.25, accuracy: 0.001, digits)
        }
        let offset = try ServerDaysResponse.decode(Self.response(days: "[]", computedAt: #""2027-01-01T13:12:00+01:00""#))
        XCTAssertEqual(offset.computedAt, Self.date("2027-01-01T12:12:00Z"))
    }

    func testDecodesStaleAnswerWithoutDays() throws {
        let decoded = try ServerDaysResponse.decode(Self.response(days: "null", computedAt: "null", stale: true))
        XCTAssertNil(decoded.days)
        XCTAssertNil(decoded.computedAt)
        XCTAssertTrue(decoded.stale)
    }

    func testKeptOnDiskUnchanged() throws {
        let kept = server(Self.fixtureDays, at: "2027-01-01T12:00:00Z")
        XCTAssertEqual(try ServerDaysResponse.decode(kept.encoded()), kept)
    }

    func testRefusesSomethingElse() {
        XCTAssertThrowsError(try ServerDaysResponse.decode(Data(#"{"detail":"nope"}"#.utf8)))
    }

    // MARK: Choice

    func testServerNewerThanUploadIsUsed() {
        let local = Self.fixtureDays.map { replacingJournal($0, nil) }
        let serverDays = Array(Self.fixtureDays.dropFirst(2))
        let chosen = ServerDays.choose(
            server: server(serverDays, at: "2027-01-01T12:00:00Z"), local: local,
            lastUploadAt: Self.date("2027-01-01T11:59:00Z")
        )
        XCTAssertEqual(chosen.origin, .server(computedAt: Self.date("2027-01-01T12:00:00Z")))
        XCTAssertEqual(Array(chosen.days.dropFirst(2)), serverDays)
    }

    func testServerAsOldAsUploadIsUsed() {
        let chosen = ServerDays.choose(
            server: server(Self.fixtureDays, at: "2027-01-01T12:00:00Z"), local: [],
            lastUploadAt: Self.date("2027-01-01T12:00:00Z")
        )
        XCTAssertEqual(chosen.origin, .server(computedAt: Self.date("2027-01-01T12:00:00Z")))
    }

    func testNoUploadYetCountsAsSatisfied() {
        let chosen = ServerDays.choose(server: server(Self.fixtureDays), local: [], lastUploadAt: nil)
        XCTAssertEqual(chosen.origin, .server(computedAt: Self.date("2027-01-01T12:00:00Z")))
        XCTAssertEqual(chosen.days, Self.fixtureDays)
    }

    func testServerOlderThanUploadFallsBackOffline() {
        let local = [NoopAnalyticsEngine.emptyDay(date: "2026-03-31")]
        let chosen = ServerDays.choose(
            server: server(Self.fixtureDays, at: "2027-01-01T12:00:00Z"), local: local,
            lastUploadAt: Self.date("2027-01-01T12:00:03Z")
        )
        XCTAssertEqual(chosen.origin, .offline)
        XCTAssertEqual(chosen.days, local)
    }

    /// Vigie writes whole seconds with its own clock: up to 2 s before the upload still counts as after it.
    func testServerWithinClockToleranceIsUsed() {
        let chosen = ServerDays.choose(
            server: server(Self.fixtureDays, at: "2027-01-01T12:00:00Z"), local: [],
            lastUploadAt: Self.date("2027-01-01T12:00:01.900Z")
        )
        XCTAssertEqual(chosen.origin, .server(computedAt: Self.date("2027-01-01T12:00:00Z")))
        let edge = ServerDays.choose(
            server: server(Self.fixtureDays, at: "2027-01-01T12:00:00Z"), local: [],
            lastUploadAt: Self.date("2027-01-01T12:00:02Z")
        )
        XCTAssertEqual(edge.origin, .server(computedAt: Self.date("2027-01-01T12:00:00Z")))
        XCTAssertEqual(ServerDays.clockTolerance, 2)
    }

    func testServerBeyondClockToleranceFallsBackOffline() {
        let chosen = ServerDays.choose(
            server: server(Self.fixtureDays, at: "2027-01-01T12:00:00Z"), local: Self.fixtureDays,
            lastUploadAt: Self.date("2027-01-01T12:00:02.100Z")
        )
        XCTAssertEqual(chosen.origin, .offline)
        XCTAssertEqual(chosen.days, Self.fixtureDays)
    }

    /// The iPhone has a day Vigie has not computed yet (data not sent, no network): its own days, all of them,
    /// exactly as before Vigie.
    func testNewerLocalDaysAreNotDropped() {
        let today = NoopAnalyticsEngine.emptyDay(date: "2026-04-01", journal: ["2026-04-01": journal("2026-04-01")])
        let local = Self.fixtureDays + [today]
        let chosen = ServerDays.choose(server: server(Self.fixtureDays), local: local, lastUploadAt: nil)
        XCTAssertEqual(chosen.origin, .offline)
        XCTAssertEqual(chosen.days, local)
    }

    /// Vigie's zone ends its days earlier than the iPhone's: today on the iPhone is never hidden.
    func testServerDayBehindPhoneTodayKeepsToday() {
        let serverDays = Array(Self.fixtureDays.dropLast())
        let chosen = ServerDays.choose(server: server(serverDays), local: Self.fixtureDays, lastUploadAt: nil)
        XCTAssertEqual(chosen.origin, .offline)
        XCTAssertEqual(chosen.days.last?.date, "2026-03-31")
        XCTAssertEqual(chosen.days, Self.fixtureDays)
    }

    /// Vigie has a day the iPhone does not (another iPhone, or data already gone from this one): Vigie's.
    func testServerAheadOfPhoneIsUsed() {
        let chosen = ServerDays.choose(
            server: server(Self.fixtureDays), local: Array(Self.fixtureDays.prefix(3)), lastUploadAt: nil
        )
        XCTAssertEqual(chosen.origin, .server(computedAt: Self.date("2027-01-01T12:00:00Z")))
        XCTAssertEqual(chosen.days, Self.fixtureDays)
    }

    func testNoNetworkIsOffline() {
        let chosen = ServerDays.choose(server: nil, local: Self.fixtureDays, lastUploadAt: nil)
        XCTAssertEqual(chosen.origin, .offline)
        XCTAssertEqual(chosen.days, Self.fixtureDays)
    }

    func testStaleNullDaysIsOffline() {
        let stale = ServerDaysResponse(days: nil, computedAt: nil, algoVersion: nil, stale: true)
        let chosen = ServerDays.choose(server: stale, local: Self.fixtureDays, lastUploadAt: nil)
        XCTAssertEqual(chosen.origin, .offline)
        XCTAssertEqual(chosen.days, Self.fixtureDays)
    }

    /// Days without a time of computation cannot be compared with the last upload.
    func testDaysWithoutComputedAtAreOffline() {
        let undated = ServerDaysResponse(days: Self.fixtureDays, computedAt: nil, algoVersion: nil, stale: false)
        XCTAssertEqual(ServerDays.choose(server: undated, local: [], lastUploadAt: nil).origin, .offline)
    }

    /// No day from the server: nothing it computed would be on screen.
    func testEmptyServerDaysIsOffline() {
        let local = Self.fixtureDays
        let chosen = ServerDays.choose(server: server([]), local: local, lastUploadAt: nil)
        XCTAssertEqual(chosen.origin, .offline)
        XCTAssertEqual(chosen.days, local)
    }

    /// Its journal is null: each day keeps the one written on this iPhone.
    func testJournalKeptFromLocal() throws {
        let noted = Self.fixtureDays[3].date
        let local = Self.fixtureDays.map { replacingJournal($0, $0.date == noted ? journal($0.date) : nil) }
        let chosen = ServerDays.choose(server: server(Self.fixtureDays), local: local, lastUploadAt: nil)
        XCTAssertEqual(chosen.days.first { $0.date == noted }?.journal, journal(noted))
        XCTAssertEqual(chosen.days.filter { $0.journal != nil }.count, 1)
        // Everything else is the server's.
        XCTAssertEqual(chosen.days.map { replacingJournal($0, nil) }, Self.fixtureDays)
    }

    func testOlderDaysFilledFromLocal() {
        var local = Self.fixtureDays
        local.insert(NoopAnalyticsEngine.emptyDay(date: "2026-03-20", journal: ["2026-03-20": journal("2026-03-20")]), at: 0)
        let serverDays = Array(Self.fixtureDays.dropFirst(3))
        let chosen = ServerDays.choose(server: server(serverDays), local: local, lastUploadAt: nil)
        XCTAssertEqual(chosen.days.map(\.date), local.map(\.date))
        // Older than the server's first day: the iPhone's own.
        XCTAssertEqual(Array(chosen.days.prefix(4)), Array(local.prefix(4)))
        XCTAssertEqual(Array(chosen.days.dropFirst(4)), serverDays)
    }

    /// Within the server's days the server is right, even where the iPhone has a day it does not.
    func testLocalDaysWithinServerRangeAreNotAdded() {
        let serverDays = [Self.fixtureDays[0], Self.fixtureDays[6]]
        let chosen = ServerDays.choose(server: server(serverDays), local: Self.fixtureDays, lastUploadAt: nil)
        XCTAssertEqual(chosen.days, serverDays)
    }

    func testDaysComeOutInDateOrder() {
        let shuffled = [Self.fixtureDays[5], Self.fixtureDays[2], Self.fixtureDays[4]]
        let chosen = ServerDays.choose(server: server(shuffled), local: Array(Self.fixtureDays.prefix(2)), lastUploadAt: nil)
        XCTAssertEqual(chosen.days.map(\.date), ["2026-03-25", "2026-03-26", "2026-03-27", "2026-03-29", "2026-03-30"])
    }

    /// What Vigie answers when Socle has no strap file (`vigie-core` `days::summaries`): today's empty day only.
    private var placeholder: ServerDaysResponse {
        server([NoopAnalyticsEngine.emptyDay(date: "2026-03-31")])
    }

    func testPlaceholderDayWithoutStrapDataIsOffline() {
        let chosen = ServerDays.choose(server: placeholder, local: [], lastUploadAt: nil)
        XCTAssertEqual(chosen.origin, .offline)
        XCTAssertEqual(chosen.days, [])
    }

    /// Signed in before the first upload: today's figures computed by the iPhone stay.
    func testPlaceholderDayKeepsLocalToday() {
        let chosen = ServerDays.choose(server: placeholder, local: Self.fixtureDays, lastUploadAt: nil)
        XCTAssertEqual(chosen.origin, .offline)
        XCTAssertEqual(chosen.days, Self.fixtureDays)
    }

    /// The exact shape Rust writes for it (`empty_day`), as Vigie forwards it.
    func testPlaceholderAsVigieWritesItIsOffline() throws {
        let day = #"[{"date":"2026-03-31","cycleId":0,"recovery":null,"cycle":null,"sleep":null,"naps":[],"workouts":[],"journal":null,"recoveryZone":"yellow","strainTarget":{"min":0.0,"max":0.0,"labelFr":""},"sleepDurationMilli":0,"sleepNeededMilli":0,"sleepDebtMilli":0,"caloriesBurned":0}]"#
        let answer = try ServerDaysResponse.decode(Self.response(days: day))
        XCTAssertEqual(answer.days?.count, 1)
        XCTAssertEqual(ServerDays.choose(server: answer, local: [], lastUploadAt: nil).origin, .offline)
    }

    /// One measured day is enough: the empty days around it are Vigie's too.
    func testEmptyDaysBesideAMeasuredOneAreUsed() {
        let days = [NoopAnalyticsEngine.emptyDay(date: "2026-03-30"), Self.fixtureDays[6]]
        let chosen = ServerDays.choose(server: server(days), local: [], lastUploadAt: nil)
        XCTAssertEqual(chosen.origin, .server(computedAt: Self.date("2027-01-01T12:00:00Z")))
        XCTAssertEqual(chosen.days, days)
    }

    // MARK: Kept file and account

    func testKeptDaysLeaveWithTheirAccount() {
        // Signed out, or another account.
        XCTAssertTrue(ServerDays.forgetsKept(kept: "a", current: nil, wasCorrupt: false, accountUnreadable: false))
        XCTAssertTrue(ServerDays.forgetsKept(kept: "a", current: "b", wasCorrupt: false, accountUnreadable: false))
        // Same account: kept.
        XCTAssertFalse(ServerDays.forgetsKept(kept: "a", current: "a", wasCorrupt: false, accountUnreadable: false))
        // Nothing kept, signed in: nothing to remove.
        XCTAssertFalse(ServerDays.forgetsKept(kept: String?.none, current: "b", wasCorrupt: false, accountUnreadable: false))
        // Nothing kept, signed out: whatever is on disk goes.
        XCTAssertTrue(ServerDays.forgetsKept(kept: String?.none, current: nil, wasCorrupt: false, accountUnreadable: false))
    }

    /// A file that could not be understood belongs to no known account: it goes at the next change of account.
    func testCorruptKeptFileLeavesAtAnyAccountChange() {
        XCTAssertTrue(ServerDays.forgetsKept(kept: String?.none, current: "b", wasCorrupt: true, accountUnreadable: false))
        XCTAssertTrue(ServerDays.forgetsKept(kept: String?.none, current: nil, wasCorrupt: true, accountUnreadable: false))
    }

    /// The account's own file cannot be read yet (locked iPhone): nothing is removed.
    func testNothingLeavesWhileTheAccountIsUnreadable() {
        XCTAssertFalse(ServerDays.forgetsKept(kept: "a", current: nil, wasCorrupt: false, accountUnreadable: true))
        XCTAssertFalse(ServerDays.forgetsKept(kept: String?.none, current: nil, wasCorrupt: true, accountUnreadable: true))
    }

    // MARK: Last strap upload of an account

    private func mark() -> (StrapUploadMark, UserDefaults) {
        let suite = "noop.tests.strap-mark.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return (StrapUploadMark(defaults: defaults), defaults)
    }

    func testStrapUploadIsOnlyTheAccountsOwn() {
        let (mark, _) = mark()
        let at = Self.date("2027-01-01T14:00:00Z")
        mark.record(at, for: "a")
        XCTAssertEqual(mark.date(for: "a"), at)
        // Another account, or none, never sees it: its fresh days are not judged by it.
        XCTAssertNil(mark.date(for: "b"))
        XCTAssertNil(mark.date(for: nil))
        // Kept across launches.
        XCTAssertEqual(StrapUploadMark(defaults: mark.defaults).date(for: "a"), at)
    }

    func testStrapUploadIsForgottenOnSignOut() {
        let (mark, defaults) = mark()
        mark.record(Self.date("2027-01-01T14:00:00Z"), for: "a")
        mark.forget()
        XCTAssertNil(mark.date(for: "a"))
        XCTAssertNil(defaults.object(forKey: StrapUploadMark.key))
    }

    /// Written by the version before, without its account: read as no upload, never as another account's.
    func testStrapUploadOfTheVersionBeforeIsNotTrusted() {
        let (mark, defaults) = mark()
        defaults.set(Self.date("2027-01-01T14:00:00Z"), forKey: StrapUploadMark.key)
        XCTAssertNil(mark.date(for: "a"))
    }

    func testRangeIsThirtyFiveDaysEndingToday() {
        let range = ServerDays.range(today: "2027-01-01")
        XCTAssertEqual(range.from, "2026-11-28")
        XCTAssertEqual(range.to, "2027-01-01")
        XCTAssertEqual(ServerDays.windowDays, 35)
    }

    /// A strap file is confirmed, the request to Vigie only starts at the end of the upload: meanwhile the
    /// days are still compared with the upload before, and do not flip to offline.
    func testUploadInProgressKeepsTheComparedTime() {
        let before = Self.date("2027-01-01T11:00:00Z")
        let confirmed = Self.date("2027-01-01T13:00:00Z")
        let compared = ServerDays.comparedUpload(settled: before, latest: confirmed, isBusy: true)
        XCTAssertEqual(compared, before)
        let chosen = ServerDays.choose(server: server(Self.fixtureDays), local: [], lastUploadAt: compared)
        XCTAssertEqual(chosen.origin, .server(computedAt: Self.date("2027-01-01T12:00:00Z")))
        XCTAssertEqual(ServerDays.comparedUpload(settled: before, latest: confirmed, isBusy: false), confirmed)
        XCTAssertNil(ServerDays.comparedUpload(settled: nil, latest: confirmed, isBusy: true))
    }

    /// Sign-out: the file, and the copies kept because it was corrupt, leave the iPhone. Nothing else does.
    func testRemovingAKeptFileAlsoRemovesItsCorruptCopies() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "server-days.json")
        try Data("not json".utf8).write(to: file)
        try Data("{}".utf8).write(to: folder.appending(path: "state.json"))
        let read = StoredFile.read(at: file) { try ServerDaysResponse.decode($0) }
        XCTAssertTrue(read.isCorrupt)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 3)

        StoredFile<ServerDaysResponse>.remove(at: file)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["state.json"])
    }

    // MARK: Snapshot from given days

    func testSnapshotFromLocallyBuiltDaysIsUnchanged() {
        let dataset = SyntheticWhoopGenerator.generate(scenario: .balanced, seed: 42).dataset
        let journal = [dataset.cycles[3].start.prefix(10).description: journal(String(dataset.cycles[3].start.prefix(10)))]
        let built = NoopAnalyticsEngine.buildSnapshot(dataset: dataset, journal: journal, scenario: .balanced)
        let given = NoopAnalyticsEngine.buildSnapshot(days: built.days, dataset: dataset, journal: journal, scenario: .balanced)
        XCTAssertEqual(given, built)
    }

    func testSnapshotFromServerDaysScoresThoseDays() {
        let empty = WhoopDataset.real(strap: nil, account: nil)
        let snapshot = NoopAnalyticsEngine.buildSnapshot(
            days: Self.fixtureDays, dataset: empty, journal: [:], scenario: .balanced, mode: .bluetooth
        )
        XCTAssertEqual(snapshot.mode, .bluetooth)
        XCTAssertEqual(snapshot.days, Self.fixtureDays)
        XCTAssertEqual(snapshot.latestDay, Self.fixtureDays.last)
        XCTAssertGreaterThan(snapshot.baselines.avgRecovery, 0)
        XCTAssertFalse(snapshot.healthMonitor.isEmpty)
    }

    func testSnapshotFromNoDaysStartsToday() {
        let empty = WhoopDataset.real(strap: nil, account: nil)
        let snapshot = NoopAnalyticsEngine.buildSnapshot(days: [], dataset: empty, journal: [:], scenario: .balanced)
        XCTAssertEqual(snapshot.latestDay.date, LocalDay.today)
        XCTAssertEqual(snapshot.mode, empty.source)
    }

    // MARK: Line under the rings

    private let paris = TimeZone(identifier: "Europe/Paris")!

    func testStampOfTodayInFrench() {
        let stamp = CalculationStamp(
            origin: .server(computedAt: Self.date("2027-01-01T12:12:00Z")),
            now: Self.date("2027-01-01T15:00:00Z"), language: .french, timeZone: paris
        )
        XCTAssertEqual(stamp, .computed(day: nil, time: "13 h 12"))
    }

    func testStampOfAnotherDayInFrench() {
        let stamp = CalculationStamp(
            origin: .server(computedAt: Self.date("2026-12-31T07:05:00Z")),
            now: Self.date("2027-01-01T09:00:00Z"), language: .french, timeZone: paris
        )
        XCTAssertEqual(stamp, .computed(day: "31 déc.", time: "08 h 05"))
    }

    func testStampInEnglish() {
        let today = CalculationStamp(
            origin: .server(computedAt: Self.date("2027-01-01T12:12:00Z")),
            now: Self.date("2027-01-01T15:00:00Z"), language: .english, timeZone: paris
        )
        XCTAssertEqual(today, .computed(day: nil, time: "1:12\u{202F}PM"))
        let earlier = CalculationStamp(
            origin: .server(computedAt: Self.date("2026-12-31T07:05:00Z")),
            now: Self.date("2027-01-01T09:00:00Z"), language: .english, timeZone: paris
        )
        XCTAssertEqual(earlier, .computed(day: "Dec 31", time: "8:05\u{202F}AM"))
    }

    func testStampOffline() {
        XCTAssertEqual(CalculationStamp(origin: .offline, now: Date(), language: .french), .offline)
    }

    // MARK: Client

    private var client: VigieClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [VigieStub.self]
        return VigieClient(
            baseURL: URL(string: "https://vigie.example.com")!, token: "t", session: URLSession(configuration: configuration)
        )
    }

    func testAsksForTheDaysWithTheSocleToken() async throws {
        VigieStub.answer(200, String(decoding: Self.response(days: "[]"), as: UTF8.self))
        let answer = try await client.days(from: "2026-11-28", to: "2027-01-01")
        XCTAssertEqual(answer.days, [])
        let seen = try XCTUnwrap(VigieStub.last)
        XCTAssertEqual(seen.method, "GET")
        XCTAssertEqual(seen.path, "/api/v1/days")
        XCTAssertEqual(seen.query, "from=2026-11-28&to=2027-01-01")
        XCTAssertEqual(seen.authorization, "Bearer t")
        XCTAssertEqual(seen.timeout, 15)
    }

    func testRefusedTokenIsUnauthorized() async {
        VigieStub.answer(401, #"{"detail":"Session terminée."}"#)
        do {
            _ = try await client.days(from: "2026-11-28", to: "2027-01-01")
            XCTFail("expected an error")
        } catch let error as NoopServerError {
            guard case .unauthorized = error else { return XCTFail("\(error)") }
        } catch {
            XCTFail("\(error)")
        }
    }

    /// What Vigie itself answers when Socle or the computation fails.
    func testServerTroubleIsRefused() async {
        VigieStub.answer(502, #"{"detail":"Le calcul a échoué."}"#)
        do {
            _ = try await client.days(from: "2026-11-28", to: "2027-01-01")
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? NoopServerError, .refused(status: 502, message: "Le calcul a échoué."))
        }
    }

    /// The proxy in front of a stopped Vigie answers 502 with no body.
    func testStoppedServerIsOffline() async {
        VigieStub.answer(502, "")
        do {
            _ = try await client.days(from: "2026-11-28", to: "2027-01-01")
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? NoopServerError, .offline)
        }
    }

    func testBadRangeIsRefused() async {
        VigieStub.answer(422, #"{"detail":"range"}"#)
        do {
            _ = try await client.days(from: "2026-01-01", to: "2027-01-01")
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? NoopServerError, .refused(status: 422, message: "range"))
        }
    }

    func testUnreadableAnswerIsUnexpected() async {
        VigieStub.answer(200, "<html>")
        do {
            _ = try await client.days(from: "2026-11-28", to: "2027-01-01")
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? NoopServerError, .unexpectedAnswer)
        }
    }

    func testUnreachableIsOffline() async {
        VigieStub.failConnection()
        defer { VigieStub.answer(200, "") }
        do {
            _ = try await client.days(from: "2026-11-28", to: "2027-01-01")
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? NoopServerError, .offline)
        }
    }
}

/// Answers every request the same way and remembers the last one.
private final class VigieStub: URLProtocol, @unchecked Sendable {
    struct Request {
        let method: String
        let path: String
        let query: String?
        let authorization: String?
        let timeout: TimeInterval
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var reply = (status: 200, body: "")
    nonisolated(unsafe) private static var failsConnection = false
    nonisolated(unsafe) private static var seen: Request?

    static var last: Request? { lock.withLock { seen } }

    static func answer(_ status: Int, _ body: String) {
        lock.withLock {
            reply = (status, body)
            failsConnection = false
        }
    }

    /// As if nothing listened at that address.
    static func failConnection() {
        lock.withLock { failsConnection = true }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        if Self.lock.withLock({ Self.failsConnection }) {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let answer = Self.lock.withLock {
            Self.seen = Request(
                method: request.httpMethod ?? "", path: request.url?.path ?? "", query: request.url?.query,
                authorization: request.value(forHTTPHeaderField: "Authorization"), timeout: request.timeoutInterval
            )
            return Self.reply
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
