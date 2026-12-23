import AuthenticationServices
import Foundation
import NoopCore
import Observation
import SwiftUI
import UIKit

enum NoopTab: Hashable {
    case vitals, nutrition, coach
}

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
    var selectedTab: NoopTab = .vitals
    var showSettings = false
    var snapshot: DashboardSnapshot
    var selectedDate: String
    var coachMessages: [CoachMessage]

    // MARK: WHOOP 4.0 Bluetooth & coach memory
    var strapStatus: StrapLiveStatus = StrapLiveStatus()
    var discoveredStraps: [DiscoveredStrap] = []
    var coachMemory: [CoachMemoryItem] = []
    var bluetoothDataset: WhoopDataset?

    // MARK: Vitals & personal log
    private(set) var weights: [WeightEntry] = []
    private(set) var stepsByDay: [String: Int] = [:]
    private(set) var vitalsTiles: [VitalsTile] = VitalsTile.defaults
    private(set) var journalEnabled = false
    private(set) var metersByDay: [String: Double] = [:]
    private(set) var sessions: [ManualSession] = []

    // MARK: Server account
    let nutrition: NutritionStore
    let backup: BackupSync

    // MARK: Transient UI state
    var isSendingCoach: Bool = false
    var isSyncingWhoop: Bool = false
    var isSyncingHealthKit: Bool = false
    var healthKitError: String?
    var statusMessage: String?
    var errorMessage: String?

    // MARK: Settings
    var mode: DataMode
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
    private var journalEntries: [String: JournalEntry]
    private var syntheticSeedCounter: UInt64 = 42

    private let bleManager = Whoop4BLEManager()
    private var lastBluetoothRefreshAt: Date = .distantPast
    private let whoopClient = WhoopAPIClient()
    private let coachService = NoopCoachService()
    private let healthKitService = HealthKitService()
    private let presentationProvider = WebAuthPresentationProvider()
    private var authSession: ASWebAuthenticationSession?
    private var statusDismissTask: Task<Void, Never>?
    private var errorDismissTask: Task<Void, Never>?

    // MARK: Init

    init() {
        let env = ProcessInfo.processInfo.environment
        let persisted = NoopPersistence.shared.loadState()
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
        let storedBluetooth = Self.loadBluetoothDataset(weight: savedWeight)
        let resolvedMode: DataMode
        switch persisted.mode {
        case .live: resolvedMode = (live != nil && tokens != nil) ? .live : .synthetic
        case .bluetooth: resolvedMode = .bluetooth
        case .synthetic: resolvedMode = .synthetic
        }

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
        self.vitalsTiles = VitalsTile.visible(from: persisted.vitalsTiles)
        self.journalEnabled = persisted.journalEnabled ?? false
        self.metersByDay = persisted.metersByDay ?? [:]
        self.sessions = persisted.sessions ?? []
        self.healthKit = persisted.healthKit ?? .default
        let nutrition = NutritionStore()
        self.nutrition = nutrition
        self.backup = BackupSync(nutrition: nutrition)

        let activeDataset: WhoopDataset
        switch resolvedMode {
        case .live: activeDataset = live ?? syntheticDataset
        case .bluetooth: activeDataset = storedBluetooth ?? syntheticDataset
        case .synthetic: activeDataset = syntheticDataset
        }
        let initial = NoopAnalyticsEngine.buildSnapshot(
            dataset: savedWeight.map(activeDataset.replacingWeight) ?? activeDataset,
            journal: persisted.journalEnabled == true ? journal : [:],
            scenario: scenario
        )
        self.snapshot = initial
        self.selectedDate = initial.latestDay.date
        self.strapStatus.totalStoredSamples = NoopSQLiteStore.shared.totalSampleCount()

        if persisted.syntheticDataset == nil {
            persist()
        }

        configureBluetoothCallbacks()
        configureHealthKitCallbacks()
        backup.source = self
        refreshExampleData()

        if let tabOverride = env["NOOP_INITIAL_TAB"]?.lowercased() {
            switch tabOverride {
            case "vitals": self.selectedTab = .vitals
            case "nutrition": self.selectedTab = .nutrition
            case "coach": self.selectedTab = .coach
            case "settings": self.showSettings = true
            default: break
            }
        }
    }

    // MARK: Computed

    var selectedDay: DaySummary {
        if let day = snapshot.days.first(where: { $0.date == selectedDate }) { return day }
        return selectableDates.contains(selectedDate)
            ? NoopAnalyticsEngine.emptyDay(date: selectedDate, journal: journalEnabled ? journalEntries : [:])
            : snapshot.latestDay
    }

    /// The coach needs measurements: on a day without any, it talks about the latest one.
    var coachDay: DaySummary {
        snapshot.days.first { $0.date == selectedDate } ?? snapshot.latestDay
    }

    private var selectableDates: [String] {
        DaySelection.available(dataDays: snapshot.days.map(\.date), today: LocalDay.today)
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
        CoachTelemetryBuilder.build(snapshot: snapshot, selectedDate: selectedDate, athleteMemory: coachMemory)
    }

    var telemetryJSON: String {
        CoachTelemetryBuilder.prettyJSON(telemetryContext)
    }

    // MARK: Selection & mode

    func selectDate(_ date: String) {
        guard selectableDates.contains(date) else { return }
        selectedDate = date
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

    /// Called when the app comes back on screen, possibly on a new day.
    func refreshIfStale() {
        if mode == .bluetooth { refreshBluetoothDataset() }
        refreshExampleData()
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

    // MARK: Vitals

    func tileValue(_ tile: VitalsTile, on date: String) -> Double? {
        switch tile {
        case .steps:
            return stepsByDay[date].map(Double.init)
        case .weight:
            return WeightLog.value(on: date, in: weights) ?? snapshot.bodyMeasurement.weightKilogram
        case .calories:
            // Without a profile, the example or the strap's own figure.
            return energyBurned(on: date)?.total ?? sensorValue(tile, on: date)
        default:
            return sensorValue(tile, on: date)
        }
    }

    private func sensorValue(_ tile: VitalsTile, on date: String) -> Double? {
        snapshot.days.first { $0.date == date }.flatMap { VitalsReader.value(tile, in: $0) }
    }

    /// Example data never counts as a measurement. Nil when nothing real is known.
    func energyBurned(on date: String, now: Date = Date()) -> EnergyBurned? {
        EnergyExpenditure.best(measured: measuredEnergy(on: date), estimated: estimatedEnergy(on: date, now: now))
    }

    private func measuredEnergy(on date: String) -> EnergyBurned? {
        guard snapshot.mode != .synthetic, let day = snapshot.days.first(where: { $0.date == date }) else { return nil }
        return EnergyExpenditure.measured(
            cycleKilojoules: day.cycle?.score?.kilojoules ?? 0,
            workoutKilojoules: day.workouts.compactMap { $0.score?.kilojoules }
        )
    }

    private func estimatedEnergy(on date: String, now: Date) -> EnergyBurned? {
        guard let profile = nutrition.profile, date <= LocalDay.today,
              let kilograms = WeightLog.value(on: date, in: weights) ?? weights.first?.kilograms
        else { return nil }
        return EnergyExpenditure.estimated(
            profile: profile, kilograms: kilograms, date: date, now: now,
            steps: stepsByDay[date] ?? 0, meters: metersByDay[date], sessions: sessions.filter { $0.date == date }
        )
    }

    func sessions(on date: String) -> [ManualSession] {
        sessions.filter { $0.date == date }
    }

    func saveSession(_ session: ManualSession) {
        sessions = (sessions.filter { $0.id != session.id } + [session]).sorted { $0.start < $1.start }
        persist()
        showStatus(String(localized: "Séance enregistrée"))
    }

    func deleteSession(id: UUID) {
        healthKit.markWorkoutRemoved(id)
        sessions.removeAll { $0.id == id }
        persist()
    }

    func trend(for metric: VitalsMetric, days: Int) -> [TrendPoint] {
        let byDate = daysByDate
        return TrendSeries.points(ending: selectedDay.date, count: days) { date in
            guard let day = byDate[date], case .value(let value) = VitalsReader.reading(metric, in: day) else { return nil }
            return value
        }
    }

    /// Weight only has points on the days it was entered.
    func trend(for tile: VitalsTile, days: Int, ending: String? = nil) -> [TrendPoint] {
        let byDate = daysByDate
        return TrendSeries.points(ending: ending ?? selectedDay.date, count: days) { date in
            switch tile {
            case .steps: self.stepsByDay[date].map(Double.init)
            case .weight: self.weights.first { $0.date == date }?.kilograms
            case .calories: self.tileValue(.calories, on: date)
            default: byDate[date].flatMap { VitalsReader.value(tile, in: $0) }
            }
        }
    }

    private var daysByDate: [String: DaySummary] {
        Dictionary(snapshot.days.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
    }

    func setTile(_ tile: VitalsTile, visible: Bool) {
        vitalsTiles = VitalsTile.allCases.filter { $0 == tile ? visible : vitalsTiles.contains($0) }
        persist()
    }

    // MARK: Personal log

    /// The only entry point for saving a weight; the coach will reuse it.
    func saveWeight(_ kilograms: Double, on date: String) {
        guard WeightLog.validRange.contains(kilograms) else { return }
        weights = WeightLog.upserting(WeightEntry(date: date, kilograms: kilograms), into: weights)
        healthKit.markWeightKept(on: date)
        applyWeightChange()
        showStatus(String(localized: "Poids enregistré"))
        if healthKit.isEnabled, healthKit.syncWeight {
            let service = healthKitService
            Task { try? await service.saveWeight(kilograms, on: date) }
        }
    }

    func deleteWeight(on date: String) {
        weights.removeAll { $0.date == date }
        healthKit.markWeightRemoved(on: date)
        applyWeightChange()
        if healthKit.isEnabled, healthKit.syncWeight {
            let service = healthKitService
            Task { try? await service.deleteWeight(on: date) }
        }
    }

    private func applyWeightChange() {
        // Reading the strap samples back is slow; the other sources do not use them.
        if mode == .bluetooth { refreshBluetoothDataset() } else { rebuildSnapshot() }
        persist()
    }

    func mergeSteps(_ steps: [String: Int], meters: [String: Double] = [:]) {
        let mergedSteps = stepsByDay.merging(steps) { _, new in new }
        let mergedMeters = metersByDay.merging(meters) { _, new in new }
        guard mergedSteps != stepsByDay || mergedMeters != metersByDay else { return }
        stepsByDay = mergedSteps
        metersByDay = mergedMeters
        persist()
    }

    // MARK: Apple Health (HealthKit)

    private func configureHealthKitCallbacks() {
        nutrition.onEntrySaved = { [weak self] entry in
            guard let self, self.healthKit.isEnabled, self.healthKit.syncNutrition else { return }
            let service = self.healthKitService
            Task { try? await service.saveNutritionEntry(entry) }
        }
        nutrition.onEntryDeleted = { [weak self] id in
            guard let self, self.healthKit.isEnabled, self.healthKit.syncNutrition else { return }
            let service = self.healthKitService
            Task { try? await service.deleteNutritionEntry(id: id) }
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
        healthKitError = nil
        persist()
        showStatus(String(localized: "Apple Santé désactivé"))
    }

    func updateHealthKitPreference(_ update: (inout HealthKitSyncPreferences) -> Void) {
        update(&healthKit)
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
            let imported = try await healthKitService.fetchRecentData(days: 30, preferences: healthKit)
            var changed = false
            var weightsChanged = false

            if healthKit.syncSteps {
                let mergedSteps = HealthKitSyncLogic.mergeSteps(local: stepsByDay, imported: imported.steps)
                let mergedMeters = HealthKitSyncLogic.mergeMeters(local: metersByDay, imported: imported.meters)
                if mergedSteps != stepsByDay || mergedMeters != metersByDay {
                    stepsByDay = mergedSteps
                    metersByDay = mergedMeters
                    changed = true
                }
            }

            if healthKit.syncWeight {
                let mergedWeights = HealthKitSyncLogic.mergeWeights(
                    local: weights, imported: imported.weights, removed: healthKit.removedWeightDays ?? []
                )
                if mergedWeights != weights {
                    weights = mergedWeights
                    weightsChanged = true
                    changed = true
                }
            }

            if healthKit.syncWorkouts {
                let mergedWorkouts = HealthKitSyncLogic.mergeWorkouts(
                    local: sessions, imported: imported.workouts, removed: healthKit.removedWorkouts ?? []
                )
                if mergedWorkouts != sessions {
                    sessions = mergedWorkouts
                    changed = true
                }
            }

            healthKit.lastSyncedAt = Date()
            if weightsChanged {
                if mode == .bluetooth { refreshBluetoothDataset() } else { rebuildSnapshot() }
            }
            if changed || !silent {
                persist()
            }
            if !silent {
                showStatus(String(localized: "Apple Santé synchronisé"))
            }
        } catch {
            let message = error.localizedDescription
            healthKitError = message
            if !silent {
                showError(message)
            }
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
        if mode == .bluetooth {
            self.mode = .bluetooth
            refreshBluetoothDataset()
            refreshExampleData()
            if bluetoothDataset == nil {
                showStatus(String(localized: "En attente des premières données du bracelet. L'app affiche des exemples d'ici là."))
            }
            persist()
            return
        }
        if mode == .live && liveDataset == nil {
            if whoopConnected {
                self.mode = .live
                Task { await syncWhoop() }
            } else {
                showError(String(localized: "Connecte d'abord ton compte WHOOP dans Réglages."))
                return
            }
        } else {
            self.mode = mode
        }
        rebuildSnapshot()
        refreshExampleData()
        persist()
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

        let priorHistory = coachMessages
        coachMessages.append(CoachMessage(role: .user, content: trimmed))
        isSendingCoach = true
        defer { isSendingCoach = false }

        // Decided before reading the meals: an ended session is then explained by the server's answer.
        let server = coachUsesServer ? coachServerRoute : nil
        let nutritionContext = await coachNutritionContext()
        let reply = await coachService.reply(
            userMessage: trimmed,
            history: priorHistory,
            snapshot: snapshot,
            selectedDate: selectedDate,
            apiKey: cachedAiApiKey,
            provider: aiProvider,
            customModel: Self.nonEmpty(aiModel),
            athleteMemory: coachMemory,
            nutrition: nutritionContext,
            server: server
        )
        coachMessages.append(reply)
        persist()
    }

    /// Nil without a usable account: the coach then says nothing about meals and proposes nothing.
    private func coachNutritionContext() async -> CoachNutritionContext? {
        guard nutrition.isConnected, !nutrition.needsPassword else { return nil }
        let today = LocalDay.today
        async let loadedDay: Void? = try? nutrition.loadDay(today)
        async let loadedTotals = try? nutrition.recentTotals()
        let (_, totals) = await (loadedDay, loadedTotals)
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

    func setUsesOwnAiKey(_ usesOwnKey: Bool) {
        usesOwnAiKey = usesOwnKey
        persist()
    }

    // MARK: Coach proposals

    /// Applies a goal or a weight the user accepted. Foods go through the food proposal screen first.
    func accept(_ proposal: CoachProposal, in message: CoachMessage) async throws {
        switch proposal.action {
        case .goals(let targets):
            try await nutrition.saveGoal(targets)
            showStatus(String(localized: "Objectif changé"))
        case .weight(let kilograms):
            saveWeight(kilograms, on: LocalDay.key(for: message.timestamp))
        case .food:
            break
        }
        setStatus(.accepted, of: proposal, in: message)
    }

    func refuse(_ proposal: CoachProposal, in message: CoachMessage) {
        setStatus(.refused, of: proposal, in: message)
    }

    private func setStatus(_ status: CoachProposal.Status, of proposal: CoachProposal, in message: CoachMessage) {
        guard let place = coachMessages.firstIndex(where: { $0.id == message.id }),
              let index = coachMessages[place].proposals?.firstIndex(where: { $0.id == proposal.id })
        else { return }
        coachMessages[place].proposals?[index].status = status
        persist()
    }

    func clearCoachHistory() {
        coachMessages = []
        persist()
    }

    // MARK: Coach memory

    func addCoachMemory(category: CoachMemoryCategory, content: String) {
        guard let text = Self.nonEmpty(content) else { return }
        do {
            try NoopSQLiteStore.shared.saveMemoryItem(CoachMemoryItem(category: category, content: text))
            reloadCoachMemory()
            backup.scheduleSync()
            showStatus(String(localized: "Mémoire du coach mise à jour"))
        } catch {
            showError(String(localized: "Impossible d'enregistrer la mémoire : \(error.localizedDescription)"))
        }
    }

    func deleteCoachMemory(id: String) {
        do {
            try NoopSQLiteStore.shared.deleteMemoryItem(id: id)
            reloadCoachMemory()
            backup.scheduleSync()
        } catch {
            showError(String(localized: "Impossible de supprimer la mémoire : \(error.localizedDescription)"))
        }
    }

    // MARK: WHOOP 4.0 Bluetooth

    func startBluetoothScan() { bleManager.startScanning() }

    func stopBluetoothScan() { bleManager.stopScanning() }

    func connectStrap(_ id: UUID) { bleManager.connect(peripheralId: id) }

    func disconnectStrap() { bleManager.disconnect() }

    func forgetStrap() {
        bleManager.forgetPairedStrap()
        discoveredStraps = []
        showStatus(String(localized: "Bracelet oublié"))
    }

    func triggerHistorySync() { bleManager.triggerHistorySync() }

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
            mode = .live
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
            mode = .live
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
        mode = .synthetic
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
        bleManager.onStatusChanged = { [weak self] status in
            self?.handleStrapStatus(status)
        }
        bleManager.onDiscoveredChanged = { [weak self] straps in
            self?.discoveredStraps = straps
        }
        bleManager.onRealtimeSample = { [weak self] _ in
            self?.handleRealtimeSample()
        }
        bleManager.onHistoryChunkCommitted = { [weak self] _ in
            self?.refreshBluetoothDataset()
        }
    }

    private func handleStrapStatus(_ status: StrapLiveStatus) {
        let wasSyncing = strapStatus.state == .syncingHistory
        strapStatus = status
        if wasSyncing && status.state != .syncingHistory {
            refreshBluetoothDataset()
            if status.state.isOnline { showStatus(String(localized: "Synchro du bracelet terminée")) }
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
        bluetoothDataset = Self.loadBluetoothDataset(weight: weights.last?.kilograms)
        strapStatus.totalStoredSamples = NoopSQLiteStore.shared.totalSampleCount()
        if mode == .bluetooth {
            rebuildSnapshot()
        }
    }

    private func reloadCoachMemory() {
        coachMemory = NoopSQLiteStore.shared.loadMemory()
    }

    private static func loadBluetoothDataset(weight: Double?) -> WhoopDataset? {
        let samples = NoopSQLiteStore.shared.fetchSamples(daysBack: 35)
        guard !samples.isEmpty else { return nil }
        let profile = WhoopProfile(
            userId: 404040,
            email: "youssef@local.dev",
            firstName: "Youssef",
            lastName: "Athlete"
        )
        let body = WhoopBodyMeasurement(
            heightMeter: 1.79,
            weightKilogram: weight ?? 75.4,
            maxHeartRate: 193
        )
        return LocalBiometricScorer.buildDataset(
            from: samples,
            profile: profile,
            bodyMeasurement: body
        )
    }

    private func rebuildSnapshot() {
        let dataset: WhoopDataset
        switch mode {
        case .live: dataset = liveDataset ?? syntheticDataset
        case .bluetooth: dataset = bluetoothDataset ?? syntheticDataset
        case .synthetic: dataset = syntheticDataset
        }
        let rebuilt = NoopAnalyticsEngine.buildSnapshot(
            dataset: weights.last.map { dataset.replacingWeight($0.kilograms) } ?? dataset,
            journal: journalEnabled ? journalEntries : [:],
            scenario: scenario
        )
        let previousLatest = snapshot.latestDay.date
        snapshot = rebuilt
        selectedDate = DaySelection.afterRefresh(
            selected: selectedDate,
            previousLatest: previousLatest,
            dataDays: rebuilt.days.map(\.date),
            today: LocalDay.today
        )
    }

    private func persist() {
        let state = PersistedNoopState(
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
            vitalsTiles: vitalsTiles.map(\.rawValue),
            journalEnabled: journalEnabled,
            metersByDay: metersByDay,
            sessions: sessions,
            healthKit: healthKit,
            usesOwnAiKey: usesOwnAiKey
        )
        try? NoopPersistence.shared.saveState(state)
        backup.scheduleSync()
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
            tiles: TileSettings(tiles: vitalsTiles.map(\.rawValue), journalEnabled: journalEnabled),
            whoopDays: snapshot.mode == .synthetic ? nil : snapshot.days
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
        }
        if let workouts = data.workouts { sessions = workouts }
        if let journal = data.journal { journalEntries = journal }
        if let tiles = data.tiles {
            vitalsTiles = VitalsTile.visible(from: tiles.tiles)
            journalEnabled = tiles.journalEnabled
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
        statusDismissTask?.cancel()
        statusDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            self?.statusMessage = nil
        }
    }

    func showError(_ message: String) {
        statusMessage = nil
        errorMessage = message
        errorDismissTask?.cancel()
        errorDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.errorMessage = nil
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
