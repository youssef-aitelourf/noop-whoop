import Foundation
import SQLite3
import Testing
@testable import NoopCore

/// WHOOP 4.0 v24 frame[84] bits 4-5 carry the strap's own sleep state
/// (0 wake, 1 still, 2 asleep, 3 up — noop_forge#87, OpenStrap/edge#1374).
@Suite("Strap sleep state — frame[84] bits 4-5")
struct StrapSleepStateTests {

    static func decode(byte84: UInt8, version: UInt8 = 24, innerCount: Int = 100) throws -> BleSensorSample? {
        try WearDetectionTests.decode(
            WearDetectionTests.makeV24Frame(
                unix: 1_798_505_000, hr: 55, byte55: 0,
                byte84: byte84, version: version, innerCount: innerCount
            )
        )
    }

    @Test("Bits 4-5 of frame[84] give the state, other bits are ignored")
    func decodesBits4And5() throws {
        #expect(try #require(try Self.decode(byte84: 0x20)).strapSleepState == 2)
        #expect(try #require(try Self.decode(byte84: 0x00)).strapSleepState == 0)
        #expect(try #require(try Self.decode(byte84: 0x1F)).strapSleepState == 1)
        #expect(try #require(try Self.decode(byte84: 0xF0)).strapSleepState == 3)
    }

    @Test("v12 records have no strap sleep state: frame[84] is only known on v24")
    func v12HasNoState() throws {
        let s = try #require(try Self.decode(byte84: 0x20, version: 12))
        #expect(s.strapSleepState == nil)
    }

    @Test("A record too short to hold frame[84] has no strap sleep state")
    func shortRecordHasNoState() throws {
        let s = try #require(try Self.decode(byte84: 0x20, version: 24, innerCount: 80))
        #expect(s.strapSleepState == nil)
    }

    @Test("SQLite keeps the strap sleep state, and a later nil does not erase it")
    func sqliteRoundTripAndCoalesce() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("noop-strap-sleep-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = NoopSQLiteStore(databaseURL: dir.appendingPathComponent("noop.sqlite"))

        _ = try store.upsertSamples([BleSensorSample(timestamp: 1_000, heartRate: 50, strapSleepState: 2, source: .historical)])
        _ = try store.upsertSamples([BleSensorSample(timestamp: 1_000, heartRate: 51, source: .historical)])
        let fetched = store.fetchSamples(from: 999, to: 1_001)
        #expect(fetched.count == 1)
        #expect(fetched.first?.heartRate == 51)
        #expect(fetched.first?.strapSleepState == 2)
    }

    @Test("A DB already past the v24 backfill gets the new column and is refilled from raw_history")
    func legacyDatabaseIsMigratedAndBackfilled() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("noop-strap-sleep-mig-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("noop.sqlite")

        let frame = WearDetectionTests.makeV24Frame(unix: 1_798_510_000, hr: 55, byte55: 0, byte84: 0x20)
        do {
            var handle: OpaquePointer?
            #expect(sqlite3_open_v2(dbURL.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK)
            let db = try #require(handle)
            defer { sqlite3_close_v2(db) }
            let legacySQL = """
            CREATE TABLE ble_samples (
                timestamp INTEGER PRIMARY KEY,
                heart_rate INTEGER NOT NULL,
                rr_json TEXT NOT NULL,
                accel_g REAL, accel_x REAL, accel_y REAL, accel_z REAL,
                skin_contact INTEGER NOT NULL,
                skin_temp_raw INTEGER, skin_temp_v24_deci_c INTEGER, spo2_red INTEGER, spo2_ir INTEGER,
                spo2_candidate_pct INTEGER, resp_raw INTEGER,
                source TEXT NOT NULL
            );
            CREATE TABLE raw_history (id INTEGER PRIMARY KEY AUTOINCREMENT, received_at REAL NOT NULL, frame BLOB NOT NULL);
            CREATE TABLE schema_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
            INSERT INTO schema_meta (key, value) VALUES ('v24_backfill_done', '1');
            INSERT INTO ble_samples (timestamp, heart_rate, rr_json, accel_g, skin_contact, skin_temp_v24_deci_c, source)
            VALUES (1798510000, 55, '[1090]', 1.0, 1, 344, 'historical');
            INSERT INTO ble_samples (timestamp, heart_rate, rr_json, skin_contact, source)
            VALUES (1798520000, 60, '[]', 1, 'realtime');
            """
            #expect(sqlite3_exec(db, legacySQL, nil, nil, nil) == SQLITE_OK)
            var stmt: OpaquePointer?
            #expect(sqlite3_prepare_v2(db, "INSERT INTO raw_history (received_at, frame) VALUES (1798510010, ?1);", -1, &stmt, nil) == SQLITE_OK)
            let s = try #require(stmt)
            frame.withUnsafeBytes { bytes in
                _ = sqlite3_bind_blob(s, 1, bytes.baseAddress, Int32(bytes.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
            #expect(sqlite3_step(s) == SQLITE_DONE)
            sqlite3_finalize(s)
        }

        let store = NoopSQLiteStore(databaseURL: dbURL)
        let fetched = store.fetchSamples(from: 1_798_509_999, to: 1_798_520_001)
        #expect(fetched.count == 2)
        #expect(fetched.first?.strapSleepState == 2)
        #expect(fetched.first?.skinTempV24DeciC == 344)
        #expect(fetched.last?.heartRate == 60)
        #expect(fetched.last?.strapSleepState == nil)
    }
}
