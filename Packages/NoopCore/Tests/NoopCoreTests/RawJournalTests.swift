import CryptoKit
import XCTest
@testable import NoopCore

/// Every byte here is made up: none comes from a person's strap.
final class RawJournalTests: XCTestCase {
    private var root = URL(fileURLWithPath: "/")
    private let clock = Clock()

    private final class Clock: @unchecked Sendable {
        var date = Date(timeIntervalSince1970: 1_800_000_000)
    }

    override func setUp() {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("noop-raw-\(UUID().uuidString)")
    }

    override func tearDown() {
        _ = try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        try? FileManager.default.removeItem(at: root)
    }

    private func journal() -> RawJournal {
        let clock = clock
        return RawJournal(root: root, now: { clock.date })
    }

    private func records(_ file: RawFile) throws -> [RawRecord] {
        let packed = try Data(contentsOf: file.url)
        XCTAssertEqual(SHA256.hash(data: packed).map { String(format: "%02x", $0) }.joined(), file.sha256)
        let content = try RawFormat.unpack(packed)
        let (records, length) = RawFormat.records(in: content)
        XCTAssertEqual(length, content.count)
        XCTAssertEqual(records.count, file.records)
        return records
    }

    func testWhatIsReceivedComesBackExactly() throws {
        let journal = journal()
        let payloads = [Data(), Data([0xAA]), Data((0..<255).map { UInt8($0) }), Data(repeating: 0xA7, count: 3_000)]
        for payload in payloads { journal.append(.received, channel: 5, payload: payload) }
        journal.append(.sent, channel: 2, payload: Data([1, 2]))
        journal.note("connected", ["name": "Café ⌚️"])
        try journal.sync()
        journal.closeFiles(all: true)
        let file = try XCTUnwrap(journal.readyFiles().first)
        let read = try records(file)
        XCTAssertEqual(read.prefix(4).map(\.payload), payloads)
        XCTAssertEqual(read.map(\.kind), [.received, .received, .received, .received, .sent, .note])
        XCTAssertEqual(read.map(\.channel), [5, 5, 5, 5, 2, 0])
        XCTAssertEqual(read.map(\.sequence), read.map(\.sequence).sorted())
        XCTAssertEqual(file.startedMs, 1_800_000_000_000)
    }

    func testAFileIsClosedBySizeAndByAge() throws {
        let journal = journal()
        for _ in 0..<3 { journal.append(.received, channel: 5, lane: .stream, payload: Data(count: 600_000)) }
        try journal.sync(.stream)
        XCTAssertEqual(journal.readyFiles().count, 1)
        journal.append(.received, channel: 5, payload: Data([1]))
        try journal.sync()
        clock.date += 5 * 60
        journal.closeFiles()
        XCTAssertEqual(journal.readyFiles().filter { $0.lane == .strap }.count, 0)
        clock.date += 5 * 60
        journal.closeFiles()
        XCTAssertEqual(journal.readyFiles().filter { $0.lane == .strap }.count, 1)
    }

    /// "Send now" copies the app's files after closing the others: the copy is closed on its own, at once.
    func testTheCopyOfTheAppCanBeClosedAlone() throws {
        let journal = journal()
        journal.append(.received, channel: 5, payload: Data([1]))
        try journal.sync()
        journal.appendAppFile(name: "state.json", content: Data("{}".utf8))
        try journal.sync(.app)
        journal.closeFile(.app)
        let ready = journal.readyFiles()
        XCTAssertEqual(ready.map(\.lane), [.app])
        XCTAssertEqual(try records(XCTUnwrap(ready.first)).map(\.kind), [.appFile])
    }

