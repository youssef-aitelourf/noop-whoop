import CryptoKit
import Foundation
import NoopCore
import Observation

struct StepHistory: Codable, Sendable {
    let steps: [String: Int]
    let meters: [String: Double]
}

struct TileSettings: Codable, Sendable {
    let tiles: [String]
    let journalEnabled: Bool
    // Added later: keep these optional, older copies do not have them.
    var dayActivity: String?
    var maxHeartRate: Int?
    var calibration: EnergyCorrection?
    var homeCards: [String]?
    var resizedCards: [String]?
    var stepGoal: Int?
    var dayPoints: DayPointHistory?
}

/// What the iPhone owns. Raw strap records, keys and example data are never part of it.
struct PersonalData: Sendable {
    var weights: [WeightEntry]?
    var steps: StepHistory?
    var workouts: [ManualSession]?
    var journal: [String: JournalEntry]?
    var coachMemory: [CoachMemoryItem]?
    var tiles: TileSettings?
    var whoopDays: [DaySummary]?
}

/// Copies the iPhone's data to the server. It only comes back when the user connects a device, except
/// for weigh-ins added to the account elsewhere.
@Observable
@MainActor
final class BackupSync {
    /// The iPhone and the account both hold data: the user says which one to keep.
    private(set) var needsChoice = false
    /// The account already has a copy. An empty account must never wipe this iPhone.
    private(set) var accountHasCopy = false
    private(set) var lastSyncedAt: Date?
    private(set) var isSyncing = false

    @ObservationIgnored weak var source: AppState?
    @ObservationIgnored private let nutrition: NutritionStore
    @ObservationIgnored private var saved = Saved()
    /// Its file cannot be read yet: nothing is written over it.
    @ObservationIgnored private(set) var isUnreadable = false
    @ObservationIgnored private var scheduled: Task<Void, Never>?
    @ObservationIgnored private var pendingSync = false
    @ObservationIgnored private let file = NoopPersistence.shared.fileURL
        .deletingLastPathComponent().appending(path: "backup-sync.json")

    private static let schemaVersion = 1
    private static let exportInterval: TimeInterval = 7 * 24 * 3600

    /// `hashes` holds what the server already has, block by block.
    private struct Saved: Codable {
        var account: NutritionStore.Account?
        var hashes: [String: String] = [:]
        var lastSyncedAt: Date?
        var lastExportedAt: Date?
        /// This iPhone lost its data: the copy of `account` comes back first. Optional: older files do not have it.
        var needsRestore: Bool?
        /// Date of the `weights` block as last sent, or as last found to need nothing. Optional for the same reason.
        var weightsDate: Date?
    }

    init(nutrition: NutritionStore) {
        self.nutrition = nutrition
        nutrition.onAccountClosed = { [weak self] in self?.accountClosed() }
        reload()
    }

    /// Also called once an unreadable file can be read.
    func reload() {
        let read = StoredFile.read(at: file) { try JSONDecoder().decode(Saved.self, from: $0) }
        isUnreadable = read.isUnreadable
        saved = read.value ?? Saved()
        lastSyncedAt = saved.lastSyncedAt
    }

    var holdsAccount: Bool { saved.account != nil }

    /// This iPhone lost its data: the account's copy must come back, not be written over. Whose data it
    /// was is kept: what is left here never goes to another account without being asked for.
    func forgetCopies() {
        scheduled?.cancel()
        saved.hashes = [:]
        saved.lastSyncedAt = nil
        saved.needsRestore = true
        lastSyncedAt = nil
        save()
    }

