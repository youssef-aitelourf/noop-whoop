import Foundation
import XCTest
@testable import NoopCore

final class StorageRemediationTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")
    private var file: URL { folder.appendingPathComponent("state.json") }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        try? FileManager.default.removeItem(at: folder)
    }

    private func setPermissions(_ permissions: Int) throws {
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: file.path)
    }

    private func copies() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix("state.corrupt-") }
            .sorted()
    }

    func testAbsentThenLoaded() throws {
        let store = NoopPersistence(fileURL: file)
        XCTAssertTrue(store.load().isAbsent)
        try store.saveState(PersistedNoopState(aiModel: "a"))
        XCTAssertEqual(store.load().value?.aiModel, "a")
    }

    func testUnreadableStateIsNeverOverwritten() throws {
        let store = NoopPersistence(fileURL: file)
        try store.saveState(PersistedNoopState(aiModel: "kept"))
        try setPermissions(0o000)

        XCTAssertTrue(store.load().isUnreadable)
        XCTAssertThrowsError(try store.saveState(PersistedNoopState()))
        XCTAssertThrowsError(try store.enqueueState(PersistedNoopState()))
        store.flush()
        XCTAssertEqual(try copies(), [])

        try setPermissions(0o600)
        XCTAssertEqual(store.load().value?.aiModel, "kept")
        XCTAssertNoThrow(try store.saveState(PersistedNoopState(aiModel: "new")))
        XCTAssertEqual(store.load().value?.aiModel, "new")
    }

    func testCorruptStateKeepsOnlyTheThreeNewestCopies() throws {
        for time in 1000...1003 {
            try Data("old".utf8).write(to: folder.appendingPathComponent("state.corrupt-\(time).json"))
        }
        try Data("{broken".utf8).write(to: file)

        XCTAssertTrue(NoopPersistence(fileURL: file).load().isCorrupt)

        let kept = try copies()
        XCTAssertEqual(kept.count, 3)
        XCTAssertEqual(Array(kept.prefix(2)), ["state.corrupt-1002.json", "state.corrupt-1003.json"])
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(kept[2])), Data("{broken".utf8))
    }

    func testQueuedSavesAreWrittenInOrderAndALoadSeesThem() throws {
        let store = NoopPersistence(fileURL: file)
        for index in 1...50 {
            try store.enqueueState(PersistedNoopState(aiModel: "\(index)"))
        }
        XCTAssertEqual(store.load().value?.aiModel, "50")

        try store.enqueueState(PersistedNoopState(aiModel: "last"))
        store.flush()
        XCTAssertEqual(NoopPersistence(fileURL: file).load().value?.aiModel, "last")
    }

    func testProposedFoodTimeIsOptionalAndSentBack() throws {
        let base = #""query":"pain","quantity":1,"portionLabel":"g","grams":1,"estimated":false,"alternatives":[]"#
        let decoder = JSONDecoder()
        let said = try decoder.decode(ProposedFood.self, from: Data("{\(base),\"time\":\"08:30\"}".utf8))
        let null = try decoder.decode(ProposedFood.self, from: Data("{\(base),\"time\":null}".utf8))
        let absent = try decoder.decode(ProposedFood.self, from: Data("{\(base)}".utf8))
        XCTAssertEqual(said.time, "08:30")
        XCTAssertNil(null.time)
        XCTAssertNil(absent.time)

        let sent = String(decoding: try JSONEncoder().encode(ProposalContext(said)), as: UTF8.self)
        XCTAssertTrue(sent.contains(#""time":"08:30""#), sent)
        let without = String(decoding: try JSONEncoder().encode(ProposalContext(absent)), as: UTF8.self)
        XCTAssertFalse(without.contains("time"), without)
    }
}
