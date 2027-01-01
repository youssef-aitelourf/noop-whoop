import Foundation
import os

public struct PersistedNoopState: Codable, Sendable, Equatable {
    public var mode: DataMode
    public var scenario: SyntheticScenario
    public var aiProvider: AiProvider
    public var aiModel: String
    public var whoopRedirectUri: String
    public var whoopLastSyncedAt: Date?
    public var syntheticDataset: WhoopDataset?
    public var liveDataset: WhoopDataset?
    public var journal: [String: JournalEntry]
    public var coachMessages: [CoachMessage]
    // Added after the first release: keep these optional, a missing required key resets the whole state.
    public var weights: [WeightEntry]?
    public var stepsByDay: [String: Int]?
    public var vitalsTiles: [String]?
    public var journalEnabled: Bool?
    public var metersByDay: [String: Double]?
    public var sessions: [ManualSession]?
    public var healthKit: HealthKitSyncPreferences?
    /// The coach uses the key kept on the iPhone even with an account. Nil means no.
    public var usesOwnAiKey: Bool?
    public var phoneDays: [String: PhoneHealthDay]?
    /// When My data was chosen: the coach is not sent what was said about examples before.
    public var realDataSince: Date?
    /// Entered by the user. Nil: estimated with the age.
    public var maxHeartRate: Int?
    /// A `DayActivity`, kept as text so that a value of a newer version cannot reset the state.
    public var dayActivity: String?
    /// The calibration with the weight, once the user applied it.
    public var energyCorrection: EnergyCorrection?
    /// The cards of the home page, as `HomeCard` names. `vitalsTiles` keeps the data ones for older versions.
    public var homeCards: [String]?
    /// The home cards that do not have their usual width.
    public var resizedCards: [String]?
    /// Chosen by the user. Nil: the usual steps stand for it.
    public var stepGoal: Int?
    /// The points of the day of the last months.
    public var dayPoints: DayPointHistory?

    public init(
        mode: DataMode = .synthetic,
        scenario: SyntheticScenario = .balanced,
        aiProvider: AiProvider = .auto,
        aiModel: String = "",
        whoopRedirectUri: String = WhoopAPIClient.defaultRedirectURI,
        whoopLastSyncedAt: Date? = nil,
        syntheticDataset: WhoopDataset? = nil,
        liveDataset: WhoopDataset? = nil,
        journal: [String: JournalEntry] = [:],
        coachMessages: [CoachMessage] = [],
        weights: [WeightEntry]? = nil,
        stepsByDay: [String: Int]? = nil,
        vitalsTiles: [String]? = nil,
        journalEnabled: Bool? = nil,
        metersByDay: [String: Double]? = nil,
        sessions: [ManualSession]? = nil,
        healthKit: HealthKitSyncPreferences? = nil,
        usesOwnAiKey: Bool? = nil,
        phoneDays: [String: PhoneHealthDay]? = nil,
        realDataSince: Date? = nil,
        maxHeartRate: Int? = nil,
        dayActivity: String? = nil,
        energyCorrection: EnergyCorrection? = nil,
        homeCards: [String]? = nil,
        resizedCards: [String]? = nil,
        stepGoal: Int? = nil,
        dayPoints: DayPointHistory? = nil
    ) {
        self.mode = mode
        self.scenario = scenario
        self.aiProvider = aiProvider
        self.aiModel = aiModel
        self.whoopRedirectUri = whoopRedirectUri
        self.whoopLastSyncedAt = whoopLastSyncedAt
        self.syntheticDataset = syntheticDataset
        self.liveDataset = liveDataset
        self.journal = journal
        self.coachMessages = coachMessages
        self.weights = weights
        self.stepsByDay = stepsByDay
        self.vitalsTiles = vitalsTiles
        self.journalEnabled = journalEnabled
        self.metersByDay = metersByDay
        self.sessions = sessions
        self.healthKit = healthKit
        self.usesOwnAiKey = usesOwnAiKey
        self.phoneDays = phoneDays
        self.realDataSince = realDataSince
        self.maxHeartRate = maxHeartRate
        self.dayActivity = dayActivity
        self.energyCorrection = energyCorrection
        self.homeCards = homeCards
        self.resizedCards = resizedCards
        self.stepGoal = stepGoal
        self.dayPoints = dayPoints
    }
}