    /// Groups changes made close together into one copy.
    func scheduleSync(after delay: Duration = .seconds(5)) {
        guard nutrition.isConnected else { return }
        if isSyncing {
            pendingSync = true
            return
        }
        scheduled?.cancel()
        scheduled = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            // Its own task: a change made during the copy must not interrupt it.
            Task { await sync() }
        }
    }

    func sync() async {
        guard !isSyncing, !needsChoice, !nutrition.needsPassword, let account = nutrition.account, let source,
              !source.isStorageBlocked
        else { return }
        isSyncing = true
        defer { finishSync() }
        do {
            if saved.account != account || saved.needsRestore == true {
                guard try await attach(to: account, source: source) else { return }
            }
            try await receiveWeights(from: account, into: source)
            try await send(source.personalData, force: false)
            try await exportIfDue()
        } catch NoopServerError.refused(status: 409, _) {
            needsChoice = true
        } catch {
            // The next change, or the next opening of the app, tries again.
        }
    }

    /// First copy with this account. False when the user has to choose first.
    private func attach(to account: NutritionStore.Account, source: AppState) async throws -> Bool {
        let copies = try await nutrition.call { try await $0.backupList() }
        accountHasCopy = !copies.isEmpty
        // Data already copied to another account never goes to this one without being asked for.
        let belongsToAnother = saved.account != nil && saved.account != account
        if belongsToAnother && (source.hasPersonalData || accountHasCopy) {
            needsChoice = true
            return false
        }
        if source.hasPersonalData && accountHasCopy {
            needsChoice = true
            return false
        }
        source.restore(try await download(copies))
        NoopPersistence.shared.flush()
        saved = Saved(account: account)
        save()
        return true
    }

    /// Before the `weights` block is written over, the days added to it elsewhere come to this iPhone.
    /// A failure stops the copy, which is tried again later.
    private func receiveWeights(from account: NutritionStore.Account, into source: AppState) async throws {
        let copies = try await nutrition.call { try await $0.backupList() }
        guard let info = copies.first(where: { $0.block == "weights" }),
              WeightLog.mustReadAccount(updatedAt: info.updatedAt, lastSent: saved.weightsDate)
        else { return }
        let block = try await nutrition.call { try await $0.backup("weights", as: [WeightEntry].self) }
        guard nutrition.account == account else { throw CancellationError() }
        // Merged into the weigh-ins as they are now: they may have changed during the call.
        source.mergeAccountWeights(block.data)
        if source.personalData.weights == block.data {
            saved.weightsDate = info.updatedAt
        } else {
            // Written back even when the iPhone's own weigh-ins did not change.
            saved.hashes["weights"] = nil
        }
        save()
    }

    func keepThisIPhone() async throws {
        guard let account = nutrition.account, let source else { return }
        scheduled?.cancel()
        isSyncing = true
        defer { finishSync() }
        let previousSaved = saved
        saved = Saved(account: account)
        do {
            try await send(source.personalData, force: true)
            needsChoice = false
            save()
        } catch {
            saved = previousSaved
            save()
            throw error
        }
    }

    func useAccountCopy() async throws {
        guard let account = nutrition.account, let source else { return }
        scheduled?.cancel()
        isSyncing = true
        defer { finishSync() }
        let copies = try await nutrition.call { try await $0.backupList() }
        accountHasCopy = !copies.isEmpty
        // An empty account has nothing to restore. Emptying this iPhone would lose the only copy.
        guard accountHasCopy else {
            isSyncing = false
            try await keepThisIPhone()
            return
        }
        var data = try await download(copies)
        // Replaces, never mixes: what the account does not have is emptied here.
        data.steps = data.steps ?? StepHistory(steps: [:], meters: [:])
        data.weights = data.weights ?? []
        data.workouts = data.workouts ?? []
        data.journal = data.journal ?? [:]
        data.coachMemory = data.coachMemory ?? []
        source.restore(data, replacingSteps: true)
        // Recorded once the data is on disk: a restore cut short is asked for again.
        NoopPersistence.shared.flush()
        saved = Saved(account: account)
        needsChoice = false
        save()
    }

    /// A change made during a copy is sent after it.
    private func finishSync() {
        isSyncing = false
        if pendingSync {
            pendingSync = false
            scheduleSync(after: .seconds(1))
        }
    }

    /// Keeps which account the data was copied to, to notice a different one later.
    private func accountClosed() {
        scheduled?.cancel()
        needsChoice = false
        Self.removeAutomaticExports()
        saved.lastExportedAt = nil
        save()
    }

    // MARK: Blocks

    private func send(_ data: PersonalData, force: Bool) async throws {
        try await send("weights", data.weights, force)
        try await send("steps", data.steps, force)
        try await send("workouts", data.workouts, force)
        try await send("journal", data.journal, force)
        try await send("coach_memory", data.coachMemory, force)
        try await send("tiles", data.tiles, force)
        try await send("whoop_days", data.whoopDays, force)
        saved.lastSyncedAt = Date()
        lastSyncedAt = saved.lastSyncedAt
        save()
    }

    private func send<Content: Codable & Sendable>(_ block: String, _ content: Content?, _ force: Bool) async throws {
        guard let content else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let hash = SHA256.hash(data: try encoder.encode(content)).map { String(format: "%02x", $0) }.joined()
        guard force || saved.hashes[block] != hash else { return }
        // Whole seconds, which is what is sent.
        let date = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        let backup = BackupBlock(updatedAt: date, schemaVersion: Self.schemaVersion, data: content)
        try await nutrition.call { try await $0.saveBackup(block, backup, force: force) }
        saved.hashes[block] = hash
        if block == "weights" { saved.weightsDate = date }
        save()
    }

    private func download(_ copies: [BackupBlockInfo]) async throws -> PersonalData {
        let blocks = Set(copies.map(\.block))
        var data = PersonalData()
        data.weights = try await download("weights", from: blocks)
        data.steps = try await download("steps", from: blocks)
        data.workouts = try await download("workouts", from: blocks)
        data.journal = try await download("journal", from: blocks)
        data.coachMemory = try await download("coach_memory", from: blocks)
        data.tiles = try await download("tiles", from: blocks)
        // Strap days are kept for the export only: the app rebuilds them from the strap or WHOOP.
        return data
    }

    private func download<Content: Codable & Sendable>(_ block: String, from blocks: Set<String>) async throws -> Content? {
        guard blocks.contains(block) else { return nil }
        return try await nutrition.call { try await $0.backup(block, as: Content.self) }.data
    }

    // MARK: Weekly export

    /// Visible in the Files app, in case the server is lost. Removed when signing out.
    private static var automaticExport: URL {
        URL.documentsDirectory.appending(path: automaticName(AppLanguage.current))
    }

    /// The name in each language, so that a change of language leaves no copy behind.
    private static func automaticName(_ language: AppLanguage) -> String {
        switch language {
        case .french: "Noop - copie automatique.json"
        case .english: "Noop - automatic copy.json"
        }
    }

    private static func removeAutomaticExports(keeping kept: URL? = nil) {
        for language in AppLanguage.allCases {
            let url = URL.documentsDirectory.appending(path: automaticName(language))
            if url != kept { try? FileManager.default.removeItem(at: url) }
        }
    }

    private func exportIfDue() async throws {
        if let last = saved.lastExportedAt, Date().timeIntervalSince(last) < Self.exportInterval { return }
        try await writeExport(to: Self.automaticExport)
        Self.removeAutomaticExports(keeping: Self.automaticExport)
        saved.lastExportedAt = Date()
        save()
    }

    /// A copy the user asked for. It stays until they delete it.
    @discardableResult
    func export() async throws -> URL {
        let url = URL.documentsDirectory.appending(path: String(localized: "Noop - copie du \(LocalDay.today).json"))
        try await writeExport(to: url)
        return url
    }

    private func writeExport(to url: URL) async throws {
        let data = try await nutrition.call { try await $0.export() }
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    private func save() {
        guard !isUnreadable, let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
