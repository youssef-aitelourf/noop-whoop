import AuthenticationServices
import Foundation
import NoopCore
import Observation
import SwiftUI
import UIKit

typealias NoopTab = AppPage

enum CoachSource: Equatable {
    case server
    case ownKey(AiProvider)
    case local
}

// MARK: - Web auth presentation anchor

@MainActor
private final class WebAuthPresentationProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? windows.first ?? ASPresentationAnchor()
    }
}

private enum WhoopAuthError: LocalizedError {
    case missingCredentials
    case missingRefreshToken
    case invalidAuthorizationURL
    case cancelled
    case stateMismatch
    case missingCode
    case providerError(String)

    var errorDescription: String? {
        switch self {
        case .missingCredentials: String(localized: "Renseigne le Client ID et le Client Secret WHOOP dans Réglages.")
        case .missingRefreshToken: String(localized: "Jeton de rafraîchissement WHOOP manquant. Reconnecte-toi.")
        case .invalidAuthorizationURL: String(localized: "URL d'autorisation WHOOP invalide.")
        case .cancelled: String(localized: "Connexion WHOOP annulée.")
        case .stateMismatch: String(localized: "Réponse OAuth invalide (state différent). Réessaie.")
        case .missingCode: String(localized: "Code d'autorisation WHOOP introuvable dans la réponse.")
        case .providerError(let message): String(localized: "WHOOP a refusé la connexion : \(message)")
        }
    }
}

// MARK: - AppState

@Observable
@MainActor
final class AppState {
    // MARK: Navigation & data
    var selectedTab: NoopTab = .home
    /// Raised to open the sleep page on its night, whatever period it was left on.
    private(set) var sleepNightRequest = 0
    var showSettings = false
    /// The coach panel, over the page of `selectedTab`.
    var showCoach = false
    /// The side menu of the home page.
    var showMenu = false
    /// Settings asked for from the coach panel: they open once it is closed.
    @ObservationIgnored var opensSettingsAfterCoach = false
    /// A way to add food that was picked: the screens for it open over any page.
    var foodRequest: FoodAddRequest?
    /// What is typed to the coach and not sent: kept while the panel is closed.
    var coachDraft = ""
    var snapshot: DashboardSnapshot
    /// Where the days of `snapshot` were computed. Nil with the examples, or before any WHOOP day.
    private(set) var daysOrigin: DaysOrigin?
    var selectedDate: String
    var coachMessages: [CoachMessage]

    // MARK: WHOOP 4.0 Bluetooth & coach memory
    var strapStatus: StrapLiveStatus = StrapLiveStatus()
    var discoveredStraps: [DiscoveredStrap] = []
    var coachMemory: [CoachMemoryItem] = []
    var bluetoothDataset: WhoopDataset?
    private(set) var intraday24h: Intraday24hSummary = .empty

    // MARK: Measures & personal log
    private(set) var weights: [WeightEntry] = []
    private(set) var stepsByDay: [String: Int] = [:]
    private(set) var homeCards: [HomeCard] = HomeCard.defaults
    /// The ones the user gave their other width.
    private(set) var resizedCards: Set<HomeCard> = []
    /// Steps a day, chosen by the user.
    private(set) var stepGoal: Int?
    /// The points of the day, saved as they are taken. Written by `AppState+Points`.
    var dayPoints: DayPointHistory = [:]
    /// Moves when a moment passes, so that the card follows while the app stays open.
    var pointClock = Date()
    private(set) var journalEnabled = false
    private(set) var metersByDay: [String: Double] = [:]
    /// Entered by the user. Nil: estimated with the age.
    private(set) var maxHeartRate: Int?
    /// Nil: not answered, counted as seated.
    private(set) var dayActivity: DayActivity?
    /// Applied calibration, added to estimated days only.
    private(set) var energyCorrection: EnergyCorrection?
    private(set) var sessions: [ManualSession] = []
    /// What Apple Health knows, day by day.
    private(set) var phoneDays: [String: PhoneHealthDay] = [:]

    // MARK: Server account
    let nutrition: NutritionStore
    let backup: BackupSync
    let history: CoachHistory
    /// The day scores computed by Vigie. The iPhone's own calculation is the offline fallback.
    let serverDays: ServerDaysStore
    /// What this iPhone computed itself: the `whoop_days` copy sends these, whatever is on screen.
    @ObservationIgnored private var localDays: [DaySummary] = []
    @ObservationIgnored private var localHasWhoopData = false
    @ObservationIgnored private var localComputation: LocalComputation?
    /// The strap upload Vigie's days were last compared with, kept while a request runs.
    @ObservationIgnored private var settledStrapUploadAt: Date?
    /// The account the strap upload and the kept days belong to. Nil: not known yet (its file was unreadable).
    @ObservationIgnored private var serverDaysAccount: NutritionStore.Account??

    // MARK: Transient UI state
    var isSendingCoach: Bool = false
    /// Proposals being saved, and why the last try of one failed.
    var applyingProposals: Set<String> = []
    var proposalFailures: [String: String] = [:]
    @ObservationIgnored var attemptedDeletions: Set<String> = []
    /// The saved state cannot be read yet (locked iPhone): nothing is written or copied until it is.
    private(set) var isStorageBlocked = false
    /// Whose conversation is on screen.
    @ObservationIgnored private var conversationAccount: NutritionStore.Account?
    @ObservationIgnored private var hasReportedHealthWriteFailure = false
    /// The read of two years of Apple Health under way.
    @ObservationIgnored private var longHealthRead: Task<Void, Never>?
    /// Debug samples: never saved, never filed.
    var sampleCoachMessages: [CoachMessage] = []
    var isSyncingWhoop: Bool = false
    var isSyncingHealthKit: Bool = false
    var healthKitError: String?
    var statusMessage: String?
    var errorMessage: String?

    // MARK: Settings
    /// The source chosen: `.phone` (my data) or `.synthetic` (examples). `snapshot.mode` says what WHOOP gives.
    var mode: DataMode
    private(set) var realDataSince: Date?
    /// The day that was today at the last look, to follow it when it changes.
    private var knownToday = LocalDay.today
    var scenario: SyntheticScenario
    var aiProvider: AiProvider
    var aiModel: String
    private(set) var usesOwnAiKey: Bool
    /// Kept with its account, so that it is never shown for another one.
    private var loadedCoachServer: (account: NutritionStore.Account, state: CoachServerState)?
    var whoopClientId: String
    var whoopRedirectUri: String
    var whoopLastSyncedAt: Date?
    private(set) var healthKit: HealthKitSyncPreferences

    // MARK: Cached Keychain values (observable, instant)
    private var cachedAiApiKey: String?
    private var cachedWhoopClientSecret: String?
    private var cachedWhoopTokens: WhoopOAuthTokens?

    // MARK: Private datasets & services
    private var syntheticDataset: WhoopDataset
    private var liveDataset: WhoopDataset?
    private(set) var journalEntries: [String: JournalEntry]
    private var syntheticSeedCounter: UInt64 = 42

    /// All that the strap sends, as received, on its way to the server.
    let rawData: RawDataSync
    let stepCalibration: StepCalibrationStore
    let liveWorkout = LiveWorkoutStore()
    let strapAlarms = StrapAlarmStore()
    private let bleManager: Whoop4BLEManager
    /// The regular reading of the strap stays silent; only the one asked for says it is done.
    private var syncAskedByHand = false
    private var lastBluetoothRefreshAt: Date = .distantPast
    private let whoopClient = WhoopAPIClient()
    private let coachService = NoopCoachService()
    private let healthKitService = HealthKitService()
    private let presentationProvider = WebAuthPresentationProvider()
    private var authSession: ASWebAuthenticationSession?
    private var statusDismissTask: Task<Void, Never>?
    private var errorDismissTask: Task<Void, Never>?
    @ObservationIgnored private var intradayRefreshTask: Task<Void, Never>?

    // MARK: Init

    init() {
        let env = ProcessInfo.processInfo.environment
        let nutrition = NutritionStore()
        self.nutrition = nutrition
        self.backup = BackupSync(nutrition: nutrition)
        self.history = CoachHistory(nutrition: nutrition)
        self.serverDays = ServerDaysStore(nutrition: nutrition)
        let rawData = RawDataSync(nutrition: nutrition)
        self.rawData = rawData
        // Before any upload of this launch: the comparison starts from the last one of the previous.
        settledStrapUploadAt = rawData.lastStrapSentAt
        serverDaysAccount = nutrition.isUnreadable ? nil : .some(nutrition.account)
        self.stepCalibration = StepCalibrationStore()
        self.bleManager = Whoop4BLEManager(journal: rawData.journal)

        // Empty values, replaced by what is saved: `adopt` also runs again after an unreadable start.
        let placeholder = PersistedNoopState()
        self.mode = .phone
        self.scenario = placeholder.scenario
        self.aiProvider = placeholder.aiProvider
        self.aiModel = ""
        self.whoopClientId = ""
        self.whoopRedirectUri = placeholder.whoopRedirectUri
        self.usesOwnAiKey = false
        self.coachMessages = []
        self.healthKit = .default
        self.journalEntries = [:]
        let empty = WhoopDataset.real(strap: nil, account: nil)
        self.syntheticDataset = empty
        self.snapshot = NoopAnalyticsEngine.buildSnapshot(dataset: empty, journal: [:], scenario: placeholder.scenario)
        self.selectedDate = LocalDay.today
        self.conversationAccount = nutrition.account

        adopt(NoopPersistence.shared.load())

        configureBluetoothCallbacks()
        serverDays.onChange = { [weak self] in self?.serverDaysChanged() }
        rawData.onStrapSent = { [weak self] in self?.serverDays.refresh() }
        rawData.start()
        if !showsExamples { serverDays.refresh() }
        configureHealthKitCallbacks()
        backup.source = self
        refreshExampleData()
        // Without the saved conversation, filing it now would file nothing and count as done.
        if !isStorageBlocked { syncCoachHistory() }
        NotificationCenter.default.addObserver(
            forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadIfBlocked() }
        }

