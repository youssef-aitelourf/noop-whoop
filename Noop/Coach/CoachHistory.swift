import Foundation
import NoopCore
import Observation

/// Every message and decision of the coach, kept in an append-only file and copied to the server.
@Observable
@MainActor
final class CoachHistory {
    struct Line: Codable, Sendable {
        /// The account that was connected. Nil is claimed by the first account connected after it.
        var owner: String?
        /// About example data: never sent.
        var isExample: Bool?
        let event: CoachLogEvent
    }

    /// What the server has, kept beside the file so that the file is only ever appended to.
    struct SyncState: Codable, Sendable {
        var sent: [String: String] = [:]
        /// Refused by the server on their own: kept here, never sent again.
        var rejected: Set<String> = []
        /// Accounts whose older lines were fetched since signing in.
        var fetched: Set<String> = []
        var isBackfilled = false
        /// Lines written signed out: the first account connected after them. Optional: older files do not have it.
        var claimed: [String: String]?
    }

    /// In the order they were written.
    private(set) var lines: [Line] = []

    @ObservationIgnored var state = SyncState()
    @ObservationIgnored var syncing: Task<Void, Never>?
    @ObservationIgnored var needsAnotherPass = false
    @ObservationIgnored var isErasing = false
    @ObservationIgnored let nutrition: NutritionStore
    @ObservationIgnored private var known: Set<UUID> = []
    @ObservationIgnored private(set) var isLoaded = false
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private let file: URL
    @ObservationIgnored private let stateFile: URL

    init(nutrition: NutritionStore, folder: URL = NoopPersistence.shared.fileURL.deletingLastPathComponent()) {
        self.nutrition = nutrition
        file = folder.appending(path: "coach-history.jsonl")
        stateFile = folder.appending(path: "coach-history-sync.json")
    }

    var accountKey: String? {
        nutrition.account.map { "\($0.serverURL.absoluteString)|\($0.email)" }
    }

    /// What the connected account may see. Another account's lines stay in the file, hidden.
    var visibleLines: [Line] {
        let account = accountKey
        return lines.filter { belongs($0, to: account) }
    }

    /// A line nobody claimed yet is shown to whoever is here.
    private func belongs(_ line: Line, to account: String?) -> Bool {
        guard let owner = owner(of: line) else { return true }
        return owner == account
    }

    func owner(of line: Line) -> String? {
        let id = line.event.id.uuidString
        return line.owner ?? state.sent[id] ?? state.claimed?[id]
    }

    /// Before any request: without a network, they must not wait for the next account.
    func claimLines(for account: String) {
        let free = lines.filter { owner(of: $0) == nil }.map(\.event.id.uuidString)
        guard !free.isEmpty else { return }
        state.claimed = (state.claimed ?? [:]).merging(free.map { ($0, account) }) { old, _ in old }
        saveState()
    }

    /// A decision goes where its message went, even when the account changed since.
    private func owner(ofMessage id: CoachMessage.ID) -> String? {
        guard let line = lines.last(where: { $0.event.message?.id == id }) else { return accountKey }
        return owner(of: line)
    }

    // MARK: Reading

    /// Off the main thread. A file that cannot be read now (locked iPhone) is read at the next call.
    func load() async {
        if isLoaded { return }
        if let loading { return await loading.value }
        let task = Task {
            let (file, stateFile) = (file, stateFile)
            let read = await Task.detached { Self.read(file: file, stateFile: stateFile) }.value
            guard let read else { return }
            // Lines added while reading may or may not be in what was read.
            var seen: Set<UUID> = []
            lines = (read.lines + lines).filter { seen.insert($0.event.id).inserted }
            known = seen
            state = read.state
            isLoaded = true
        }
        loading = task
        await task.value
        loading = nil
    }

