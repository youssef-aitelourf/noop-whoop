import CryptoKit
import Foundation

/// Writes down all that the strap says, before anything tries to understand it.
///
/// A record goes into the open file of its lane. A file is closed at one megabyte or after ten minutes,
/// compressed, then waits in `ready` until the server confirms it. Every call goes through one queue.
public final class RawJournal: @unchecked Sendable {
    public static let maxFileSize = 1_048_576
    public static let maxFileAge: TimeInterval = 10 * 60
    /// The light data stays this long on the iPhone after the server has it.
    public static let keptDays = 14
    static let localOwner = "local"
    static let partSize = 512 * 1024
    /// What cannot be written waits in memory. The strap's own data is never dropped.
    static let maxWaitingStream = 4 * 1_048_576

    private struct OpenFile {
        var handle: FileHandle
        var size: Int
        var records: Int
        var startedMs: Int64
        var endedMs: Int64
        var openedAt: Date
        /// Set when closing failed: compressing again at each record would be too much.
        var retryAt: Date?
    }

    private struct Waiting {
        var data: Data
        var phoneMs: Int64
    }

    private let root: URL
    private let queue = DispatchQueue(label: "com.youssefaitelourf.noop.raw", qos: .userInitiated)
    private let now: @Sendable () -> Date
    private var owner = RawJournal.localOwner
    private var open: [RawLane: OpenFile] = [:]
    private var waiting: [RawLane: [Waiting]] = [:]
    private var recovered = false
    private var sequence: UInt64

    public init(root: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.root = root
        self.now = now
        // The launch time comes first: the order holds from one launch to the next.
        sequence = UInt64(max(0, now().timeIntervalSince1970)) << 32
    }

    // MARK: Writing

    public func append(_ kind: RawKind, channel: UInt16 = 0, lane: RawLane = .strap, payload: Data) {
        let date = now()
        queue.async { self.write(kind, channel: channel, lane: lane, payload: payload, at: date) }
    }

    public func note(_ name: String, _ values: [String: String] = [:]) {
        var values = values
        values["note"] = name
        guard let payload = try? JSONSerialization.data(withJSONObject: values, options: [.sortedKeys]) else { return }
        append(.note, payload: payload)
    }

    /// Copies a file of the app, in parts of half a megabyte.
    public func appendAppFile(name: String, content: Data) {
        struct Part: Encodable { let name: String; let part: Int; let parts: Int; let size: Int }
        let count = max(1, (content.count + Self.partSize - 1) / Self.partSize)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        for index in 0..<count {
            guard var payload = try? encoder.encode(Part(name: name, part: index, parts: count, size: content.count))
            else { return }
            payload.append(UInt8(ascii: "\n"))
            payload.append(content.dropFirst(index * Self.partSize).prefix(Self.partSize))
            append(.appFile, lane: .app, payload: payload)
        }
    }

    /// Returns once all that was appended to the lane is on the disk. Throws when some of it is not:
    /// the strap must then keep its own copy.
    public func sync(_ lane: RawLane = .strap) throws {
        try queue.sync {
            try writeWaiting(lane)
            guard let file = open[lane] else { return }
            #if canImport(Darwin)
            // `fsync` alone may leave the data in the disk's own cache.
            if fcntl(file.handle.fileDescriptor, F_FULLFSYNC) == 0 { return }
            #endif
            try file.handle.synchronize()
        }
    }

    // MARK: Files

    /// Closes the files old enough, or all of them.
    public func closeFiles(all: Bool = false) {
        queue.sync {
            for lane in RawLane.allCases {
                try? writeWaiting(lane)
                guard let file = open[lane] else { continue }
                if all || now().timeIntervalSince(file.openedAt) >= Self.maxFileAge { try? close(lane) }
            }
        }
    }

    /// Closes the file of one lane now, whatever its age.
    public func closeFile(_ lane: RawLane) {
        queue.sync {
            try? writeWaiting(lane)
            if open[lane] != nil { try? close(lane) }
        }
    }

    /// Files to send: the light lanes first, then the oldest.
    public func readyFiles() -> [RawFile] {
        queue.sync {
            recoverIfNeeded()
            return files(in: folder("ready"))
        }
    }

    /// The server has it. The heavy signal is deleted, the rest stays for two weeks.
    public func markSent(_ file: RawFile) {
        queue.sync {
            let manager = FileManager.default
            if file.lane == .stream {
                try? manager.removeItem(at: file.url)
                return
            }
            move(file.url, to: "sent")
            let cutoff = now().addingTimeInterval(-Double(Self.keptDays) * 86_400)
            for old in files(in: folder("sent")) where Double(old.endedMs) / 1000 < cutoff.timeIntervalSince1970 {
                try? manager.removeItem(at: old.url)
            }
        }
    }

    /// The server will never take it: set aside, never deleted.
    public func markRefused(_ file: RawFile) {
        queue.sync { move(file.url, to: "refused") }
    }

    public func refusedCount() -> Int {
        queue.sync { files(in: folder("refused")).count }
    }

    /// The account the next records belong to. What was written without an account goes to the first one.
    /// False when the files of the account before could not be closed: to be tried again.
    @discardableResult
    public func setOwner(_ key: String?) -> Bool {
        queue.sync {
            let next = key ?? Self.localOwner
            guard next != owner else { return true }
            recoverIfNeeded()
            for lane in RawLane.allCases {
                try? writeWaiting(lane)
                if open[lane] != nil { try? close(lane) }
            }
            // A file that could not be closed must not go on receiving under another account.
            guard open.isEmpty, waiting.values.allSatisfy(\.isEmpty) else { return false }
            let unowned = owner == Self.localOwner ? files(in: folder("ready")) : []
            owner = next
            recovered = false
            for file in unowned { move(file.url, to: "ready") }
            return true
        }
    }