        if let tabOverride = env["NOOP_INITIAL_TAB"]?.lowercased() {
            switch tabOverride {
            // The name of the home page before it was one.
            case "vitals": self.selectedTab = .home
            case "coach": self.showCoach = true
            case "settings": self.showSettings = true
            default: self.selectedTab = NoopTab(rawValue: tabOverride) ?? .home
            }
        }
    }

    /// Takes what is saved: the state, the keys of the Keychain and the strap samples.
    private func adopt(_ read: StoredFile<PersistedNoopState>) {
        isStorageBlocked = read.isUnreadable
        let env = ProcessInfo.processInfo.environment
        let persisted = read.value ?? PersistedNoopState()
        let keychain = KeychainStore.shared

        let scenario = persisted.scenario
        let syntheticDataset: WhoopDataset
        let journal = persisted.journal

        if let savedSynthetic = persisted.syntheticDataset {
            syntheticDataset = savedSynthetic
        } else {
            syntheticDataset = SyntheticWhoopGenerator.generate(scenario: scenario, seed: 42).dataset
        }

        let live = persisted.liveDataset
        // Secrets : Keychain d'abord, puis variables d'environnement (dev simulateur).
        let aiKey = Self.nonEmpty(keychain.read(forKey: KeychainStore.Keys.aiApiKey))
            ?? Self.nonEmpty(env["NOOP_AI_API_KEY"])
            ?? Self.nonEmpty(env["OPENROUTER_API_KEY"])
            ?? Self.nonEmpty(env["GEMINI_API_KEY"])
            ?? Self.nonEmpty(env["ANTHROPIC_API_KEY"])
            ?? Self.nonEmpty(env["OPENAI_API_KEY"])
        let clientId = Self.nonEmpty(keychain.read(forKey: KeychainStore.Keys.whoopClientId))
            ?? Self.nonEmpty(env["WHOOP_CLIENT_ID"])
            ?? ""
        let clientSecret = Self.nonEmpty(keychain.read(forKey: KeychainStore.Keys.whoopClientSecret))
            ?? Self.nonEmpty(env["WHOOP_CLIENT_SECRET"])

        var tokens: WhoopOAuthTokens?
        if let raw = keychain.read(forKey: KeychainStore.Keys.whoopTokens),
           let data = raw.data(using: .utf8) {
            tokens = try? Self.decoder.decode(WhoopOAuthTokens.self, from: data)
        }

        let savedWeight = persisted.weights?.last?.kilograms
        let storedBluetooth = Self.loadBluetoothDataset(body: StrapBody(
            profile: nutrition.profile, kilograms: savedWeight, maxHeartRate: persisted.maxHeartRate
        ))
        // Lost or unreadable data never gives way to examples: they would pass for the user's own figures.
        let isLost = read.isUnreadable || read.isCorrupt || (read.isAbsent && backup.holdsAccount)
        let resolvedMode = isLost ? .phone : persisted.mode.choice

        self.mode = resolvedMode
        self.scenario = scenario
        self.aiProvider = persisted.aiProvider
        self.aiModel = Self.nonEmpty(persisted.aiModel) ?? env["NOOP_AI_MODEL"] ?? ""
        self.whoopClientId = clientId
        self.whoopRedirectUri = Self.nonEmpty(persisted.whoopRedirectUri)
            ?? Self.nonEmpty(env["WHOOP_REDIRECT_URI"])
            ?? WhoopAPIClient.defaultRedirectURI
        self.whoopLastSyncedAt = persisted.whoopLastSyncedAt
        self.usesOwnAiKey = persisted.usesOwnAiKey ?? false
        self.coachMessages = persisted.coachMessages
        self.cachedAiApiKey = aiKey
        self.cachedWhoopClientSecret = clientSecret
        self.cachedWhoopTokens = tokens
        self.syntheticDataset = syntheticDataset
        self.liveDataset = live
        self.journalEntries = journal
        self.bluetoothDataset = storedBluetooth
        self.coachMemory = NoopSQLiteStore.shared.loadMemory()
        self.weights = persisted.weights ?? []
        self.stepsByDay = persisted.stepsByDay ?? [:]
        self.stepCalibration.reconcileRestoredTodaySteps(self.stepsByDay[LocalDay.today], forDay: LocalDay.today)
        var initialCards = HomeCard.visible(saved: persisted.homeCards, tiles: persisted.vitalsTiles)
        let movedToPlusKey = "noop.homeCards.liveWorkoutMovedToPlusV1"
        if !UserDefaults.standard.bool(forKey: movedToPlusKey) {
            initialCards.removeAll { $0 == .liveWorkout }
            UserDefaults.standard.set(true, forKey: movedToPlusKey)
        }
        self.homeCards = initialCards
        self.resizedCards = Set((persisted.resizedCards ?? []).compactMap(HomeCard.init))
        self.stepGoal = persisted.stepGoal
        self.dayPoints = (persisted.dayPoints ?? [:]).pruned(today: LocalDay.today)
        self.journalEnabled = persisted.journalEnabled ?? false
        self.metersByDay = persisted.metersByDay ?? [:]
        self.maxHeartRate = persisted.maxHeartRate
        self.dayActivity = persisted.dayActivity.flatMap(DayActivity.init)
        self.energyCorrection = persisted.energyCorrection
        self.sessions = persisted.sessions ?? []
        self.healthKit = persisted.healthKit ?? .default
        self.phoneDays = persisted.phoneDays ?? [:]
        // The strap and account modes of older versions could show examples: their messages are not real data.
        self.realDataSince = persisted.realDataSince ?? (resolvedMode == .synthetic ? nil : Date())
        let activeDataset = resolvedMode == .synthetic
            ? syntheticDataset
            : WhoopDataset.real(strap: storedBluetooth, account: tokens == nil ? nil : live)
        let initial = withServerDays(
            dataset: savedWeight.map(activeDataset.replacingWeight) ?? activeDataset,
            journal: persisted.journalEnabled == true ? journal : [:],
            scenario: scenario,
            showsExamples: resolvedMode == .synthetic
        )
        self.snapshot = initial
        self.selectedDate = resolvedMode == .synthetic ? initial.latestDay.date : LocalDay.today
        self.strapStatus.totalStoredSamples = NoopSQLiteStore.shared.totalSampleCount()
        refreshIntraday24h()

        // The data was lost on this iPhone: the account's copy is restored instead of being written over.
        if isLost, !read.isUnreadable { backup.forgetCopies() }
        if read.isCorrupt { reportCorruptData() }
        if nutrition.wasCorrupt { forgetUnknownConversation() }

        if persisted.syntheticDataset == nil || persisted.realDataSince != realDataSince {
            persist()
        }
        startStrapSleepStateBackfill()
        // A widget added before the next calculation shows the figures already there.
        updateWidgets()
    }

    /// Rows saved before the strap sleep state was decoded get it from raw_history, off the main thread
    /// and in resumable batches (never on the launch path). Naps of those days appear once it is done.
    private func startStrapSleepStateBackfill() {
        Task.detached(priority: .utility) { [weak self] in
            let filled = NoopSQLiteStore.shared.backfillStrapSleepStateIfNeeded()
            guard filled > 0 else { return }
            await MainActor.run { self?.refreshBluetoothDataset() }
        }
    }

    /// Loads again once the data becomes readable. There is only ever one `AppState`, with its Bluetooth manager.
    func reloadIfBlocked() {
        if serverDays.reloadIfUnreadable() { serverDaysChanged() }
        guard isStorageBlocked || nutrition.isUnreadable || backup.isUnreadable else { return }
        if nutrition.isUnreadable {
            nutrition.reload()
            conversationAccount = nutrition.account
            if nutrition.wasCorrupt { forgetUnknownConversation() }
        }
        if backup.isUnreadable { backup.reload() }
        if isStorageBlocked {
            let read = NoopPersistence.shared.load()
            guard !read.isUnreadable else { return }
            stepCalibration.reload()
            adopt(read)
            refreshExampleData()
            syncCoachHistory()
        }
        backup.scheduleSync()
    }

    private func reportCorruptData() {
        showError(String(localized: "Des données de Vigie étaient illisibles sur cet iPhone. Une copie a été gardée."))
    }

    /// The account file was damaged: the conversation on screen may be that account's, so it must not
    /// follow the next one signed in. The history keeps it.
    private func forgetUnknownConversation() {
        // The account was lost with its file: its days and its last strap upload go too.
        forgetStrapUpload()
        serverDaysAccount = .some(nutrition.account)
        serverDays.accountChanged()
        coachMessages = []
        reportCorruptData()
        persist()
    }

    // MARK: Computed

    var showsExamples: Bool { mode == .synthetic }

    /// Strap or account data is on screen.
    var hasWhoopData: Bool { snapshot.mode == .bluetooth || snapshot.mode == .live }

    var selectedDay: DaySummary {
        if let day = snapshot.days.first(where: { $0.date == selectedDate }) { return day }
        return selectableDates.contains(selectedDate)
            ? NoopAnalyticsEngine.emptyDay(date: selectedDate, journal: journalEnabled ? journalEntries : [:])
            : snapshot.latestDay
    }

    /// Any day, with or without data.
    func daySummary(on date: String) -> DaySummary {
        if date == selectedDay.date { return selectedDay }
        return snapshot.days.first { $0.date == date }
            ?? NoopAnalyticsEngine.emptyDay(date: date, journal: journalEnabled ? journalEntries : [:])
    }

    /// The coach needs measurements: on a day without any, it talks about the latest one,
    /// but never silently drops today when the iPhone already has steps, meals, sessions, or today is selected.
    var coachDay: DaySummary {
        if let day = snapshot.days.first(where: { $0.date == selectedDate }) { return day }
        if !showsExamples {
            let hasPhoneData = phoneDay(on: selectedDate) != nil
                || stepsByDay[selectedDate] != nil
                || sessions.contains { $0.date == selectedDate }
                || !(nutrition.days[selectedDate]?.entries.isEmpty ?? true)
            if !hasWhoopData || hasPhoneData || selectedDate == LocalDay.today {
                return selectedDay
            }
        }
        return snapshot.latestDay
    }

    private var selectableDates: [String] {
        DaySelection.available(dataDays: openableDays, today: LocalDay.today)
    }

    /// With my data, the last 30 days can be opened whatever they hold.
    private var openableDays: [String] {
        let dataDays = snapshot.days.map(\.date)
        return showsExamples ? dataDays : DaySelection.lastDays(30, today: LocalDay.today, adding: dataDays)
    }

    var aiHasKey: Bool { cachedAiApiKey != nil }

    var aiDetectedProvider: AiProvider? {
        NoopCoachService.detectProvider(apiKey: cachedAiApiKey, preferred: aiProvider)
    }

    var aiKeyPreview: String? {
        NoopCoachService.maskedKeyPreview(cachedAiApiKey)
    }

    /// The account's server answers, unless the user prefers their own key. Also true once the session has
    /// ended: a key saved earlier must not send the measurements to another service without being asked.
    var coachUsesServer: Bool { !usesOwnAiKey && nutrition.isConnected }

    /// What the server said about the coach, nil until asked.
    var coachServer: CoachServerState? {
        loadedCoachServer.flatMap { $0.account == nutrition.account ? $0.state : nil }
    }

    /// Who answers the next message.
    var coachSource: CoachSource {
        if coachUsesServer {
            return nutrition.needsPassword || coachServer?.available == false ? .local : .server
        }
        return aiDetectedProvider.map(CoachSource.ownKey) ?? .local
    }

    var coachServerModelName: String? {
        coachServer.map { CoachModel.readableName($0.model, in: $0.models) }
    }

    var whoopHasClientSecret: Bool { cachedWhoopClientSecret != nil }

    var whoopConnected: Bool { cachedWhoopTokens != nil }

    var bluetoothHasData: Bool { strapStatus.totalStoredSamples > 0 }

    var telemetryContext: CoachTelemetryContext {
        let date = coachDay.date
        return CoachTelemetryBuilder.build(
            snapshot: snapshot, selectedDate: date, athleteMemory: coachMemory, phone: phoneDay(on: date)
        )
    }

    var telemetryJSON: String {
        CoachTelemetryBuilder.prettyJSON(telemetryContext)
    }

    // MARK: Selection & mode

    func selectDate(_ date: String) {
        guard selectableDates.contains(date) else { return }
        selectedDate = date
    }

    /// The sleep page, on the night (and naps) of `date`.
    func openSleepNight(on date: String) {
        selectDate(date)
        sleepNightRequest += 1
        selectedTab = .sleep
    }

    private var selectedDayIndex: Int? {
        selectableDates.firstIndex(of: selectedDay.date)
    }

    var canGoToPreviousDay: Bool { (selectedDayIndex ?? 0) > 0 }

    var canGoToNextDay: Bool {
        selectedDayIndex.map { $0 < selectableDates.count - 1 } ?? false
    }

    func goToPreviousDay() {
        guard canGoToPreviousDay, let index = selectedDayIndex else { return }
        selectedDate = selectableDates[index - 1]
    }

    func goToNextDay() {
        guard canGoToNextDay, let index = selectedDayIndex else { return }
        selectedDate = selectableDates[index + 1]
    }

    /// Back on the latest day, which the selection then follows again.
    func goToToday() {
        guard let latest = selectableDates.last else { return }
        selectedDate = latest
    }

    /// Called when the app comes back on screen, possibly on a new day.
    func refreshIfStale() {
        reloadIfBlocked()
        if !showsExamples { refreshBluetoothDataset() }
        refreshIntraday24h()
        refreshExampleData()
        if !showsExamples { serverDays.refresh() }
    }

    /// Recomputes the rolling 24-hour intraday summary off the main actor from SQLite BLE samples.
    func refreshIntraday24h() {
        intradayRefreshTask?.cancel()
        let maxHR = MaxHeartRate.value(for: strapBody, on: LocalDay.today)
        let now = Date()
        let endUnix = Int64(now.timeIntervalSince1970)
        let startUnix = endUnix - Intraday24hSummary.windowDurationSeconds
        intradayRefreshTask = Task { [weak self] in
            let summary = await Task.detached(priority: .userInitiated) {
                let samples = NoopSQLiteStore.shared.fetchSamples(from: startUnix, to: endUnix)
                return Intraday24hSummary.build(from: samples, maxHeartRate: maxHR, now: now)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.intraday24h = summary
        }
    }

    /// Example data is generated once and saved. Regenerate it when its last day is over; the journal is kept.
    private func refreshExampleData() {
        guard snapshot.mode == .synthetic,
              SyntheticWhoopGenerator.isStale(latestDay: snapshot.latestDay.date)
        else { return }
        syntheticDataset = SyntheticWhoopGenerator.generate(scenario: scenario, seed: 42).dataset
        rebuildSnapshot()
        persist()
    }

    // MARK: Measures

    func phoneDay(on date: String) -> PhoneHealthDay? {
        showsExamples ? nil : phoneDays[date]
    }

    func tileValue(_ tile: VitalsTile, on date: String) -> Double? {
        switch tile {
        case .steps:
            return stepsByDay[date].map(Double.init)
        case .weight:
            return WeightLog.value(on: date, in: weights)
                ?? (showsExamples ? snapshot.bodyMeasurement.weightKilogram : nil)
        case .calories:
            // Without a profile, the example or the strap's own figure.
            return energyBurned(on: date)?.total ?? sensorValue(tile, on: date)
        default:
            return sensorValue(tile, on: date)
        }
    }

    private func whoopDay(on date: String) -> DaySummary? {
        snapshot.days.first { $0.date == date }
    }

    private func sensorReading(_ tile: VitalsTile, on date: String) -> (value: Double, fromHealth: Bool)? {
        VitalsSources.reading(tile, day: whoopDay(on: date), phone: phoneDay(on: date))
    }

    private func sensorValue(_ tile: VitalsTile, on date: String) -> Double? {
        sensorReading(tile, on: date)?.value
    }

    private var whoopSource: VitalsValueSource {
        switch snapshot.mode {
        case .bluetooth: .strap
        case .live: .whoopAccount
        case .synthetic, .phone: .example
        }
    }

    func tileSource(_ tile: VitalsTile, on date: String) -> VitalsValueSource? {
        guard tileValue(tile, on: date) != nil else { return nil }
        switch tile {
        case .steps:
            return stepSource(on: date) == .strap ? .strap : .appleHealth
        case .weight:
            return WeightLog.value(on: date, in: weights) == nil ? .example : .entered
        case .calories:
            return energyBurned(on: date)?.isEstimated == true ? .estimated : whoopSource
        default:
            return sensorReading(tile, on: date)?.fromHealth == true ? .appleHealth : whoopSource
        }
    }

    func stepSource(on date: String) -> StepSource {
        stepCalibration.stepSource(on: date, hasStoredSteps: (stepsByDay[date] ?? 0) > 0)
    }

    /// "VFC (SDNN)" when the value of the day comes from Apple Health.
    func hrvTitle(on date: String) -> String {
        VitalsValueSource.hrvTitle(tileSource(.hrv, on: date))
    }

    private func healthReason(_ reads: Bool) -> MissingReason {
        healthKit.isEnabled && reads ? .notInHealth : .healthOff
    }

    func missingReason(_ tile: VitalsTile, on date: String) -> MissingReason? {
        guard tileValue(tile, on: date) == nil else { return nil }
        switch tile {
        case .steps: return healthReason(healthKit.syncSteps)
        case .weight: return healthReason(healthKit.syncWeight)
        // Calories are computed by Noop: Apple Health has no say in them.
        case .calories: return .notCalculated
        case .skinTemp, .hrv, .rhr, .spo2, .respiratory:
            let day = whoopDay(on: date)
            let isPending = day?.recovery?.scoreState == .pendingScore || day?.sleep?.scoreState == .pendingScore
            if tile == .hrv, day?.recovery?.score != nil { return .notMeasured }
            if (tile == .skinTemp || tile == .respiratory || tile == .spo2), snapshot.mode == .bluetooth {
                if isPending { return .notCalculated }
                if hasWhoopData || day?.sleep?.score != nil || day?.recovery?.score != nil {
                    return .notMeasured
                }
            }
            return showsExamples || isPending ? .notCalculated : healthReason(healthKit.readsVitals)
        }
    }

    func missingReason(_ metric: VitalsMetric, on date: String) -> MissingReason? {
        let day = whoopDay(on: date)
        if let day, case .value = VitalsReader.reading(metric, in: day) { return nil }
        switch metric {
        case .recovery, .strain:
            return showsExamples || hasWhoopData ? .notCalculated : .needsStrap
        case .sleep:
            // Without a score, the time slept is still a value.
            if asleepMinutes(on: date) != nil { return nil }
            return showsExamples || day?.sleep != nil ? .notCalculated : healthReason(healthKit.readsVitals)
        }
    }

    func hasDailyTarget(on date: String) -> Bool {
        whoopDay(on: date)?.recovery?.score != nil
    }

    /// WHOOP first, then Apple Health.
    func asleepMinutes(on date: String) -> Double? {
        if let day = whoopDay(on: date), day.sleep != nil, day.sleepDurationMilli > 0 {
            return Double(day.sleepDurationMilli) / 60_000
        }
        return phoneDay(on: date)?.asleepMinutes
    }

    func usualRange(_ tile: VitalsTile, ending date: String) -> ClosedRange<Double>? {
        let before = TrendSeries.points(ending: date, count: 31) { _ in nil }.dropLast().map(\.date)
        let values: [Double]
        switch tile {
        case .steps, .weight:
            values = before.compactMap { day in
                tile == .steps ? stepsByDay[day].map(Double.init) : weights.first { $0.date == day }?.kilograms
            }
        case .calories:
            let source = tileSource(tile, on: date)
            values = before.filter { tileSource(tile, on: $0) == source }.compactMap { tileValue(tile, on: $0) }
        case .skinTemp, .hrv, .rhr, .spo2, .respiratory:
            values = Array(sensorSeries(tile, dates: before, shown: date, singleSource: true).values)
        }
        return VitalsSources.usualRange(values)
    }

    func sensorSeries(
        _ tile: VitalsTile, dates: [String], shown: String, singleSource: Bool = false
    ) -> [String: Double] {
        VitalsSources.series(
            tile, dates: dates, shown: shown, days: daysByDate,
            phone: showsExamples ? [:] : phoneDays, singleSource: singleSource
        )
    }

    /// Example data never counts as a measurement. Nil when nothing real is known.
    func energyBurned(on date: String, now: Date = Date()) -> EnergyBurned? {
        energyBurned(on: date, day: whoopDay(on: date), sessions: sessions(on: date), now: now)
    }

    /// The same with the day and its sessions already looked up.
    func energyBurned(on date: String, day: DaySummary?, sessions: [ManualSession], now: Date) -> EnergyBurned? {
        EnergyExpenditure.resolve(
            whoop: measuredEnergy(day),
            estimated: estimatedEnergy(
                on: date, sessions: sessions, now: now, correction: energyCorrection?.kilocaloriesPerDay ?? 0
            )
        )
    }

    /// Pull-to-refresh across the pages: Nutrition, Energy, Steps, and Coach.
    /// A screen that loads its own day or steps says so: one request each.
    func refreshAll(loadsDay: Bool = true, readsSteps: Bool = true) async {
        refreshIfStale()
        if readsSteps, StepCounter.isAuthorized, let week = try? await StepCounter.lastWeek() {
            mergeSteps(week.steps, meters: week.meters)
        }
        if healthKit.isEnabled {
            await syncHealthKit(silent: true)
        }
        if nutrition.isConnected, !nutrition.needsPassword {
            await nutrition.refreshAccountState()
            if loadsDay { try? await nutrition.loadDay(nutrition.selectedDate) }
        }
        syncCoachHistory()
        backup.scheduleSync(after: .seconds(1))
    }

    /// The weight of the day, or the first one entered for the days before.
    func weightForEnergy(on date: String) -> Double? {
        WeightLog.value(on: date, in: weights) ?? weights.first?.kilograms
    }

    private func measuredEnergy(_ day: DaySummary?) -> EnergyBurned? {
        guard !showsExamples, let day else { return nil }
        return EnergyExpenditure.measured(
            cycleKilojoules: day.cycle?.score?.kilojoules ?? 0,
            workoutKilojoules: day.workouts.compactMap { $0.score?.kilojoules }
        )
    }

    /// The calibration compares with estimates that have no correction, or it would correct itself.
    /// Also for the days the strap measured. A day whose steps are missing is left out: its walking
    /// would end up in the correction. Someone who never shares their steps keeps every day.
    func uncorrectedEstimate(on date: String) -> EnergyCalibration.DayEstimate? {
        guard stepsByDay.isEmpty || stepsByDay[date] != nil,
              let energy = estimatedEnergy(on: date, sessions: sessions(on: date), now: Date(), correction: 0),
              case .estimated(let resting, _, _, _) = energy
        else { return nil }
        return EnergyCalibration.DayEstimate(total: energy.total, resting: resting)
    }

    private func estimatedEnergy(
        on date: String, sessions: [ManualSession], now: Date, correction: Double
    ) -> EnergyBurned? {
        guard let profile = nutrition.profile, date <= LocalDay.today,
              let kilograms = weightForEnergy(on: date)
        else { return nil }
        return EnergyExpenditure.estimated(
            profile: profile, kilograms: kilograms, date: date, now: now,
            steps: stepsByDay[date] ?? 0, meters: metersByDay[date], sessions: sessions,
            activity: dayActivity ?? .seated, correction: correction
        )
    }

    func sessions(on date: String) -> [ManualSession] {
        sessions.filter { $0.date == date }
    }

    func saveSession(_ session: ManualSession) {
        sessions = (sessions.filter { $0.id != session.id } + [session]).sorted { $0.start < $1.start }
        persist()
        showStatus(String(localized: "Séance enregistrée"))
        // The copy imported for the same effort must not stay counted until the next refresh.
        if healthKit.isEnabled { Task { await syncHealthKit(silent: true) } }
    }

    func deleteSession(id: UUID) {
        healthKit.markWorkoutRemoved(id)
        sessions.removeAll { $0.id == id }
        persist()
    }

    func trend(for metric: VitalsMetric, days: Int, ending: String? = nil) -> [TrendPoint] {
        let byDate = daysByDate
        return TrendSeries.points(ending: ending ?? selectedDay.date, count: days) { date in
            guard let day = byDate[date], case .value(let value) = VitalsReader.reading(metric, in: day) else { return nil }
            return value
        }
    }

    /// Weight only has points on the days it was entered.
    func trend(for tile: VitalsTile, days: Int, ending: String? = nil) -> [TrendPoint] {
        let end = ending ?? selectedDay.date
        let dates = TrendSeries.points(ending: end, count: days) { _ in nil }.map(\.date)
        let sensor = sensorSeries(tile, dates: dates, shown: end)
        return TrendSeries.points(ending: end, count: days) { date in
            switch tile {
            case .steps: self.stepsByDay[date].map(Double.init)
            case .weight: self.weights.first { $0.date == date }?.kilograms
            case .calories: self.tileValue(.calories, on: date)
            default: sensor[date]
            }
        }
    }

    var daysByDate: [String: DaySummary] {
        Dictionary(snapshot.days.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
    }

    func setCard(_ card: HomeCard, visible: Bool) {
        if !visible {
            homeCards.removeAll { $0 == card }
        } else if !homeCards.contains(card) {
            homeCards.append(card)
        }
        persist()
    }

    func moveCard(from source: IndexSet, to destination: Int) {
        homeCards.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    func moveCard(_ card: HomeCard, by offset: Int) {
        homeCards = HomeCard.moved(card, by: offset, in: homeCards)
        persist()
    }

    /// Between half a row and a whole one.
    func resizeCard(_ card: HomeCard) {
        resizedCards.formSymmetricDifference([card])
        persist()
    }

    /// Adds the missing cards after the ones already there.
    func showAllCards() {
        homeCards += HomeCard.allCases.filter { !homeCards.contains($0) }
        persist()
    }

    func removeAllCards() {
        homeCards = []
        persist()
    }

    func resetCards() {
        homeCards = HomeCard.defaults
        resizedCards = []
        persist()
    }

    /// Sorted, so that the same choice is always written the same way.
    private var savedResizedCards: [String] { resizedCards.map(\.rawValue).sorted() }

    /// The data cards as versions without a composable home read them.
    private var savedTiles: [String] { homeCards.compactMap(\.tile).map(\.rawValue) }

    // MARK: Personal log

    /// The only entry point for saving a weight; the coach will reuse it.
    func saveWeight(_ kilograms: Double, on date: String) {
        guard WeightLog.validRange.contains(kilograms) else { return }
        weights = WeightLog.upserting(WeightEntry(date: date, kilograms: kilograms), into: weights)
        healthKit.markWeightKept(on: date)
        applyWeightChange()
        showStatus(String(localized: "Poids enregistré"))
        if healthKit.isEnabled, healthKit.syncWeight {
            writeToHealth { try await $0.saveWeight(kilograms, on: date) }
        }
    }

    /// Weigh-ins read from a file, saved at once. Apple Health is not given old weigh-ins.
    func addWeights(_ entries: [WeightEntry]) {
        let added = WeightLog.additions(entries, to: weights)
        guard !added.isEmpty else { return }
        insert(added)
        showStatus(String(localized: "\(added.count) pesées ajoutées"))
    }

    /// Weigh-ins added to the account elsewhere. Silent, and Apple Health is not given them.
    func mergeAccountWeights(_ account: [WeightEntry]) {
        let added = WeightLog.accountAdditions(account, to: weights, removed: healthKit.removedWeightDays ?? [])
        // Nothing new writes nothing, so a copy to the server does not call for another one.
        if !added.isEmpty { insert(added) }
    }

    /// Days that have no weigh-in yet, saved at once.
    private func insert(_ added: [WeightEntry]) {
        weights = (weights + added).sorted { $0.date < $1.date }
        for entry in added { healthKit.markWeightKept(on: entry.date) }
        applyWeightChange()
    }

    func deleteWeight(on date: String) {
        weights.removeAll { $0.date == date }
        healthKit.markWeightRemoved(on: date)
        applyWeightChange()
        if healthKit.isEnabled, healthKit.syncWeight {
            writeToHealth { try await $0.deleteWeight(on: date) }
        }
    }

    var strapBody: StrapBody {
        StrapBody(profile: nutrition.profile, kilograms: weights.last?.kilograms, maxHeartRate: maxHeartRate)
    }

    /// Nil goes back to the usual steps.
    func setStepGoal(_ steps: Int?) {
        stepGoal = steps
        refreshTodayStepGoalPoints()
        persist()
    }

    /// Nil goes back to the estimate.
    func setMaxHeartRate(_ beats: Int?) {
        if let beats, !MaxHeartRate.validRange.contains(beats) { return }
        maxHeartRate = beats
        rebuildWithNewBody()
        persist()
    }

    /// True when an applied calibration was removed: it was computed with the other answer.
    @discardableResult
    func setDayActivity(_ activity: DayActivity) -> Bool {
        let removes = activity != (dayActivity ?? .seated) && energyCorrection != nil
        if removes { energyCorrection = nil }
        dayActivity = activity
        persist()
        return removes
    }

    func applyCalibration(_ kilocaloriesPerDay: Double) {
        energyCorrection = EnergyCorrection(kilocaloriesPerDay: kilocaloriesPerDay, appliedOn: LocalDay.today)
        persist()
        showStatus(String(localized: "Correction appliquée"))
    }

    /// The correction was computed with the age, height and sex of before. True when there was one.
    func dropCalibration() -> Bool {
        guard energyCorrection != nil else { return false }
        energyCorrection = nil
        persist()
        return true
    }

    func removeCalibration() {
        _ = dropCalibration()
        showStatus(String(localized: "Correction retirée"))
    }

    /// The strap's zones and calories depend on the age, height, sex, weight and maximum heart rate.
    func profileChanged() {
        if !showsExamples, bluetoothDataset != nil { refreshBluetoothDataset() }
    }

    private func applyWeightChange() {
        rebuildWithNewBody()
        persist()
    }

    private func rebuildWithNewBody() {
        // Reading the strap samples back is slow; only their scores depend on the body.
        if !showsExamples, bluetoothDataset != nil { refreshBluetoothDataset() } else { rebuildSnapshot() }
    }

    func mergeSteps(_ steps: [String: Int], meters: [String: Double] = [:]) {
        let today = LocalDay.today
        var mergedSteps = HealthKitSyncLogic.mergeSteps(local: stepsByDay, imported: steps)
        let mergedMeters = HealthKitSyncLogic.mergeMeters(local: metersByDay, imported: meters)
        if let todayPhoneSteps = steps[today] {
            stepCalibration.notePedometerTodaySteps(todayPhoneSteps, forDay: today)
        }
        let todayMerged = stepCalibration.resolvedTodaySteps(fallbackStored: mergedSteps[today])
        if todayMerged.total > 0 {
            mergedSteps[today] = todayMerged.total
        }
        if mergedSteps != stepsByDay || mergedMeters != metersByDay {
            stepsByDay = mergedSteps
            metersByDay = mergedMeters
            persist()
        }
        if stepCalibration.hasTodayStrapSteps {
            stepCalibration.scheduleTodayMergeRefresh()
        }
    }

    private func applyMergedTodaySteps(dayKey: String, merged: MergedDaySteps) {
        guard dayKey == LocalDay.today, merged.total > 0 else { return }
        if liveWorkout.isActive {
            liveWorkout.updateTodaySteps(mergedTotal: merged.total, strapTotal: stepCalibration.todayStrapSteps)
        }
        guard stepsByDay[dayKey] != merged.total else { return }
        stepsByDay[dayKey] = merged.total
        persist()
    }

    // MARK: - Live workout

    func startLiveWorkout(_ sport: LiveWorkoutSport) {
        let today = LocalDay.today
        let resolvedMaxHR: Double = {
            if let explicit = maxHeartRate, explicit > 0 { return Double(explicit) }
            if let profile = nutrition.profile,
               let age = EnergyExpenditure.age(birthDate: profile.birthDate, on: today) {
                return max(140, 208.0 - 0.7 * Double(age))
            }
            return 190
        }()
        let resolvedRestingHR: Double = {
            if let todayRHR = tileValue(.rhr, on: today), todayRHR >= 35, todayRHR <= 110 {
                return todayRHR
            }
            if let recent = trend(for: .rhr, days: 7, ending: today).compactMap(\.value).last,
               recent >= 35, recent <= 110 {
                return recent
            }
            return 60
        }()
        let todaySteps = max(stepsByDay[today] ?? 0, stepCalibration.mergedToday.total)
        liveWorkout.start(
            sport: sport,
            userMaxHR: resolvedMaxHR,
            userRestingHR: resolvedRestingHR,
            todayMergedSteps: todaySteps,
            todayStrapSteps: stepCalibration.todayStrapSteps,
            initialLiveHR: strapStatus.liveHeartRate
        )
        bleManager.recordCalibrationNote("live-workout-start", fields: ["sportId": String(sport.rawValue)])
    }

    func finishLiveWorkout() async {
        guard let active = liveWorkout.session else { return }
        let endedAt = Date()
        stepCalibration.flushDayCounter()
        let phoneWindowSteps = await StepCounter.steps(from: active.startedAt, to: endedAt)
        let today = LocalDay.today
        let latestMerged = max(stepsByDay[today] ?? 0, stepCalibration.mergedToday.total)
        liveWorkout.updateTodaySteps(mergedTotal: latestMerged, strapTotal: stepCalibration.todayStrapSteps)
        guard let manual = liveWorkout.finish(phoneWindowSteps: phoneWindowSteps, at: endedAt) else { return }
        bleManager.recordCalibrationNote(
            "live-workout-end",
            fields: [
                "sportId": String(manual.sportId),
                "minutes": String(manual.minutes),
                "steps": String(manual.steps),
            ]
        )
        saveSession(manual)
    }

    func cancelLiveWorkout() {
        liveWorkout.cancel()
        showStatus(String(localized: "Activité annulée"))
    }

    func backdateLiveWorkoutStart(to newStart: Date) async {
        guard let active = liveWorkout.session, newStart < active.startedAt else { return }
        let fromUnix = Int64(newStart.timeIntervalSince1970)
        let toUnix = Int64(active.startedAt.timeIntervalSince1970)
        let historical = (try? NoopSQLiteStore.shared.fetchSamples(from: fromUnix, to: toUnix)) ?? []
        let phoneSteps = await StepCounter.steps(from: newStart, to: Date())
        liveWorkout.backdateStart(to: newStart, historicalSamples: historical, phoneWindowSteps: phoneSteps)
        showStatus(String(localized: "Heure de début mise à jour"))
    }

    @discardableResult
    func testLiveWorkoutBuzz() -> Bool {
        let ok = bleManager.buzzStrap(loops: 2)
        if ok {
            showStatus(String(localized: "Vibration envoyée au WHOOP"))
        } else {
            showError(String(localized: "Bracelet non connecté"))
        }
        return ok
    }

    // MARK: - WHOOP 4.0 firmware alarms

    var isStrapOnline: Bool { strapStatus.state.isOnline }

    func saveStrapAlarm(_ alarm: StrapAlarm) {
        strapAlarms.save(alarm, strapConnected: isStrapOnline)
    }

    func toggleStrapAlarm(id: UUID) {
        strapAlarms.toggle(id: id, strapConnected: isStrapOnline)
    }

    func deleteStrapAlarm(id: UUID) {
        strapAlarms.delete(id: id, strapConnected: isStrapOnline)
    }

    func syncStrapAlarms(force: Bool = false) {
        strapAlarms.syncToStrap(strapConnected: isStrapOnline, force: force)
    }

    @discardableResult
    func stopStrapVibration() -> Bool {
        let ok = bleManager.stopHaptics()
        if ok {
            showStatus(String(localized: "Vibration arrêtée"))
        } else {
            showError(String(localized: "Bracelet non connecté"))
        }
        return ok
    }

    func startStepCalibration() {
        stepCalibration.startCalibration()
    }

    func finishStepCalibration() async {
        _ = await stepCalibration.finishCalibration()
    }

    func applyStepThreshold(_ thresholdG: Double) {
        stepCalibration.applyThreshold(thresholdG)
        let formatted = thresholdG.appFormatted(decimals: 3)
        showStatus(String(localized: "Seuil \(formatted)\u{00A0}g appliqué"))
    }

    // MARK: Apple Health (HealthKit)

    private func configureHealthKitCallbacks() {
        nutrition.onEntrySaved = { [weak self] entry in
            guard let self, self.healthKit.isEnabled, self.healthKit.syncNutrition else { return }
            self.writeToHealth { try await $0.saveNutritionEntry(entry) }
        }
        nutrition.onEntryDeleted = { [weak self] id in
            guard let self, self.healthKit.isEnabled, self.healthKit.syncNutrition else { return }
            self.writeToHealth { try await $0.deleteNutritionEntry(id: id) }
        }
    }

    /// Says once per launch that Apple Health did not take a change. A refused access is the user's choice.
    private func writeToHealth(_ write: @escaping @Sendable (HealthKitService) async throws -> Void) {
        let service = healthKitService
        Task {
            do {
                try await write(service)
            } catch HealthKitError.authorizationDenied {
            } catch {
                guard !hasReportedHealthWriteFailure else { return }
                hasReportedHealthWriteFailure = true
                showError(String(localized: "Apple Santé n'a pas pris ta dernière modification. Elle reste dans Vigie."))
            }
        }
    }

    func enableHealthKit() async {
        guard !isSyncingHealthKit else { return }
        isSyncingHealthKit = true
        healthKitError = nil
        defer { isSyncingHealthKit = false }

        do {
            try await healthKitService.requestAuthorization(preferences: healthKit)
            healthKit.isEnabled = true
            persist()
            await performHealthKitSync(silent: false)
        } catch {
            healthKitError = error.localizedDescription
        }
    }

    func disableHealthKit() {
        healthKit.isEnabled = false
        healthKit.forgetLongRead()
        phoneDays = [:]
        healthKitError = nil
        persist()
        showStatus(String(localized: "Apple Santé désactivé"))
    }

    func updateHealthKitPreference(_ update: (inout HealthKitSyncPreferences) -> Void) {
        update(&healthKit)
        healthKit.forgetUnreadKinds()
        persist()
        if healthKit.isEnabled {
            Task {
                try? await healthKitService.requestAuthorization(preferences: healthKit)
                await syncHealthKit(silent: true)
            }
        }
    }

    func syncHealthKit(silent: Bool = false) async {
        guard healthKit.isEnabled, !isSyncingHealthKit else { return }
        isSyncingHealthKit = true
        healthKitError = nil
        defer { isSyncingHealthKit = false }
        await performHealthKitSync(silent: silent)
    }

    private func performHealthKitSync(silent: Bool) async {
        do {
            // Types added by an update are asked for once.
            try await healthKitService.requestNewAuthorization(preferences: healthKit)
            let imported = try await healthKitService.fetchRecentData(
                days: HealthRecords.recentDays, preferences: healthKit
            )
            let today = LocalDay.today
            if healthKit.readKinds.contains(.steps), let hkToday = imported.steps[today] {
                stepCalibration.noteHealthKitTodaySteps(hkToday, forDay: today)
            }
            var merged = healthRecords.merging(
                imported, kinds: healthKit.readKinds, removedWeightDays: healthKit.removedWeightDays ?? [],
                removedWorkouts: healthKit.removedWorkouts ?? [], today: today, isLongRead: false
            )
            let todayMerged = stepCalibration.resolvedTodaySteps(fallbackStored: merged.steps[today])
            if todayMerged.total > 0 {
                merged.steps[today] = todayMerged.total
            }
            let changed = merged != healthRecords
            let weightsChanged = merged.weights != weights
            adopt(merged)
            if stepCalibration.hasTodayStrapSteps {
                stepCalibration.scheduleTodayMergeRefresh()
            }

            healthKit.lastSyncedAt = Date()
            if weightsChanged {
                rebuildWithNewBody()
            }
            if changed || !silent {
                persist()
            }
            if !silent {
                showStatus(String(localized: "Apple Santé synchronisé"))
            }
            readHealthHistoryIfNeeded()
        } catch {
            let message = error.localizedDescription
            healthKitError = message
            if !silent {
                showError(message)
            }
        }
    }

    private var healthRecords: HealthRecords {
        HealthRecords(
            steps: stepsByDay, meters: metersByDay, weights: weights, sessions: sessions, phoneDays: phoneDays
        )
    }

    /// Only what differs is written, so that unchanged data redraws nothing.
    private func adopt(_ records: HealthRecords) {
        if records.steps != stepsByDay { stepsByDay = records.steps }
        if records.meters != metersByDay { metersByDay = records.meters }
        if records.weights != weights { weights = records.weights }
        if records.sessions != sessions { sessions = records.sessions }
        if records.phoneDays != phoneDays { phoneDays = records.phoneDays }
    }

    /// Apart from the sync, so that no screen waits for it.
    private func readHealthHistoryIfNeeded() {
        guard longHealthRead == nil, !isStorageBlocked, !healthKit.pendingLongRead.isEmpty else { return }
        longHealthRead = Task {
            await readHealthHistory()
            longHealthRead = nil
        }
    }

    /// Two years, once for each kind. A failure says nothing and is tried again at the next sync.
    private func readHealthHistory() async {
        let kinds = healthKit.pendingLongRead
        guard let imported = try? await healthKitService.fetchRecentData(
            days: HealthRecords.keptDays, preferences: healthKit.restricted(to: kinds)
        ) else { return }
        while healthKit.isEnabled {
            let wanted = kinds.intersection(healthKit.readKinds)
            let before = healthRecords
            let removedWeightDays = healthKit.removedWeightDays ?? []
            let removedWorkouts = healthKit.removedWorkouts ?? []
            let today = LocalDay.today
            let merged = await Task.detached {
                before.merging(
                    imported, kinds: wanted, removedWeightDays: removedWeightDays,
                    removedWorkouts: removedWorkouts, today: today, isLongRead: true
                )
            }.value
            // Changed meanwhile: merged again with what is there now.
            guard before == healthRecords, wanted == kinds.intersection(healthKit.readKinds) else { continue }

            // Only the latest weigh-in scores the strap: older ones must not start that work again.
            let latestWeightChanged = merged.weights.last != weights.last
            adopt(merged)
            if latestWeightChanged { rebuildWithNewBody() }
            let read = wanted.subtracting(imported.incompleteKinds)
            healthKit.markLongRead(read)
            // Marked in the same file as the data: not kept when that file could not be written.
            if await !persistAndWait() { healthKit.forgetLongRead(read) }
            return
        }
    }

    func setJournalEnabled(_ enabled: Bool) {
        journalEnabled = enabled
        rebuildSnapshot()
        persist()
    }

    func switchScenario(_ scenario: SyntheticScenario, regenerate: Bool = false) {
        guard regenerate || scenario != self.scenario else { return }
        self.scenario = scenario
        if regenerate {
            syntheticSeedCounter &+= 1
        }
        let seed: UInt64 = regenerate ? (syntheticSeedCounter ^ UInt64(Date().timeIntervalSince1970)) : 42
        let generated = SyntheticWhoopGenerator.generate(scenario: scenario, seed: seed)
        syntheticDataset = generated.dataset
        mode = .synthetic
        rebuildSnapshot()
        persist()
        showStatus(String(localized: "Scénario « \(scenario.title) » généré"))
    }

    func setDataMode(_ mode: DataMode) {
        if mode.choice == .synthetic {
            self.mode = .synthetic
            rebuildSnapshot()
            refreshExampleData()
        } else {
            useMyData()
            refreshBluetoothDataset()
            connectPhoneSources()
            // The examples never ask Vigie: my data does, at once.
            serverDays.refresh()
        }
        persist()
    }

    private func useMyData() {
        guard mode != .phone else { return }
        mode = .phone
        realDataSince = Date()
    }

    /// My data works without any of these: each one only adds to it.
    private func connectPhoneSources() {
        if healthKit.isEnabled {
            Task { await syncHealthKit(silent: true) }
        } else if HealthKitService.isAvailable {
            Task { await enableHealthKit() }
        }
        if whoopConnected, liveDataset == nil, bluetoothDataset == nil {
            Task { await syncWhoop() }
        }
    }

    // MARK: Journal

    func saveJournal(date: String, habits: [HabitKey: Bool], notes: String) {
        let entry = JournalEntry(
            date: date,
            habits: habits,
            notes: notes,
            updatedAt: Self.isoFormatter.string(from: Date())
        )
        journalEntries[date] = entry
        rebuildSnapshot()
        persist()
        showStatus(String(localized: "Journal enregistré"))
    }

    // MARK: Coach

    func sendCoachMessage(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSendingCoach else { return }

        // What was said about the examples is not sent along with my data.
        let priorHistory = coachMessages.filter { showsExamples || $0.timestamp >= realDataSince ?? .distantPast }
        let question = CoachMessage(role: .user, content: trimmed)
        let isAboutExamples = showsExamples
        let owner = history.accountKey
        coachMessages.append(question)
        history.append(.message(question), isExample: isAboutExamples, owner: owner)
        persist()
        isSendingCoach = true
        defer { isSendingCoach = false }

        // Decided before reading the meals: an ended session is then explained by the server's answer.
        let server = coachUsesServer ? coachServerRoute : nil
        let actions = await coachActionContext()
        // With my data the actions have just loaded today: it is not asked for twice.
        let nutritionContext = await coachNutritionContext(loadsToday: showsExamples)
        let phone = showsExamples
            ? CoachPhoneData()
            : CoachPhoneData(
                days: phoneDays, steps: stepsByDay, weights: weights, sessions: sessions,
                stepGoal: stepGoalInUse?.steps
            ).recent(today: LocalDay.today)
        let todayDate = nutritionContext?.today ?? LocalDay.today
        let visualDate = (coachDay.date != todayDate && NoopCoachService.asksAboutToday(trimmed))
            ? todayDate
            : coachDay.date
        let reply = await coachService.reply(
            userMessage: trimmed,
            history: priorHistory,
            snapshot: snapshot,
            selectedDate: coachDay.date,
            apiKey: cachedAiApiKey,
            provider: aiProvider,
            customModel: Self.nonEmpty(aiModel),
            athleteMemory: coachMemory,
            nutrition: nutritionContext,
            server: server,
            phone: phone,
            visualData: coachVisualData(nutrition: nutritionContext, ending: visualDate),
            actions: actions,
            page: selectedTab
        )
        // Do not append an orphan reply if the user switched accounts or cleared the conversation mid-request.
        // A first sign-in keeps the conversation, and so its reply.
        guard owner == nil || history.accountKey == owner, coachMessages.contains(where: { $0.id == question.id }) else { return }
        coachMessages.append(reply)
        history.append(.message(reply), isExample: isAboutExamples, owner: owner)
        persist()
    }

    /// Signing out, or going from one account to another, clears the conversation on screen. A first
    /// sign-in keeps it: it was written on this iPhone, like the weights sent to the new account.
    func handleAccountChange() {
        let previous = conversationAccount
        conversationAccount = nutrition.account
        loadedCoachServer = nil
        guard let previous, previous != nutrition.account else { return }
        coachMessages = []
        coachDraft = ""
        proposalFailures = [:]
        attemptedDeletions = []
        dayPoints = dayPoints.withoutAccountData()
        persist()
    }

    /// Nil without a usable account: the coach then says nothing about meals and proposes nothing.
    func coachNutritionContext(loadsToday: Bool = true) async -> CoachNutritionContext? {
        guard nutrition.isConnected, !nutrition.needsPassword else { return nil }
        let today = LocalDay.today
        async let loadedTotals = try? nutrition.recentTotals()
        if loadsToday { try? await nutrition.loadDay(today) }
        let totals = await loadedTotals
        // Offline: the days kept on the iPhone.
        let saved = nutrition.days.values.sorted { $0.date < $1.date }.suffix(7).map {
            NutritionDayTotals(date: $0.date, totals: $0.totals, goal: $0.goal, entryCount: $0.entries.count)
        }
        return CoachNutritionContext(
            today: today,
            targets: nutrition.goal(on: today)?.targets,
            days: totals ?? saved,
            todayEntries: nutrition.days[today]?.entries ?? [],
            burnedToday: energyBurned(on: today),
            weightKilograms: weights.last?.kilograms
        )
    }

    // MARK: Coach on the server

    private var coachServerRoute: CoachServerRoute {
        { [nutrition, account = nutrition.account] instructions, messages in
            // Another account was connected while the message was being prepared.
            guard await nutrition.account == account else { throw CancellationError() }
            return try await nutrition.call { try await $0.coachReply(instructions: instructions, messages: messages) }
        }
    }

    func loadCoachServer() async throws {
        guard let account = nutrition.account else { return }
        let state = try await nutrition.call { try await $0.coach() }
        loadedCoachServer = (account, state)
    }

    func chooseCoachModel(_ id: String) async throws {
        guard let account = nutrition.account else { return }
        let state = try await nutrition.call { try await $0.setCoachModel(id) }
        loadedCoachServer = (account, state)
    }

    /// Settings cannot be presented over the coach panel: it closes first.
    func openSettingsFromCoach() {
        opensSettingsAfterCoach = true
        showCoach = false
    }

    func setUsesOwnAiKey(_ usesOwnKey: Bool) {
        usesOwnAiKey = usesOwnKey
        persist()
    }

    // MARK: Coach conversation

    /// Empties the screen. The history keeps the messages.
    func clearCoachHistory() {
        coachMessages = []
        persist()
    }

    // MARK: Coach memory

    func addCoachMemory(category: CoachMemoryCategory, content: String) {
        do {
            try saveMemory(category: category, content: content)
        } catch {
            showError(String(localized: "Impossible d'enregistrer la mémoire : \(error.localizedDescription)"))
        }
    }

    func saveMemory(category: CoachMemoryCategory, content: String) throws {
        guard let text = Self.nonEmpty(content) else { return }
        try NoopSQLiteStore.shared.saveMemoryItem(CoachMemoryItem(category: category, content: text))
        reloadCoachMemory()
        backup.scheduleSync()
        showStatus(String(localized: "Mémoire du coach mise à jour"))
    }

    func deleteCoachMemory(id: String) {
        do {
            try removeMemory(id: id)
        } catch {
            showError(String(localized: "Impossible de supprimer la mémoire : \(error.localizedDescription)"))
        }
    }

    func removeMemory(id: String) throws {
        try NoopSQLiteStore.shared.deleteMemoryItem(id: id)
        reloadCoachMemory()
        backup.scheduleSync()
    }

    // MARK: WHOOP 4.0 Bluetooth

    func startBluetoothScan() { bleManager.startScanning() }

    func stopBluetoothScan() { bleManager.stopScanning() }

    func connectStrap(_ id: UUID) {
        bleManager.connect(peripheralId: id)
        rawData.askForReminders()
    }

    func disconnectStrap() { bleManager.disconnect() }

    func forgetStrap() {
        bleManager.forgetPairedStrap()
        rawData.cancelReminder()
        discoveredStraps = []
        showStatus(String(localized: "Bracelet oublié"))
    }

    func triggerHistorySync() {
        syncAskedByHand = true
        bleManager.triggerHistorySync()
    }

    func syncStrapIfDue() { bleManager.appBecameActive() }

    // MARK: Settings

    func saveAiSettings(provider: AiProvider, apiKey: String?, model: String, clearKey: Bool = false) {
        aiProvider = provider
        aiModel = model.trimmingCharacters(in: .whitespacesAndNewlines)

        if clearKey {
            KeychainStore.shared.delete(forKey: KeychainStore.Keys.aiApiKey)
            cachedAiApiKey = nil
        } else if let apiKey = Self.nonEmpty(apiKey) {
            do {
                try KeychainStore.shared.save(apiKey, forKey: KeychainStore.Keys.aiApiKey)
                cachedAiApiKey = apiKey
            } catch {
                showError(String(localized: "Impossible d'enregistrer la clé dans le Keychain : \(error.localizedDescription)"))
                return
            }
        }
        persist()
        showStatus(String(localized: "Réglages IA enregistrés"))
    }

    func saveWhoopCredentials(clientId: String, clientSecret: String?, redirectUri: String) {
        let trimmedId = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        whoopClientId = trimmedId
        whoopRedirectUri = Self.nonEmpty(redirectUri) ?? WhoopAPIClient.defaultRedirectURI

        do {
            if !trimmedId.isEmpty {
                try KeychainStore.shared.save(trimmedId, forKey: KeychainStore.Keys.whoopClientId)
            } else {
                KeychainStore.shared.delete(forKey: KeychainStore.Keys.whoopClientId)
            }
            if let secret = Self.nonEmpty(clientSecret) {
                try KeychainStore.shared.save(secret, forKey: KeychainStore.Keys.whoopClientSecret)
                cachedWhoopClientSecret = secret
            }
        } catch {
            showError(String(localized: "Impossible d'enregistrer dans le Keychain : \(error.localizedDescription)"))
            return
        }
        persist()
        showStatus(String(localized: "Identifiants WHOOP enregistrés"))
    }

    // MARK: WHOOP OAuth & sync

    func connectWhoop() async {
        guard !isSyncingWhoop else { return }
        guard !whoopClientId.isEmpty, let secret = cachedWhoopClientSecret else {
            showError(WhoopAuthError.missingCredentials.localizedDescription)
            return
        }
        isSyncingWhoop = true
        do {
            let code = try await authorize()
            let tokens = try await whoopClient.exchangeCode(
                code: code,
                clientId: whoopClientId,
                clientSecret: secret,
                redirectURI: whoopRedirectUri
            )
            try storeTokens(tokens)
            isSyncingWhoop = false
            useMyData()
            await syncWhoop()
        } catch {
            isSyncingWhoop = false
            if let authError = error as? ASWebAuthenticationSessionError, authError.code == .canceledLogin {
                showStatus(WhoopAuthError.cancelled.localizedDescription)
            } else {
                showError(error.localizedDescription)
            }
        }
    }

    func syncWhoop() async {
        guard !isSyncingWhoop else { return }
        guard var tokens = cachedWhoopTokens else {
            showError(String(localized: "WHOOP non connecté."))
            return
        }
        isSyncingWhoop = true
        defer { isSyncingWhoop = false }

        do {
            if tokens.isExpired {
                guard let secret = cachedWhoopClientSecret else { throw WhoopAuthError.missingCredentials }
                guard let refresh = tokens.refreshToken, !refresh.isEmpty else {
                    throw WhoopAuthError.missingRefreshToken
                }
                tokens = try await whoopClient.refreshTokens(
                    refreshToken: refresh,
                    clientId: whoopClientId,
                    clientSecret: secret
                )
                try storeTokens(tokens)
            }
            let dataset = try await whoopClient.syncDataset(accessToken: tokens.accessToken, daysBack: 30)
            liveDataset = dataset
            whoopLastSyncedAt = Date()
            useMyData()
            rebuildSnapshot()
            persist()
            showStatus(String(localized: "Synchronisation WHOOP terminée"))
        } catch {
            showError(String(localized: "Synchronisation WHOOP impossible : \(error.localizedDescription)"))
        }
    }

    func disconnectWhoop() {
        KeychainStore.shared.delete(forKey: KeychainStore.Keys.whoopTokens)
        cachedWhoopTokens = nil
        liveDataset = nil
        whoopLastSyncedAt = nil
        rebuildSnapshot()
        refreshExampleData()
        persist()
        showStatus(String(localized: "WHOOP déconnecté"))
    }

    func dismissBanner() {
        statusDismissTask?.cancel()
        errorDismissTask?.cancel()
        statusMessage = nil
        errorMessage = nil
    }

    // MARK: - Private: OAuth

    private func authorize() async throws -> String {
        let state = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        guard let url = whoopClient.buildAuthorizationURL(
            clientId: whoopClientId,
            redirectURI: whoopRedirectUri,
            state: state
        ) else {
            throw WhoopAuthError.invalidAuthorizationURL
        }

        let callbackScheme = URL(string: whoopRedirectUri)?.scheme ?? "noop"
        let callbackURL: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callback, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let callback {
                    continuation.resume(returning: callback)
                } else {
                    continuation.resume(throwing: WhoopAuthError.cancelled)
                }
            }
            session.presentationContextProvider = presentationProvider
            session.prefersEphemeralWebBrowserSession = false
            authSession = session
            if !session.start() {
                authSession = nil
                continuation.resume(throwing: WhoopAuthError.cancelled)
            }
        }
        authSession = nil

        let items = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first(where: { $0.name == name })?.value }

        if let providerError = value("error") {
            throw WhoopAuthError.providerError(value("error_description") ?? providerError)
        }
        guard value("state") == state else { throw WhoopAuthError.stateMismatch }
        guard let code = value("code"), !code.isEmpty else { throw WhoopAuthError.missingCode }
        return code
    }

    private func storeTokens(_ tokens: WhoopOAuthTokens) throws {
        let data = try Self.encoder.encode(tokens)
        let json = String(decoding: data, as: UTF8.self)
        try KeychainStore.shared.save(json, forKey: KeychainStore.Keys.whoopTokens)
        cachedWhoopTokens = tokens
    }

    // MARK: - Private: snapshot & persistence

    private func configureBluetoothCallbacks() {
        bleManager.wantsFullSignal = { [weak self] in
            guard let self else { return false }
            if (self.stepCalibration.isCalibrating || self.liveWorkout.needsHighFreqSteps) && self.rawData.hasRoom { return true }
            return self.rawData.wantsFullSignal
        }
        bleManager.onRawReceived = { [weak self] lane in self?.rawData.received(lane) }
        bleManager.onImuFrame = { [weak self] magnitudes, receivedAt in
            self?.stepCalibration.ingestImu(magnitudes: magnitudes, at: receivedAt)
            if let self, self.liveWorkout.isActive {
                let today = LocalDay.today
                let mergedTotal = max(self.stepsByDay[today] ?? 0, self.stepCalibration.mergedToday.total)
                self.liveWorkout.updateTodaySteps(mergedTotal: mergedTotal, strapTotal: self.stepCalibration.todayStrapSteps)
            }
        }
        rawData.onFullSignalChanged = { [weak self] in self?.bleManager.updateFullSignal() }
        stepCalibration.onCalibrationStateChanged = { [weak self] in self?.bleManager.updateFullSignal() }
        liveWorkout.onStateChanged = { [weak self] in self?.bleManager.updateFullSignal() }
        liveWorkout.onBuzzRequested = { [weak self] loops in
            self?.bleManager.buzzStrap(loops: loops) ?? false
        }
        strapAlarms.onSetStrapAlarm = { [weak self] fireDate in
            self?.bleManager.setAlarm(fireDate: fireDate) ?? false
        }
        strapAlarms.onDisableStrapAlarm = { [weak self] in
            self?.bleManager.disableAlarm() ?? false
        }
        stepCalibration.onRecordNote = { [weak self] event, fields in
            self?.bleManager.recordCalibrationNote(event, fields: fields)
        }
        stepCalibration.onMergedTodayUpdated = { [weak self] dayKey, merged in
            self?.applyMergedTodaySteps(dayKey: dayKey, merged: merged)
        }
        bleManager.onStatusChanged = { [weak self] status in
            self?.handleStrapStatus(status)
        }
        bleManager.onDiscoveredChanged = { [weak self] straps in
            self?.discoveredStraps = straps
        }
        bleManager.onRealtimeSample = { [weak self] sample in
            self?.liveWorkout.ingestRealtime(sample: sample)
            self?.strapAlarms.handleRealtimeTick(strapConnected: self?.isStrapOnline ?? false)
            self?.handleRealtimeSample()
        }
        // A night comes in hundreds of batches: the full refresh waits for the end of the sync.
        bleManager.onHistoryChunkCommitted = { [weak self] _ in
            self?.handleRealtimeSample()
        }
    }

    private func handleStrapStatus(_ status: StrapLiveStatus) {
        let wasSyncing = strapStatus.state == .syncingHistory
        let wasOnline = strapStatus.state.isOnline
        let oldBattery = BatteryLevel(strapStatus.batteryPercent)?.percent
        strapStatus = status
        if BatteryLevel(status.batteryPercent)?.percent != oldBattery { updateWidgets() }
        if !wasOnline && status.state.isOnline {
            strapAlarms.syncToStrap(strapConnected: true, force: true)
        }
        if wasSyncing && status.state != .syncingHistory {
            refreshBluetoothDataset()
            if status.state.isOnline, syncAskedByHand { showStatus(String(localized: "Synchro du bracelet terminée")) }
            syncAskedByHand = false
        }
    }

    /// Les échantillons temps réel sont écrits en lots dans SQLite ; on rafraîchit le tableau de bord
    /// au plus une fois par minute (15 s tant qu'aucune donnée n'a encore été agrégée).
    private func handleRealtimeSample() {
        let interval: TimeInterval = bluetoothDataset == nil ? 15 : 60
        guard Date().timeIntervalSince(lastBluetoothRefreshAt) >= interval else { return }
        refreshBluetoothDataset()
    }

    private func refreshBluetoothDataset() {
        lastBluetoothRefreshAt = Date()
        bluetoothDataset = Self.loadBluetoothDataset(body: strapBody)
        strapStatus.totalStoredSamples = NoopSQLiteStore.shared.totalSampleCount()
        refreshIntraday24h()
        if !showsExamples {
            rebuildSnapshot()
        }
    }

    private func reloadCoachMemory() {
        coachMemory = NoopSQLiteStore.shared.loadMemory()
    }

    private static func loadBluetoothDataset(body: StrapBody) -> WhoopDataset? {
        let samples = NoopSQLiteStore.shared.fetchSamples(daysBack: 35)
        return samples.isEmpty ? nil : WhoopDataset.strap(samples: samples, body: body)
    }

    private func rebuildSnapshot() {
        let dataset = showsExamples
            ? syntheticDataset
            : WhoopDataset.real(strap: bluetoothDataset, account: liveDataset)
        show(withServerDays(
            dataset: weights.last.map { dataset.replacingWeight($0.kilograms) } ?? dataset,
            journal: journalEnabled ? journalEntries : [:],
            scenario: scenario,
            showsExamples: showsExamples
        ))
    }

    private func show(_ rebuilt: DashboardSnapshot) {
        // With my data the latest day is today, with or without data.
        let previousLatest = showsExamples ? snapshot.latestDay.date : knownToday
        snapshot = rebuilt
        selectedDate = DaySelection.afterRefresh(
            selected: selectedDate,
            previousLatest: previousLatest,
            dataDays: openableDays,
            today: LocalDay.today
        )
        knownToday = LocalDay.today
        updateWidgets()
    }

    /// What the iPhone computed last, kept so that an answer of Vigie only chooses the days again.
    private struct LocalComputation {
        let snapshot: DashboardSnapshot
        let dataset: WhoopDataset
        let journal: [String: JournalEntry]
        let scenario: SyntheticScenario
        let showsExamples: Bool
    }

    /// The iPhone computes its days, then `choosingDays` takes Vigie's when they can be trusted.
    private func withServerDays(
        dataset: WhoopDataset, journal: [String: JournalEntry], scenario: SyntheticScenario, showsExamples: Bool
    ) -> DashboardSnapshot {
        let local = NoopAnalyticsEngine.buildSnapshot(dataset: dataset, journal: journal, scenario: scenario)
        localDays = local.days
        localHasWhoopData = local.mode == .bluetooth || local.mode == .live
        let computation = LocalComputation(
            snapshot: local, dataset: dataset, journal: journal, scenario: scenario, showsExamples: showsExamples
        )
        localComputation = computation
        return choosingDays(computation)
    }

    /// Vigie's days when they are newer than the last strap upload and reach the iPhone's latest day
    /// (`ServerDays.choose`). While Vigie is asked, the upload compared is the one before the request, so that
    /// its days stay on screen until the answer. Without an address for Vigie: the iPhone's days, offline.
    private func choosingDays(_ local: LocalComputation) -> DashboardSnapshot {
        // Vigie computes from the strap: a WHOOP account's own days stay as they are.
        guard !local.showsExamples, local.snapshot.mode != .live else {
            daysOrigin = local.showsExamples || !localHasWhoopData ? nil : .offline
            return local.snapshot
        }
        settledStrapUploadAt = ServerDays.comparedUpload(
            settled: settledStrapUploadAt, latest: rawData.lastStrapSentAt,
            isBusy: serverDays.isFetching || rawData.isSending
        )
        let chosen = ServerDays.choose(
            server: serverDays.baseURL == nil ? nil : serverDays.response, local: local.snapshot.days,
            lastUploadAt: settledStrapUploadAt
        )
        guard case .server = chosen.origin else {
            daysOrigin = localHasWhoopData ? .offline : nil
            return local.snapshot
        }
        daysOrigin = chosen.origin
        return NoopAnalyticsEngine.buildSnapshot(
            days: chosen.days, dataset: local.dataset, journal: local.journal, scenario: local.scenario, mode: .bluetooth
        )
    }

    /// Vigie answered, or could not: the days are chosen again, without computing the iPhone's again.
    private func serverDaysChanged() {
        guard !showsExamples, let localComputation, !localComputation.showsExamples else { return }
        show(choosingDays(localComputation))
    }

    /// Signed in, out, or again: the kept days and the last strap upload belong to one account, and leave with it.
    func serverDaysAccountChanged() {
        if !nutrition.isUnreadable {
            if let previous = serverDaysAccount, previous != nutrition.account { forgetStrapUpload() }
            serverDaysAccount = .some(nutrition.account)
        }
        serverDays.accountChanged()
        serverDaysChanged()
        serverDays.refresh()
    }

    /// Nothing of another account judges the freshness of the next one's days.
    private func forgetStrapUpload() {
        rawData.forgetStrapUpload()
        settledStrapUploadAt = nil
    }

    /// The state is taken now, then encoded and written off the main thread, in order.
    func persist() {
        guard !isStorageBlocked else { return }
        try? NoopPersistence.shared.enqueueState(persistedState)
        backup.scheduleSync()
    }

    /// The same, saying whether the state reached the disk.
    private func persistAndWait() async -> Bool {
        guard !isStorageBlocked else { return false }
        do {
            try await NoopPersistence.shared.commitState(persistedState)
        } catch {
            return false
        }
        backup.scheduleSync()
        return true
    }

    private var persistedState: PersistedNoopState {
        PersistedNoopState(
            mode: mode,
            scenario: scenario,
            aiProvider: aiProvider,
            aiModel: aiModel,
            whoopRedirectUri: whoopRedirectUri,
            whoopLastSyncedAt: whoopLastSyncedAt,
            syntheticDataset: syntheticDataset,
            liveDataset: liveDataset,
            journal: journalEntries,
            coachMessages: coachMessages,
            weights: weights,
            stepsByDay: stepsByDay,
            vitalsTiles: savedTiles,
            journalEnabled: journalEnabled,
            metersByDay: metersByDay,
            sessions: sessions,
            healthKit: healthKit,
            usesOwnAiKey: usesOwnAiKey,
            phoneDays: phoneDays,
            realDataSince: realDataSince,
            maxHeartRate: maxHeartRate,
            dayActivity: dayActivity?.rawValue,
            energyCorrection: energyCorrection,
            homeCards: homeCards.map(\.rawValue),
            resizedCards: savedResizedCards,
            stepGoal: stepGoal,
            dayPoints: dayPoints
        )
    }

    // MARK: - Copy on the server

    /// What the user entered on this iPhone. Steps come back by themselves and tiles are a preference.
    var hasPersonalData: Bool {
        !weights.isEmpty || !sessions.isEmpty || !journalEntries.isEmpty || !coachMemory.isEmpty
    }

    var personalData: PersonalData {
        PersonalData(
            weights: weights,
            steps: StepHistory(steps: stepsByDay, meters: metersByDay),
            workouts: sessions,
            journal: journalEntries,
            coachMemory: coachMemory,
            tiles: TileSettings(
                tiles: savedTiles, journalEnabled: journalEnabled,
                // With a calibration, the answer it was computed with goes along, even the default one.
                dayActivity: (dayActivity ?? (energyCorrection == nil ? nil : .seated))?.rawValue,
                maxHeartRate: maxHeartRate, calibration: energyCorrection, homeCards: homeCards.map(\.rawValue),
                resizedCards: savedResizedCards, stepGoal: stepGoal, dayPoints: dayPoints
            ),
            // The iPhone's own days, format unchanged: Vigie reads them.
            whoopDays: localHasWhoopData ? localDays : nil
        )
    }

    /// Replaces this iPhone's data with the copy. A part missing from the copy is left as it is.
    func restore(_ data: PersonalData, replacingSteps: Bool = false) {
        if let weights = data.weights { self.weights = weights.sorted { $0.date < $1.date } }
        if let steps = data.steps {
            if replacingSteps { (stepsByDay, metersByDay) = ([:], [:]) }
            // The iPhone's own count is more recent than the copy.
            stepsByDay = steps.steps.merging(stepsByDay) { _, own in own }
            metersByDay = steps.meters.merging(metersByDay) { _, own in own }
            stepCalibration.reconcileRestoredTodaySteps(stepsByDay[LocalDay.today], forDay: LocalDay.today)
        }
        if let workouts = data.workouts { sessions = workouts }
        if let journal = data.journal { journalEntries = journal }
        if let tiles = data.tiles {
            homeCards = HomeCard.visible(saved: tiles.homeCards, tiles: tiles.tiles)
            if let resized = tiles.resizedCards { resizedCards = Set(resized.compactMap(HomeCard.init)) }
            if let goal = tiles.stepGoal { stepGoal = goal }
            // Taking the whole copy replaces the points; otherwise the two are put together.
            if let points = tiles.dayPoints {
                dayPoints = (replacingSteps ? points : dayPoints.merging(restored: points)).pruned(today: LocalDay.today)
            }
            journalEnabled = tiles.journalEnabled
            // Older copies do not have these: the iPhone's own values stay.
            if let activity = tiles.dayActivity.flatMap(DayActivity.init) {
                // A calibration made with another answer no longer applies.
                if activity != (dayActivity ?? .seated) { energyCorrection = nil }
                dayActivity = activity
            }
            if let beats = tiles.maxHeartRate, MaxHeartRate.validRange.contains(beats), beats != maxHeartRate {
                maxHeartRate = beats
                profileChanged()
            }
            // Taking the whole copy also takes its lack of calibration: the other one was made with other weights.
            if replacingSteps || tiles.calibration != nil { energyCorrection = tiles.calibration }
        }
        if let memory = data.coachMemory {
            for item in coachMemory { try? NoopSQLiteStore.shared.deleteMemoryItem(id: item.id) }
            for item in memory { try? NoopSQLiteStore.shared.saveMemoryItem(item) }
            reloadCoachMemory()
        }
        rebuildSnapshot()
        persist()
    }

    // MARK: - Private: banners

    func showStatus(_ message: String) {
        errorMessage = nil
        statusMessage = message
        AccessibilityNotification.Announcement(message).post()
        statusDismissTask?.cancel()
        statusDismissTask = dismissal(after: 3.5) { $0.statusMessage = nil }
    }

    func showError(_ message: String) {
        statusMessage = nil
        errorMessage = message
        AccessibilityNotification.Announcement(message).post()
        errorDismissTask?.cancel()
        errorDismissTask = dismissal(after: 6) { $0.errorMessage = nil }
    }

    /// Nil when the user asked for messages to stay until closed. VoiceOver needs longer to read them.
    private func dismissal(
        after seconds: Double, _ dismiss: @escaping @MainActor (AppState) -> Void
    ) -> Task<Void, Never>? {
        guard !UserDefaults.standard.bool(forKey: "messagesStay") else { return nil }
        let delay = UIAccessibility.isVoiceOverRunning ? max(10, seconds) : seconds
        return Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            dismiss(self)
        }
    }

    // MARK: - Private: helpers

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    nonisolated private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }

    nonisolated private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    nonisolated private static var isoFormatter: ISO8601DateFormatter { ISO8601DateFormatter() }
}