    nonisolated private static func read(file: URL, stateFile: URL) -> (lines: [Line], state: SyncState)? {
        var data = Data()
        if FileManager.default.fileExists(atPath: file.path) {
            guard let content = try? Data(contentsOf: file) else { return nil }
            data = content
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // A corrupt line, such as one cut by a crash, is skipped.
        let lines = data.split(separator: UInt8(ascii: "\n")).compactMap { try? decoder.decode(Line.self, from: $0) }
        let state = (try? Data(contentsOf: stateFile)).flatMap { try? JSONDecoder().decode(SyncState.self, from: $0) }
        return (lines, state ?? SyncState())
    }

    /// Newest first.
    func events(of kind: CoachLogEvent.Kind) -> [CoachLogEvent] {
        visibleLines.map(\.event).filter { $0.kind == kind }.sorted { $0.at > $1.at }
    }

    func recentDecisions(_ count: Int) -> [CoachLogEvent] {
        let real = visibleLines.filter { $0.isExample != true && $0.event.kind == .decision }.map(\.event)
        return Array(real.sorted { $0.at > $1.at }.prefix(count))
    }

    // MARK: Writing

    /// `owner` is the account at the time of the question: it can change before the answer.
    func append(_ event: CoachLogEvent, isExample: Bool, owner: String?) {
        write([Line(owner: owner, isExample: isExample, event: event)])
        synchronize()
    }

    func append(_ decision: CoachLogEvent, on message: CoachMessage, isExample: Bool) {
        append(decision, isExample: isExample, owner: owner(ofMessage: message.id))
    }

    /// Files once what was said before the history existed. Message identifiers make it safe to repeat.
    func backfill(_ messages: [CoachMessage], isExample: (CoachMessage) -> Bool) {
        guard isLoaded, !state.isBackfilled else { return }
        var added: [Line] = []
        for message in messages {
            let example = isExample(message)
            added.append(Line(owner: accountKey, isExample: example, event: .message(message)))
            for proposal in message.proposals ?? [] where proposal.status != .pending {
                let outcome: CoachLogEvent.Outcome = proposal.status == .accepted ? .accepted : .refused
                guard !lines.contains(where: { $0.event.proposalId == proposal.id && $0.event.outcome == outcome })
                else { continue }
                let event = CoachLogEvent.decision(
                    outcome, proposalId: proposal.id, action: proposal.action, at: message.timestamp
                )
                added.append(Line(owner: accountKey, isExample: example, event: event))
            }
        }
        write(added)
        state.isBackfilled = true
        saveState()
    }

    /// Adds the lines not already here.
    func write(_ added: [Line]) {
        let new = added.filter { known.insert($0.event.id).inserted }
        guard !new.isEmpty else { return }
        lines += new
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var data = Data()
        for line in new {
            guard let encoded = try? encoder.encode(line) else { continue }
            data += encoded
            data.append(UInt8(ascii: "\n"))
        }
        appendToFile(data)
    }

    private func appendToFile(_ data: Data) {
        let manager = FileManager.default
        if !manager.fileExists(atPath: file.path) {
            try? manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            manager.createFile(
                atPath: file.path, contents: nil,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
            )
        }
        guard let handle = try? FileHandle(forUpdating: file) else { return }
        defer { try? handle.close() }
        guard let end = try? handle.seekToEnd() else { return }
        var data = data
        // A line cut by a crash must not swallow the next one.
        if end > 0 {
            try? handle.seek(toOffset: end - 1)
            if (try? handle.read(upToCount: 1))?.first != UInt8(ascii: "\n") {
                data.insert(UInt8(ascii: "\n"), at: 0)
            }
            _ = try? handle.seekToEnd()
        }
        try? handle.write(contentsOf: data)
    }

    func saveState() {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: stateFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Removes one account's lines from this iPhone atomically. The server is emptied first, by `erase()`.
    func removeLines(of account: String?) {
        let kept = lines.filter { !belongs($0, to: account) }
        let ids = Set(kept.map(\.event.id.uuidString))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var data = Data()
        for line in kept {
            guard let encoded = try? encoder.encode(line) else { continue }
            data += encoded
            data.append(UInt8(ascii: "\n"))
        }
        let manager = FileManager.default
        if !manager.fileExists(atPath: file.deletingLastPathComponent().path) {
            try? manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        lines = kept
        known = Set(kept.map(\.event.id))
        state.sent = state.sent.filter { ids.contains($0.key) }
        state.rejected.formIntersection(ids)
        state.claimed = state.claimed?.filter { ids.contains($0.key) }
        saveState()
    }
}