    /// The app is killed: what was written is found again, even with half a record at the end.
    func testAnInterruptedFileIsRecovered() throws {
        let first = journal()
        for value in 0..<10 { first.append(.received, channel: 5, payload: Data([UInt8(value)])) }
        try first.sync()
        let open = root.appendingPathComponent("local/open/strap.raw")
        let handle = try FileHandle(forWritingTo: open)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0xA7, 1, 5, 0, 200, 0, 0, 0, 9]))
        try handle.close()

        clock.date += 60
        let second = journal()
        second.append(.received, channel: 5, payload: Data([10]))
        try second.sync()
        second.closeFiles(all: true)
        let files = second.readyFiles()
        XCTAssertEqual(files.count, 2)
        let all = try files.flatMap { try records($0) }
        XCTAssertEqual(all.map { $0.payload.first }, (0...10).map { UInt8($0) })
        XCTAssertEqual(all.map(\.sequence), all.map(\.sequence).sorted())
    }

    func testARecordDamagedOnTheDiskStopsTheReadingThere() {
        var content = RawFormat.magic
        let records = (0..<3).map {
            RawRecord(kind: .received, channel: 5, sequence: UInt64($0), phoneMs: 1, payload: Data([1, 2, 3]))
        }
        for record in records { content.append(record.encoded()) }
        content[content.count - 5] ^= 0xFF
        XCTAssertEqual(RawFormat.records(in: content).records, Array(records.prefix(2)))
        XCTAssertEqual(RawFormat.records(in: Data("other".utf8)).records, [])
    }

    /// Full disk: the strap must not be told to erase, and nothing is lost once there is room again.
    func testNothingIsConfirmedWhileTheDiskRefuses() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root.path)
        let journal = journal()
        journal.append(.received, channel: 5, payload: Data([1]))
        journal.append(.received, channel: 5, payload: Data([2]))
        XCTAssertThrowsError(try journal.sync())
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        XCTAssertNoThrow(try journal.sync())
        journal.closeFiles(all: true)
        XCTAssertEqual(try records(XCTUnwrap(journal.readyFiles().first)).map(\.payload), [Data([1]), Data([2])])
    }

    func testSentFilesLeaveAndLightOnesStayTwoWeeks() throws {
        let journal = journal()
        journal.append(.received, channel: 5, payload: Data([1]))
        journal.append(.received, channel: 5, lane: .stream, payload: Data([2]))
        journal.closeFiles(all: true)
        let files = journal.readyFiles()
        XCTAssertEqual(files.map(\.lane), [.strap, .stream])
        files.forEach(journal.markSent)
        XCTAssertEqual(journal.readyFiles(), [])
        let sent = root.appendingPathComponent("local/sent")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: sent.path).count, 1)

        clock.date += 15 * 86_400
        journal.append(.received, channel: 5, payload: Data([3]))
        journal.closeFiles(all: true)
        journal.readyFiles().forEach(journal.markSent)
        let kept = try FileManager.default.contentsOfDirectory(atPath: sent.path)
        XCTAssertEqual(kept.count, 1)
        XCTAssertFalse(kept.contains(files[0].url.lastPathComponent))
    }

    func testRefusedFilesAreSetAsideNotDeleted() {
        let journal = journal()
        journal.append(.received, channel: 5, payload: Data([1]))
        journal.closeFiles(all: true)
        journal.readyFiles().forEach(journal.markRefused)
        XCTAssertEqual(journal.readyFiles(), [])
        XCTAssertEqual(journal.refusedCount(), 1)
    }

    func testAnAccountNeverGetsTheFilesOfAnother() throws {
        let journal = journal()
        journal.append(.received, channel: 5, payload: Data([1]))
        XCTAssertTrue(journal.setOwner("alice"))
        XCTAssertEqual(journal.readyFiles().count, 1, "Written before the first account: goes to it")
        journal.append(.received, channel: 5, payload: Data([2]))
        XCTAssertTrue(journal.setOwner("bob"))
        XCTAssertEqual(journal.readyFiles(), [])
        journal.append(.received, channel: 5, payload: Data([3]))
        XCTAssertTrue(journal.setOwner("alice"))
        XCTAssertEqual(try journal.readyFiles().flatMap { try records($0) }.map(\.payload), [Data([1]), Data([2])])
    }

    func testALargeAppFileIsCutAndPutBackTogether() throws {
        let journal = journal()
        let content = Data((0..<1_300_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        journal.appendAppFile(name: "state.json", content: content)
        journal.closeFiles(all: true)
        var read = Data()
        let files = journal.readyFiles()
        XCTAssertTrue(files.allSatisfy { $0.lane == .app })
        // Files closed within the same millisecond have no order of their own: the records do.
        for record in try files.flatMap({ try records($0) }).sorted(by: { $0.sequence < $1.sequence }) {
            let end = try XCTUnwrap(record.payload.firstIndex(of: UInt8(ascii: "\n")))
            read.append(record.payload[(end + 1)...])
        }
        XCTAssertEqual(read, content)
    }

    // MARK: Lanes and secrets

    private func frame(type: UInt8, cmd: UInt8 = 1, count: Int, seed: UInt8 = 1) -> Data {
        Whoop4Frame.encode(
            packetType: type, seq: 9, cmd: cmd, payload: Data((0..<count).map { seed &+ UInt8(truncatingIfNeeded: $0 % 100) })
        )
    }

    private func cut(_ data: Data, _ size: Int) -> [Data] {
        stride(from: 0, to: data.count, by: size).map { Data(data.dropFirst($0).prefix(size)) }
    }

    func testTheHeavySignalGetsItsOwnLaneWhateverTheCut() {
        for size in [20, 182, 244, 512, 5_000] {
            var tap = Whoop4RawTap()
            let parts = cut(frame(type: 43, count: 1_917), size)
            let memory = cut(frame(type: 0x2F, count: 89), size)
            XCTAssertTrue(parts.allSatisfy { tap.tap(channel: 5, $0).lane == .stream }, "\(size)")
            XCTAssertTrue(memory.allSatisfy { tap.tap(channel: 5, $0).lane == .strap }, "\(size)")
            XCTAssertTrue(parts.allSatisfy { tap.tap(channel: 5, $0).lane == .stream }, "\(size)")
        }
    }

    func testAMixedNotificationGoesWithTheLightData() {
        var tap = Whoop4RawTap()
        let both = frame(type: 43, count: 30) + frame(type: 0x28, count: 20)
        let result = tap.tap(channel: 5, both)
        XCTAssertEqual(result, .init(lane: .strap, kind: .received, payload: both))
    }

    /// A piece of the heavy signal is lost: the next record of the memory still gets the right lane.
    func testALostPieceDoesNotShiftTheRest() {
        var tap = Whoop4RawTap()
        let parts = cut(frame(type: 43, count: 1_917), 244)
        for part in parts.dropLast(2) { _ = tap.tap(channel: 5, part) }
        XCTAssertEqual(tap.tap(channel: 5, frame(type: 0x2F, count: 89)).lane, .strap)
    }

    func testTheKeysOfTheStrapAreNeverWritten() {
        let secret = 33..<87
        for size in [7, 20, 50, 100, 182, 512] {
            var tap = Whoop4RawTap()
            let hello = frame(type: 0x24, cmd: 35, count: 133)
            let written = cut(hello, size).map { tap.tap(channel: 3, $0) }
            let whole = written.reduce(Data()) { $0 + $1.payload }
            XCTAssertEqual(whole.count, hello.count)
            XCTAssertTrue(secret.allSatisfy { whole[$0] == 0 }, "\(size)")
            XCTAssertEqual(whole.prefix(33), hello.prefix(33), "\(size)")
            XCTAssertEqual(whole.dropFirst(87), hello.dropFirst(87), "\(size)")
            XCTAssertTrue(written.contains { $0.kind == .masked })
            // The next reply is kept whole.
            let battery = frame(type: 0x24, cmd: 26, count: 6)
            XCTAssertEqual(tap.tap(channel: 3, battery), .init(lane: .strap, kind: .received, payload: battery))
        }
    }

    /// The start was missed: what follows could be the key, so it is hidden.
    func testRepliesOutOfStepAreHidden() {
        var tap = Whoop4RawTap()
        let end = frame(type: 0x24, cmd: 35, count: 133).dropFirst(20)
        XCTAssertEqual(tap.tap(channel: 3, Data(end)).payload, Data(count: end.count))
    }

    func testOtherChannelsAreLeftAlone() {
        var tap = Whoop4RawTap()
        let heart = Data([0x10, 60, 0, 4])
        XCTAssertEqual(tap.tap(channel: 0x2A37, heart), .init(lane: .strap, kind: .received, payload: heart))
        XCTAssertEqual(tap.tap(channel: 4, Data([1, 2])).payload, Data([1, 2]))
    }

    // MARK: Damaged batches

    func testTheReassemblerCountsWhatItCouldNotUse() {
        var reassembler = Whoop4FrameReassembler()
        let good = frame(type: 0x2F, count: 89)
        XCTAssertEqual(cut(good, 20).flatMap { reassembler.append($0) }.count, 1)
        XCTAssertEqual(reassembler.skippedBytes, 0)
        var bad = good
        bad[30] ^= 0xFF
        XCTAssertEqual(reassembler.append(bad + good).count, 1)
        XCTAssertGreaterThan(reassembler.skippedBytes, 0)
    }

    func testADamagedBatchIsAskedTwiceMoreThenAccepted() {
        var batch = Whoop4BatchGuard()
        XCTAssertFalse(batch.shouldHold(damaged: false, cursor: 1))
        XCTAssertTrue(batch.shouldHold(damaged: true, cursor: 2))
        XCTAssertTrue(batch.shouldHold(damaged: true, cursor: 2))
        XCTAssertFalse(batch.shouldHold(damaged: true, cursor: 2))
        XCTAssertTrue(batch.shouldHold(damaged: true, cursor: 3))
    }

    func testOnlyReadingCommandsAreAllowed() throws {
        XCTAssertNil(Whoop4Command.readOnly(25, seq: 1))
        XCTAssertNil(Whoop4Command.readOnly(32, seq: 1))
        let frame = try XCTUnwrap(Whoop4Frame.validateAndParse(XCTUnwrap(Whoop4Command.readOnly(98, seq: 1))))
        XCTAssertEqual(frame.cmd, 98)
        XCTAssertEqual(Whoop4Frame.validateAndParse(Whoop4Command.startRawR10R11(seq: 1))?.payload, Data([1]))
    }
}