/// What reading a saved file gave. Only `absent` and `loaded` say that it may be written over safely:
/// an `unreadable` one (iPhone restarted and still locked) holds data that a save would erase.
public enum StoredFile<Value: Sendable>: Sendable {
    case absent
    case loaded(Value)
    case unreadable
    /// Read but not understood: a copy was kept beside it.
    case corrupt

    public var value: Value? {
        if case .loaded(let value) = self { value } else { nil }
    }

    public var isAbsent: Bool {
        if case .absent = self { true } else { false }
    }

    public var isUnreadable: Bool {
        if case .unreadable = self { true } else { false }
    }

    public var isCorrupt: Bool {
        if case .corrupt = self { true } else { false }
    }

    public static func read(at url: URL, decode: (Data) throws -> Value) -> StoredFile {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return .absent
        } catch {
            return .unreadable
        }
        do {
            return .loaded(try decode(data))
        } catch {
            keepCorruptCopy(of: url)
            return .corrupt
        }
    }

    /// The file and the copies kept when it was corrupt.
    public static func remove(at url: URL) {
        let manager = FileManager.default
        try? manager.removeItem(at: url)
        for name in corruptCopies(of: url) {
            try? manager.removeItem(at: url.deletingLastPathComponent().appendingPathComponent(name))
        }
    }

    /// Oldest first.
    private static func corruptCopies(of url: URL) -> [String] {
        let prefix = url.deletingPathExtension().lastPathComponent + ".corrupt-"
        let folder = url.deletingLastPathComponent()
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasPrefix(prefix) }
            .sorted()
    }

    /// The 3 newest copies are enough to recover from, and cannot fill the iPhone.
    private static func keepCorruptCopy(of url: URL) {
        let manager = FileManager.default
        let folder = url.deletingLastPathComponent()
        let prefix = url.deletingPathExtension().lastPathComponent + ".corrupt-"
        let copy = folder.appendingPathComponent("\(prefix)\(Int(Date().timeIntervalSince1970)).json")
        try? manager.copyItem(at: url, to: copy)
        for name in corruptCopies(of: url).dropLast(3) {
            try? manager.removeItem(at: folder.appendingPathComponent(name))
        }
    }
}

/// The saved state cannot be read yet: writing would erase it.
public struct UnreadableStateError: Error, Sendable {}

public final class NoopPersistence: Sendable {
    public static let shared = NoopPersistence()

    public let fileURL: URL
    /// Every read and write goes through it, in order: a load sees the saves asked before it.
    private let queue = DispatchQueue(label: "com.youssefaitelourf.noop.persistence", qos: .userInitiated)
    private let blocked = OSAllocatedUnfairLock(initialState: false)

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let baseDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = baseDir
                .appendingPathComponent("Noop", isDirectory: true)
                .appendingPathComponent("state.json", isDirectory: false)
        }
    }

    public func load() -> StoredFile<PersistedNoopState> {
        queue.sync {
            let result = StoredFile.read(at: fileURL) { data in
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                return try decoder.decode(PersistedNoopState.self, from: data)
            }
            blocked.withLock { $0 = result.isUnreadable }
            return result
        }
    }

    /// The saved state, or a new one when there is none to read.
    public func loadState() -> PersistedNoopState {
        load().value ?? PersistedNoopState()
    }

    /// Writes before returning.
    public func saveState(_ state: PersistedNoopState) throws {
        try queue.sync { try write(state) }
    }

    /// Encodes and writes later, off the caller's thread. `flush` waits for it.
    public func enqueueState(_ state: PersistedNoopState) throws {
        guard !blocked.withLock({ $0 }) else { throw UnreadableStateError() }
        queue.async { try? self.write(state) }
    }

    /// Writes off the caller's thread, in order with the other saves, and says whether it worked.
    public func commitState(_ state: PersistedNoopState) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            queue.async { continuation.resume(with: Result { try self.write(state) }) }
        }
    }

    /// Returns once every save asked before is on disk.
    public func flush() {
        queue.sync {}
    }

    private func write(_ state: PersistedNoopState) throws {
        guard !blocked.withLock({ $0 }) else { throw UnreadableStateError() }

        let directory = fileURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(state)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
