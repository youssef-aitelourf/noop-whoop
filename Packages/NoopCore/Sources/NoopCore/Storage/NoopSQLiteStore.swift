import Foundation
import SQLite3

public enum NoopSQLiteError: LocalizedError, Sendable, Equatable {
    case databaseUnavailable(String)
    case executionFailed(code: Int32, message: String)
    case prepareFailed(code: Int32, message: String)
    case stepFailed(code: Int32, message: String)

    public var errorDescription: String? {
        switch self {
        case .databaseUnavailable(let msg):
            return coreText("SQLite indisponible : \(msg)")
        case .executionFailed(let code, let msg):
            return coreText("Erreur d'exécution SQLite (\(code)) : \(msg)")
        case .prepareFailed(let code, let msg):
            return coreText("Erreur de préparation SQLite (\(code)) : \(msg)")
        case .stepFailed(let code, let msg):
            return coreText("Erreur d'écriture SQLite (\(code)) : \(msg)")
        }
    }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public final class NoopSQLiteStore: @unchecked Sendable {
    public static let shared = NoopSQLiteStore()

    public let databaseURL: URL
    private let lock = NSLock()
    private var db: OpaquePointer?

    public init(databaseURL: URL? = nil) {
        if let databaseURL {
            self.databaseURL = databaseURL
        } else {
            let baseDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.databaseURL = baseDir
                .appendingPathComponent("Noop", isDirectory: true)
                .appendingPathComponent("noop.sqlite3", isDirectory: false)
        }

        lock.lock()
        defer { lock.unlock() }
        openAndMigrateIfNeeded()
    }

    deinit {
        lock.lock()
        if let handle = db {
            sqlite3_close_v2(handle)
            db = nil
        }
        lock.unlock()
    }

    // MARK: - BLE Telemetry Samples (Durable WAL Commit Before BLE ACK)

    @discardableResult
    public func upsertSamples(_ samples: [BleSensorSample]) throws -> Int {
        guard !samples.isEmpty else { return 0 }
        lock.lock()
        defer { lock.unlock() }
        let handle = try requireDatabase()
        try inTransaction(on: handle) { try writeSamples(samples, on: handle) }
        return samples.count
    }

    /// Saves one batch of the strap's memory in a single transaction: the measures, the raw frames and
    /// the position. Once this returns, the strap can be told to free the batch.
    public func commitHistoryBatch(
        samples: [BleSensorSample],
        rawFrames: [Data],
        trimCursor: UInt32,
        at date: Date = Date()
    ) throws {
        lock.lock()
        defer { lock.unlock() }
        let handle = try requireDatabase()
        try inTransaction(on: handle) {
            try writeSamples(samples, on: handle)
            try writeRawFrames(rawFrames, at: date, on: handle)
            try writeSyncCursor(trimCursor: trimCursor, recordsCommitted: rawFrames.count, at: date, on: handle)
        }
    }

    /// Raw frames kept from the strap's memory, oldest first.
    public func rawHistoryFrames() -> [Data] {
        lock.lock()
        defer { lock.unlock() }
        guard let handle = try? requireDatabase() else { return [] }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT frame FROM raw_history ORDER BY id;", -1, &stmt, nil) == SQLITE_OK,
              let statement = stmt else { return [] }
        defer { sqlite3_finalize(statement) }
        var frames: [Data] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let bytes = sqlite3_column_blob(statement, 0) else { continue }
            frames.append(Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0))))
        }
        return frames
    }

    /// Raw frames are kept for two weeks, about 8 MB per day of wear. Rows are in arrival order, so
    /// only the expired ones are read.
    public static let rawHistoryDays = 14

    public func pruneRawHistory(now: Date = Date()) throws {
        lock.lock()
        defer { lock.unlock() }
        let handle = try requireDatabase()
        let cutoff = now.timeIntervalSince1970 - Double(Self.rawHistoryDays) * 86_400
        try execute(sql: """
        DELETE FROM raw_history WHERE id < COALESCE(
            (SELECT id FROM raw_history WHERE received_at >= \(cutoff) ORDER BY id LIMIT 1),
            (SELECT MAX(id) + 1 FROM raw_history)
        );
        """, on: handle)
    }

    private func inTransaction(on handle: OpaquePointer, _ work: () throws -> Void) throws {
        try execute(sql: "BEGIN IMMEDIATE TRANSACTION;", on: handle)
        do {
            try work()
            try execute(sql: "COMMIT;", on: handle)
        } catch {
            try? execute(sql: "ROLLBACK;", on: handle)
            throw error
        }
    }

    private func prepare(_ sql: String, on handle: OpaquePointer) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        let code = sqlite3_prepare_v2(handle, sql, -1, &stmt, nil)
        guard code == SQLITE_OK, let stmt else {
            throw NoopSQLiteError.prepareFailed(code: code, message: lastErrorMessage(on: handle))
        }
        return stmt
    }

    private func writeRawFrames(_ frames: [Data], at date: Date, on handle: OpaquePointer) throws {
        guard !frames.isEmpty else { return }
        let statement = try prepare("INSERT INTO raw_history (received_at, frame) VALUES (?1, ?2);", on: handle)
        defer { sqlite3_finalize(statement) }
        for frame in frames {
            sqlite3_reset(statement)
            sqlite3_bind_double(statement, 1, date.timeIntervalSince1970)
            frame.withUnsafeBytes { bytes in
                _ = sqlite3_bind_blob(statement, 2, bytes.baseAddress, Int32(bytes.count), sqliteTransient)
            }
            let code = sqlite3_step(statement)
            guard code == SQLITE_DONE else {
                throw NoopSQLiteError.stepFailed(code: code, message: lastErrorMessage(on: handle))
            }
        }
    }

    private func writeSamples(_ samples: [BleSensorSample], on handle: OpaquePointer) throws {
        guard !samples.isEmpty else { return }
        let sql = """
        INSERT INTO ble_samples (
            timestamp,
            heart_rate,
            rr_json,
            accel_g,
            accel_x,
            accel_y,
            accel_z,
            skin_contact,
            skin_temp_raw,
            skin_temp_v24_deci_c,
            spo2_red,
            spo2_ir,
            spo2_candidate_pct,
            resp_raw,
            source,
            strap_sleep_state
        ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16)
        ON CONFLICT(timestamp) DO UPDATE SET
            heart_rate = CASE
                WHEN excluded.heart_rate > 0 THEN excluded.heart_rate
                ELSE ble_samples.heart_rate
            END,
            rr_json = CASE
                WHEN excluded.rr_json != '[]' OR (excluded.source = 'historical' AND excluded.heart_rate > 0) THEN excluded.rr_json
                ELSE ble_samples.rr_json
            END,
            accel_g = COALESCE(excluded.accel_g, ble_samples.accel_g),
            accel_x = COALESCE(excluded.accel_x, ble_samples.accel_x),
            accel_y = COALESCE(excluded.accel_y, ble_samples.accel_y),
            accel_z = COALESCE(excluded.accel_z, ble_samples.accel_z),
            skin_contact = excluded.skin_contact,
            skin_temp_raw = COALESCE(excluded.skin_temp_raw, ble_samples.skin_temp_raw),
            skin_temp_v24_deci_c = COALESCE(excluded.skin_temp_v24_deci_c, ble_samples.skin_temp_v24_deci_c),
            spo2_red = COALESCE(excluded.spo2_red, ble_samples.spo2_red),
            spo2_ir = COALESCE(excluded.spo2_ir, ble_samples.spo2_ir),
            spo2_candidate_pct = COALESCE(excluded.spo2_candidate_pct, ble_samples.spo2_candidate_pct),
            resp_raw = COALESCE(excluded.resp_raw, ble_samples.resp_raw),
            strap_sleep_state = COALESCE(excluded.strap_sleep_state, ble_samples.strap_sleep_state),
            source = CASE
                WHEN excluded.heart_rate = 0 AND ble_samples.heart_rate > 0 THEN ble_samples.source
                WHEN ble_samples.source = 'historical' AND excluded.source != 'historical' THEN ble_samples.source
                ELSE excluded.source
            END;
        """

        var stmt: OpaquePointer?
        let prepCode = sqlite3_prepare_v2(handle, sql, -1, &stmt, nil)
        guard prepCode == SQLITE_OK, let statement = stmt else {
            throw NoopSQLiteError.prepareFailed(code: prepCode, message: lastErrorMessage(on: handle))
        }
        defer { sqlite3_finalize(statement) }

        for sample in samples {
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)

            sqlite3_bind_int64(statement, 1, sample.timestamp)
            sqlite3_bind_int64(statement, 2, Int64(sample.heartRate))

            let rrJson = Self.encodeRRArray(sample.rrIntervalsMs)
            bindText(rrJson, at: 3, in: statement)

            if let accel = sample.accelMagnitudeG, accel.isFinite {
                sqlite3_bind_double(statement, 4, accel)
            } else {
                sqlite3_bind_null(statement, 4)
            }

            if let ax = sample.accelX, ax.isFinite {
                sqlite3_bind_double(statement, 5, ax)
            } else {
                sqlite3_bind_null(statement, 5)
            }

            if let ay = sample.accelY, ay.isFinite {
                sqlite3_bind_double(statement, 6, ay)
            } else {
                sqlite3_bind_null(statement, 6)
            }

            if let az = sample.accelZ, az.isFinite {
                sqlite3_bind_double(statement, 7, az)
            } else {
                sqlite3_bind_null(statement, 7)
            }

            sqlite3_bind_int(statement, 8, sample.skinContact ? 1 : 0)

            if let skinTempRaw = sample.skinTempRaw {
                sqlite3_bind_int64(statement, 9, Int64(skinTempRaw))
            } else {
                sqlite3_bind_null(statement, 9)
            }

            if let skinTempV24 = sample.skinTempV24DeciC {
                sqlite3_bind_int64(statement, 10, Int64(skinTempV24))
            } else {
                sqlite3_bind_null(statement, 10)
            }

            if let spo2Red = sample.spo2RawRed {
                sqlite3_bind_int64(statement, 11, Int64(spo2Red))
            } else {
                sqlite3_bind_null(statement, 11)
            }

            if let spo2Ir = sample.spo2RawIr {
                sqlite3_bind_int64(statement, 12, Int64(spo2Ir))
            } else {
                sqlite3_bind_null(statement, 12)
            }

            if let spo2Cand = sample.spo2CandidatePct {
                sqlite3_bind_int64(statement, 13, Int64(spo2Cand))
            } else {
                sqlite3_bind_null(statement, 13)
            }

            if let respRaw = sample.respirationRaw {
                sqlite3_bind_int64(statement, 14, Int64(respRaw))
            } else {
                sqlite3_bind_null(statement, 14)
            }

            bindText(sample.source.rawValue, at: 15, in: statement)

            if let state = sample.strapSleepState {
                sqlite3_bind_int64(statement, 16, Int64(state))
            } else {
                sqlite3_bind_null(statement, 16)
            }

            let stepCode = sqlite3_step(statement)
            guard stepCode == SQLITE_DONE else {
                throw NoopSQLiteError.stepFailed(code: stepCode, message: lastErrorMessage(on: handle))
            }
        }
    }

    public func fetchSamples(
        daysBack: Int = 35,
        referenceDate: Date = Date()
    ) -> [BleSensorSample] {
        let cutoff = Int64(referenceDate.timeIntervalSince1970) - Int64(max(1, daysBack)) * 86_400
        return fetchSamples(from: cutoff, to: Int64.max)
    }

    public func fetchSamples(
        from startTimestamp: Int64,
        to endTimestamp: Int64
    ) -> [BleSensorSample] {
        guard startTimestamp <= endTimestamp else { return [] }
        lock.lock()
        defer { lock.unlock() }

        guard let handle = try? requireDatabase() else { return [] }

        let sql = """
        SELECT
            timestamp,
            heart_rate,
            rr_json,
            accel_g,
            accel_x,
            accel_y,
            accel_z,
            skin_contact,
            skin_temp_raw,
            skin_temp_v24_deci_c,
            spo2_red,
            spo2_ir,
            spo2_candidate_pct,
            resp_raw,
            source,
            strap_sleep_state
        FROM ble_samples
        WHERE timestamp >= ?1 AND timestamp <= ?2
        ORDER BY timestamp ASC;
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK,
              let statement = stmt else {
            return []
        }
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_int64(statement, 1, startTimestamp)
        sqlite3_bind_int64(statement, 2, endTimestamp)

        var results: [BleSensorSample] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let timestamp = sqlite3_column_int64(statement, 0)
            let heartRate = Int(sqlite3_column_int64(statement, 1))
            let rrJson = columnText(statement, index: 2) ?? "[]"
            let rrs = Self.decodeRRArray(rrJson)

            let accelG: Double? = sqlite3_column_type(statement, 3) == SQLITE_NULL
                ? nil
                : sqlite3_column_double(statement, 3)

            let accelX: Double? = sqlite3_column_type(statement, 4) == SQLITE_NULL
                ? nil
                : sqlite3_column_double(statement, 4)

            let accelY: Double? = sqlite3_column_type(statement, 5) == SQLITE_NULL
                ? nil
                : sqlite3_column_double(statement, 5)

            let accelZ: Double? = sqlite3_column_type(statement, 6) == SQLITE_NULL
                ? nil
                : sqlite3_column_double(statement, 6)

            let skinContact = sqlite3_column_int(statement, 7) != 0

            let skinTempRaw: Int? = sqlite3_column_type(statement, 8) == SQLITE_NULL
                ? nil
                : Int(sqlite3_column_int64(statement, 8))

            let skinTempV24: Int? = sqlite3_column_type(statement, 9) == SQLITE_NULL
                ? nil
                : Int(sqlite3_column_int64(statement, 9))

            let spo2Red: Int? = sqlite3_column_type(statement, 10) == SQLITE_NULL
                ? nil
                : Int(sqlite3_column_int64(statement, 10))

            let spo2Ir: Int? = sqlite3_column_type(statement, 11) == SQLITE_NULL
                ? nil
                : Int(sqlite3_column_int64(statement, 11))

            let spo2Cand: Int? = sqlite3_column_type(statement, 12) == SQLITE_NULL
                ? nil
                : Int(sqlite3_column_int64(statement, 12))

            let respRaw: Int? = sqlite3_column_type(statement, 13) == SQLITE_NULL
                ? nil
                : Int(sqlite3_column_int64(statement, 13))

            let sourceRaw = columnText(statement, index: 14) ?? BleSampleSource.historical.rawValue
            let source = BleSampleSource(rawValue: sourceRaw) ?? .historical

            let strapSleepState: Int? = sqlite3_column_type(statement, 15) == SQLITE_NULL
                ? nil
                : Int(sqlite3_column_int64(statement, 15))

            results.append(
                BleSensorSample(
                    timestamp: timestamp,
                    heartRate: heartRate,
                    rrIntervalsMs: rrs,
                    accelMagnitudeG: accelG,
                    accelX: accelX,
                    accelY: accelY,
                    accelZ: accelZ,
                    skinContact: skinContact,
                    skinTempRaw: skinTempRaw,
                    skinTempV24DeciC: skinTempV24,
                    spo2RawRed: spo2Red,
                    spo2RawIr: spo2Ir,
                    spo2CandidatePct: spo2Cand,
                    respirationRaw: respRaw,
                    strapSleepState: strapSleepState,
                    source: source
                )
            )
        }

        return results
    }

    public func totalSampleCount() -> Int {
        lock.lock()
        defer { lock.unlock() }

        guard let handle = try? requireDatabase() else { return 0 }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT COUNT(*) FROM ble_samples;", -1, &stmt, nil) == SQLITE_OK,
              let statement = stmt else {
            return 0
        }
        defer { sqlite3_finalize(statement) }

        guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(statement, 0))
    }

    // MARK: - Historical Sync Audit Log

    public func recordHistorySyncCursor(trimCursor: UInt32, recordsCommitted: Int) throws {
        lock.lock()
        defer { lock.unlock() }
        let handle = try requireDatabase()
        try writeSyncCursor(trimCursor: trimCursor, recordsCommitted: recordsCommitted, at: Date(), on: handle)
    }

    private func writeSyncCursor(
        trimCursor: UInt32, recordsCommitted: Int, at date: Date, on handle: OpaquePointer
    ) throws {
        let statement = try prepare("""
        INSERT INTO history_sync_log (synced_at, trim_cursor, records_committed)
        VALUES (?1, ?2, ?3);
        """, on: handle)
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_double(statement, 1, date.timeIntervalSince1970)
        sqlite3_bind_int64(statement, 2, Int64(trimCursor))
        sqlite3_bind_int64(statement, 3, Int64(recordsCommitted))

        let stepCode = sqlite3_step(statement)
        guard stepCode == SQLITE_DONE else {
            throw NoopSQLiteError.stepFailed(code: stepCode, message: lastErrorMessage(on: handle))
        }
    }

    public func recordHistorySyncCursor(lastUnix: Int64, recordCount: Int) throws {
        try recordHistorySyncCursor(
            trimCursor: UInt32(clamping: max(0, lastUnix)),
            recordsCommitted: recordCount
        )
    }

    // MARK: - Long-Term Coach Memory CRUD

    public func loadMemory() -> [CoachMemoryItem] {
        lock.lock()
        defer { lock.unlock() }

        guard let handle = try? requireDatabase() else { return [] }
        let sql = """
        SELECT id, category, content, created_at
        FROM coach_memory
        ORDER BY created_at DESC, rowid DESC;
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK,
              let statement = stmt else {
            return []
        }
        defer { sqlite3_finalize(statement) }

        var items: [CoachMemoryItem] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = columnText(statement, index: 0),
                  let categoryRaw = columnText(statement, index: 1),
                  let content = columnText(statement, index: 2) else {
                continue
            }
            let createdAtUnix = sqlite3_column_double(statement, 3)
            let category = CoachMemoryCategory(rawValue: categoryRaw) ?? .note
            items.append(
                CoachMemoryItem(
                    id: id,
                    category: category,
                    content: content,
                    createdAt: Date(timeIntervalSince1970: createdAtUnix)
                )
            )
        }
        return items
    }

    public func saveMemoryItem(_ item: CoachMemoryItem) throws {
        lock.lock()
        defer { lock.unlock() }

        let handle = try requireDatabase()
        let sql = """
        INSERT INTO coach_memory (id, category, content, created_at)
        VALUES (?1, ?2, ?3, ?4)
        ON CONFLICT(id) DO UPDATE SET
            category = excluded.category,
            content = excluded.content,
            created_at = excluded.created_at;
        """

        var stmt: OpaquePointer?
        let prepCode = sqlite3_prepare_v2(handle, sql, -1, &stmt, nil)
        guard prepCode == SQLITE_OK, let statement = stmt else {
            throw NoopSQLiteError.prepareFailed(code: prepCode, message: lastErrorMessage(on: handle))
        }
        defer { sqlite3_finalize(statement) }

        bindText(item.id, at: 1, in: statement)
        bindText(item.category.rawValue, at: 2, in: statement)
        bindText(item.content, at: 3, in: statement)
        sqlite3_bind_double(statement, 4, item.createdAt.timeIntervalSince1970)

        let stepCode = sqlite3_step(statement)
        guard stepCode == SQLITE_DONE else {
            throw NoopSQLiteError.stepFailed(code: stepCode, message: lastErrorMessage(on: handle))
        }
    }

    public func deleteMemoryItem(id: String) throws {
        lock.lock()
        defer { lock.unlock() }

        let handle = try requireDatabase()
        let sql = "DELETE FROM coach_memory WHERE id = ?1;"

        var stmt: OpaquePointer?
        let prepCode = sqlite3_prepare_v2(handle, sql, -1, &stmt, nil)
        guard prepCode == SQLITE_OK, let statement = stmt else {
            throw NoopSQLiteError.prepareFailed(code: prepCode, message: lastErrorMessage(on: handle))
        }
        defer { sqlite3_finalize(statement) }

        bindText(id, at: 1, in: statement)

        let stepCode = sqlite3_step(statement)
        guard stepCode == SQLITE_DONE else {
            throw NoopSQLiteError.stepFailed(code: stepCode, message: lastErrorMessage(on: handle))
        }
    }

    // MARK: - Internal SQLite Helpers

    private func openAndMigrateIfNeeded() {
        guard db == nil else { return }

        let dir = databaseURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let openCode = sqlite3_open_v2(databaseURL.path, &handle, flags, nil)
        guard openCode == SQLITE_OK, let handle else {
            if let handle {
                sqlite3_close_v2(handle)
            }
            return
        }

        sqlite3_busy_timeout(handle, 5_000)
        try? execute(sql: "PRAGMA journal_mode = WAL;", on: handle)
        try? execute(sql: "PRAGMA synchronous = FULL;", on: handle)
        try? execute(sql: "PRAGMA busy_timeout = 5000;", on: handle)

        let schemaSQL = """
        CREATE TABLE IF NOT EXISTS ble_samples (
            timestamp INTEGER PRIMARY KEY,
            heart_rate INTEGER NOT NULL,
            rr_json TEXT NOT NULL,
            accel_g REAL,
            accel_x REAL,
            accel_y REAL,
            accel_z REAL,
            skin_contact INTEGER NOT NULL,
            skin_temp_raw INTEGER,
            skin_temp_v24_deci_c INTEGER,
            spo2_red INTEGER,
            spo2_ir INTEGER,
            spo2_candidate_pct INTEGER,
            resp_raw INTEGER,
            source TEXT NOT NULL,
            strap_sleep_state INTEGER
        );

        CREATE TABLE IF NOT EXISTS history_sync_log (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            synced_at REAL NOT NULL,
            trim_cursor INTEGER NOT NULL,
            records_committed INTEGER NOT NULL
        );

        CREATE TABLE IF NOT EXISTS raw_history (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            received_at REAL NOT NULL,
            frame BLOB NOT NULL
        );

        CREATE TABLE IF NOT EXISTS coach_memory (
            id TEXT PRIMARY KEY,
            category TEXT NOT NULL,
            content TEXT NOT NULL,
            created_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS schema_meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );
        """

        do {
            try execute(sql: schemaSQL, on: handle)
            let addedColumns = try migrateBleSampleColumnsIfNeeded(on: handle)
            self.db = handle
            // `strap_sleep_state` is filled apart, off the launch path (`backfillStrapSleepStateIfNeeded`):
            // replaying 14 days of raw_history here would block the app at launch.
            let v24BackfillPending = !addedColumns.subtracting(["strap_sleep_state"]).isEmpty
                || !isSchemaFlagSet("v24_backfill_done", on: handle)
            if v24BackfillPending {
                try backfillDerivedFieldsFromRawHistory(on: handle)
                try setSchemaFlag("v24_backfill_done", value: "1", on: handle)
            }
        } catch {
            if self.db == nil {
                sqlite3_close_v2(handle)
            }
        }
    }

    /// Adds newer derived columns (`accel_x/y/z`, `skin_temp_v24_deci_c`, `spo2_candidate_pct`, `strap_sleep_state`)
    /// to existing `ble_samples` tables without losing rows. Returns the columns that were added.
    private func migrateBleSampleColumnsIfNeeded(on handle: OpaquePointer) throws -> Set<String> {
        var existing: Set<String> = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, "PRAGMA table_info(ble_samples);", -1, &stmt, nil) == SQLITE_OK,
           let statement = stmt {
            defer { sqlite3_finalize(statement) }
            while sqlite3_step(statement) == SQLITE_ROW {
                if let name = columnText(statement, index: 1) {
                    existing.insert(name)
                }
            }
        }
        let required: [(String, String)] = [
            ("accel_x", "REAL"),
            ("accel_y", "REAL"),
            ("accel_z", "REAL"),
            ("skin_temp_v24_deci_c", "INTEGER"),
            ("spo2_candidate_pct", "INTEGER"),
            ("strap_sleep_state", "INTEGER"),
        ]
        var added: Set<String> = []
        for (col, sqlType) in required where !existing.contains(col) {
            try execute(sql: "ALTER TABLE ble_samples ADD COLUMN \(col) \(sqlType);", on: handle)
            added.insert(col)
        }
        return added
    }

    private static let strapStateDoneKey = "strap_sleep_state_backfill_done"
    private static let strapStateCursorKey = "strap_sleep_state_backfill_cursor"

    /// Fills `strap_sleep_state` of rows written before it was decoded, from `raw_history`. Meant to run
    /// off the main thread: each batch holds the lock only to read and to write (frames are decoded without
    /// it, so the screens can read meanwhile) and saves its cursor in the same
    /// transaction, so an interrupted run goes on where it stopped. Only that column is written
    /// (`UPDATE ... WHERE strap_sleep_state IS NULL`). Returns the number of rows filled.
    @discardableResult
    public func backfillStrapSleepStateIfNeeded(batchSize: Int = 2_000, maxBatches: Int? = nil) -> Int {
        let size = max(1, batchSize)
        var filled = 0
        var batches = 0
        while maxBatches.map({ batches < $0 }) ?? true {
            batches += 1
            // Read under the lock, decode without it (CRC + decoding of up to `size` frames), write under it.
            let read: (frames: [Data], lastId: Int64, finished: Bool)?? = {
                lock.lock()
                defer { lock.unlock() }
                guard let handle = try? requireDatabase() else { return nil }
                if isSchemaFlagSet(Self.strapStateDoneKey, on: handle) { return .some(nil) }
                return try? strapStateFrames(batchSize: size, on: handle)
            }()
            guard let read, let batch = read else { break }
            strapStateDecodeHook?()
            let updates = Self.strapStates(in: batch.frames)
            let written: Int? = {
                lock.lock()
                defer { lock.unlock() }
                guard let handle = try? requireDatabase() else { return nil }
                return try? writeStrapStates(updates, lastId: batch.lastId, finished: batch.finished, on: handle)
            }()
            guard let written else { break }
            filled += written
            if batch.finished { break }
        }
        return filled
    }

    /// Called between reading a batch and decoding it, for the tests.
    var strapStateDecodeHook: (() -> Void)?

    func lockIsFreeForTests() -> Bool {
        guard lock.try() else { return false }
        lock.unlock()
        return true
    }

    /// The next frames of `raw_history` after the saved cursor; cheap filter only (v24 historical records
    /// long enough to hold frame[84]).
    private func strapStateFrames(batchSize: Int, on handle: OpaquePointer) throws
        -> (frames: [Data], lastId: Int64, finished: Bool) {
        var cursor: Int64 = 0
        let read = try prepare("SELECT value FROM schema_meta WHERE key = ?1;", on: handle)
        bindText(Self.strapStateCursorKey, at: 1, in: read)
        if sqlite3_step(read) == SQLITE_ROW, let text = columnText(read, index: 0) { cursor = Int64(text) ?? 0 }
        sqlite3_finalize(read)

        var frames: [Data] = []
        var lastId = cursor
        var fetched = 0
        let select = try prepare("SELECT id, frame FROM raw_history WHERE id > ? ORDER BY id LIMIT ?;", on: handle)
        sqlite3_bind_int64(select, 1, cursor)
        sqlite3_bind_int64(select, 2, Int64(batchSize))
        var code = sqlite3_step(select)
        while code == SQLITE_ROW {
            fetched += 1
            lastId = sqlite3_column_int64(select, 0)
            let count = Int(sqlite3_column_bytes(select, 1))
            if count >= 89, let bytes = sqlite3_column_blob(select, 1) {
                let raw = Data(bytes: bytes, count: count)
                if raw[4] == 47, raw[5] == 24 { frames.append(raw) }
            }
            code = sqlite3_step(select)
        }
        sqlite3_finalize(select)
        guard code == SQLITE_DONE else {
            throw NoopSQLiteError.stepFailed(code: code, message: lastErrorMessage(on: handle))
        }
        return (frames, lastId, fetched < batchSize)
    }

    static func strapStates(in frames: [Data]) -> [(ts: Int64, state: Int)] {
        frames.compactMap { raw in
            guard let parsed = Whoop4Frame.validateAndParse(raw),
                  case .historicalRecord(let sample) = Whoop4Decoder.decode(frame: parsed),
                  let state = sample.strapSleepState else { return nil }
            return (sample.timestamp, state)
        }
    }

    private func writeStrapStates(
        _ updates: [(ts: Int64, state: Int)], lastId: Int64, finished: Bool, on handle: OpaquePointer
    ) throws -> Int {
        var filled = 0
        try inTransaction(on: handle) {
            let update = try prepare(
                "UPDATE ble_samples SET strap_sleep_state = ?2 WHERE timestamp = ?1 AND strap_sleep_state IS NULL;",
                on: handle
            )
            defer { sqlite3_finalize(update) }
            for item in updates {
                sqlite3_reset(update)
                sqlite3_bind_int64(update, 1, item.ts)
                sqlite3_bind_int64(update, 2, Int64(item.state))
                let step = sqlite3_step(update)
                guard step == SQLITE_DONE else {
                    throw NoopSQLiteError.stepFailed(code: step, message: lastErrorMessage(on: handle))
                }
                filled += Int(sqlite3_changes(handle))
            }
            try setSchemaFlag(Self.strapStateCursorKey, value: String(lastId), on: handle)
            if finished { try setSchemaFlag(Self.strapStateDoneKey, value: "1", on: handle) }
        }
        return filled
    }


    private func isSchemaFlagSet(_ key: String, on handle: OpaquePointer) -> Bool {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT value FROM schema_meta WHERE key = ?1;", -1, &stmt, nil) == SQLITE_OK,
              let statement = stmt else {
            return false
        }
        defer { sqlite3_finalize(statement) }
        bindText(key, at: 1, in: statement)
        guard sqlite3_step(statement) == SQLITE_ROW else { return false }
        return columnText(statement, index: 0) == "1"
    }

    private func setSchemaFlag(_ key: String, value: String, on handle: OpaquePointer) throws {
        let statement = try prepare(
            "INSERT INTO schema_meta (key, value) VALUES (?1, ?2) ON CONFLICT(key) DO UPDATE SET value = excluded.value;",
            on: handle
        )
        defer { sqlite3_finalize(statement) }
        bindText(key, at: 1, in: statement)
        bindText(value, at: 2, in: statement)
        let code = sqlite3_step(statement)
        guard code == SQLITE_DONE else {
            throw NoopSQLiteError.stepFailed(code: code, message: lastErrorMessage(on: handle))
        }
    }

    /// Replays already-stored `raw_history` frames in bounded batches until complete
    /// to populate newly added derived fields (`accel_x/y/z`, `skin_temp_v24_deci_c`, `spo2_candidate_pct`, `strap_sleep_state`)
    /// without loading weeks of history into memory at once. Propagates errors so a failed run retries on next open.
    private func backfillDerivedFieldsFromRawHistory(on handle: OpaquePointer) throws {
        let batchSize = 2_000
        var lastId: Int64 = 0
        var batch: [BleSensorSample] = []
        batch.reserveCapacity(batchSize)

        while true {
            batch.removeAll(keepingCapacity: true)
            var fetchedRows = 0
            let statement = try prepare(
                "SELECT id, frame FROM raw_history WHERE id > ? ORDER BY id LIMIT ?;",
                on: handle
            )

            sqlite3_bind_int64(statement, 1, lastId)
            sqlite3_bind_int64(statement, 2, Int64(batchSize))

            var stepCode: Int32 = SQLITE_ROW
            while true {
                stepCode = sqlite3_step(statement)
                if stepCode != SQLITE_ROW { break }
                fetchedRows += 1
                lastId = sqlite3_column_int64(statement, 0)
                guard let bytes = sqlite3_column_blob(statement, 1) else { continue }
                let raw = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 1)))
                if let parsed = Whoop4Frame.validateAndParse(raw),
                   case .historicalRecord(let sample) = Whoop4Decoder.decode(frame: parsed),
                   sample.accelX != nil || sample.skinTempV24DeciC != nil || sample.spo2CandidatePct != nil
                    || sample.strapSleepState != nil {
                    batch.append(sample)
                }
            }
            sqlite3_finalize(statement)
            guard stepCode == SQLITE_DONE else {
                throw NoopSQLiteError.stepFailed(code: stepCode, message: lastErrorMessage(on: handle))
            }

            if !batch.isEmpty {
                try inTransaction(on: handle) {
                    try writeSamples(batch, on: handle)
                }
            }
            if fetchedRows < batchSize {
                break
            }
        }
    }

    private func requireDatabase() throws -> OpaquePointer {
        if db == nil {
            openAndMigrateIfNeeded()
        }
        guard let handle = db else {
            throw NoopSQLiteError.databaseUnavailable(databaseURL.path)
        }
        return handle
    }

    private func execute(sql: String, on handle: OpaquePointer) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let code = sqlite3_exec(handle, sql, nil, nil, &errMsg)
        if code != SQLITE_OK {
            let message: String
            if let errMsg {
                message = String(cString: errMsg)
                sqlite3_free(errMsg)
            } else {
                message = lastErrorMessage(on: handle)
            }
            throw NoopSQLiteError.executionFailed(code: code, message: message)
        }
    }

    private func bindText(_ value: String, at index: Int32, in statement: OpaquePointer) {
        value.withCString { cString in
            _ = sqlite3_bind_text(statement, index, cString, -1, sqliteTransient)
        }
    }

    private func columnText(_ statement: OpaquePointer, index: Int32) -> String? {
        guard let ptr = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: ptr)
    }

    private func lastErrorMessage(on handle: OpaquePointer) -> String {
        guard let cStr = sqlite3_errmsg(handle) else { return coreText("Erreur SQLite inconnue") }
        return String(cString: cStr)
    }

    private static func encodeRRArray(_ rrs: [Int]) -> String {
        guard !rrs.isEmpty else { return "[]" }
        return "[" + rrs.map(String.init).joined(separator: ",") + "]"
    }

    private static func decodeRRArray(_ json: String) -> [Int] {
        let trimmed = json.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 2, trimmed.first == "[", trimmed.last == "]" else {
            return []
        }
        let body = trimmed.dropFirst().dropLast()
        var out: [Int] = []
        for token in body.split(separator: ",") {
            if let val = Int(token.trimmingCharacters(in: .whitespaces)), val > 0 {
                out.append(val)
            }
        }
        return out
    }
}
