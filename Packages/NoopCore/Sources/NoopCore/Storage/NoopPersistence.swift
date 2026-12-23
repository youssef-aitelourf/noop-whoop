import Foundation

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
        realDataSince: Date? = nil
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
    }
}

public final class NoopPersistence: Sendable {
    public static let shared = NoopPersistence()

    public let fileURL: URL
    private let lock = NSLock()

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

    public func loadState() -> PersistedNoopState {
        lock.lock()
        defer { lock.unlock() }

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return PersistedNoopState()
        }

        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(PersistedNoopState.self, from: data)
        } catch {
            // Preserve the unreadable file for recovery instead of silently destroying it on the next persist().
            let backupURL = fileURL
                .deletingLastPathComponent()
                .appendingPathComponent("state.corrupt-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: fileURL, to: backupURL)
            return PersistedNoopState()
        }
    }

    public func saveState(_ state: PersistedNoopState) throws {
        lock.lock()
        defer { lock.unlock() }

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