    // MARK: On the queue

    private func folder(_ name: String) -> URL {
        root.appendingPathComponent(owner, isDirectory: true).appendingPathComponent(name, isDirectory: true)
    }

    private func openURL(_ lane: RawLane) -> URL {
        folder("open").appendingPathComponent("\(lane.rawValue).raw")
    }

    private func write(_ kind: RawKind, channel: UInt16, lane: RawLane, payload: Data, at date: Date) {
        let ms = Int64(date.timeIntervalSince1970 * 1000)
        sequence += 1
        let record = RawRecord(kind: kind, channel: channel, sequence: sequence, phoneMs: ms, payload: payload)
        waiting[lane, default: []].append(Waiting(data: record.encoded(), phoneMs: ms))
        if (try? writeWaiting(lane)) == nil, lane == .stream {
            var total = waiting[lane, default: []].reduce(0) { $0 + $1.data.count }
            while total > Self.maxWaitingStream, let first = waiting[lane]?.first {
                total -= first.data.count
                waiting[lane]?.removeFirst()
            }
        }
        if let file = open[lane], file.retryAt.map({ now() >= $0 }) ?? true,
           file.size >= Self.maxFileSize || now().timeIntervalSince(file.openedAt) >= Self.maxFileAge,
           (try? close(lane)) == nil {
            open[lane]?.retryAt = now().addingTimeInterval(60)
        }
    }

    private func writeWaiting(_ lane: RawLane) throws {
        recoverIfNeeded()
        while let next = waiting[lane]?.first {
            var file = try open[lane] ?? create(lane)
            do {
                try file.handle.write(contentsOf: next.data)
            } catch {
                // Half a record may be there: the next try starts again from the last whole one.
                try? file.handle.truncate(atOffset: UInt64(file.size))
                open[lane] = file
                throw error
            }
            file.size += next.data.count
            file.records += 1
            file.startedMs = file.records == 1 ? next.phoneMs : min(file.startedMs, next.phoneMs)
            file.endedMs = max(file.endedMs, next.phoneMs)
            open[lane] = file
            waiting[lane]?.removeFirst()
        }
    }

    private func create(_ lane: RawLane) throws -> OpenFile {
        let url = openURL(lane)
        try makeFolder(url.deletingLastPathComponent())
        // One left by a failed close still holds records: never written over.
        guard !FileManager.default.fileExists(atPath: url.path) else {
            recovered = false
            throw CocoaError(.fileWriteFileExists)
        }
        try write(RawFormat.magic, to: url)
        let handle = try FileHandle(forUpdating: url)
        try handle.seekToEnd()
        return OpenFile(
            handle: handle, size: RawFormat.magic.count, records: 0, startedMs: 0, endedMs: 0, openedAt: now()
        )
    }

    private func close(_ lane: RawLane) throws {
        guard let file = open[lane] else { return }
        try file.handle.synchronize()
        try finish(openURL(lane), lane: lane)
        try? file.handle.close()
        open[lane] = nil
    }

    /// Compresses an open file into `ready`. The open one is deleted only once the other is on the disk.
    private func finish(_ url: URL, lane: RawLane) throws {
        let content = try Data(contentsOf: url)
        let (records, length) = RawFormat.records(in: content)
        if records.isEmpty {
            if content.count > RawFormat.magic.count { try keepDamaged(url) } else {
                try FileManager.default.removeItem(at: url)
            }
            return
        }
        let packed = try RawFormat.pack(content.prefix(length))
        let times = records.map(\.phoneMs)
        let name = RawFile.name(
            lane: lane, startedMs: max(0, times.min() ?? 0), endedMs: max(0, times.max() ?? 0), records: records.count,
            sha256: SHA256.hash(data: packed).map { String(format: "%02x", $0) }.joined()
        )
        try makeFolder(folder("ready"))
        let target = folder("ready").appendingPathComponent(name)
        try write(packed, to: target)
        let handle = try FileHandle(forWritingTo: target)
        try handle.synchronize()
        try handle.close()
        try FileManager.default.removeItem(at: url)
    }

    private func keepDamaged(_ url: URL) throws {
        try makeFolder(folder("damaged"))
        try FileManager.default.moveItem(at: url, to: folder("damaged").appendingPathComponent(UUID().uuidString))
    }

    /// The files left open by the last run of the app.
    private func recoverIfNeeded() {
        guard !recovered else { return }
        var done = true
        for lane in RawLane.allCases where open[lane] == nil {
            let url = openURL(lane)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            if (try? finish(url, lane: lane)) == nil { done = false }
        }
        recovered = done
    }

    private func files(in folder: URL) -> [RawFile] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return urls.compactMap(RawFile.init).sorted {
            let heavy = ($0.lane == .stream, $1.lane == .stream)
            if heavy.0 != heavy.1 { return heavy.1 }
            return ($0.startedMs, $0.sha256) < ($1.startedMs, $1.sha256)
        }
    }

    private func move(_ url: URL, to name: String) {
        let target = folder(name).appendingPathComponent(url.lastPathComponent)
        try? makeFolder(target.deletingLastPathComponent())
        if FileManager.default.fileExists(atPath: target.path) { try? FileManager.default.removeItem(at: url) } else {
            try? FileManager.default.moveItem(at: url, to: target)
        }
    }

    private func makeFolder(_ url: URL) throws {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // Up to several hundred megabytes, and the server has them: not for iCloud's copy of the iPhone.
        var folder = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }

    private func write(_ data: Data, to url: URL) throws {
        // Readable while the iPhone is locked: the strap speaks all night.
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
