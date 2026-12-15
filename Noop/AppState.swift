import AuthenticationServices
import Foundation
import NoopCore
import Observation
import SwiftUI
import UIKit

enum NoopTab: Hashable {
    case overview, trends, journal, coach, settings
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
        case .missingCredentials: "Renseignez le Client ID et le Client Secret WHOOP dans Réglages."
        case .missingRefreshToken: "Jeton de rafraîchissement WHOOP manquant. Veuillez vous reconnecter."
        case .invalidAuthorizationURL: "URL d'autorisation WHOOP invalide."
        case .cancelled: "Connexion WHOOP annulée."
        case .stateMismatch: "Réponse OAuth invalide (state différent). Réessayez."
        case .missingCode: "Code d'autorisation WHOOP introuvable dans la réponse."
        case .providerError(let message): "WHOOP a refusé la connexion : \(message)"
        }
    }
}

// MARK: - AppState

@Observable
@MainActor
final class AppState {
    // MARK: Navigation & data
    var selectedTab: NoopTab = .overview
    var snapshot: DashboardSnapshot
    var selectedDate: String
    var coachMessages: [CoachMessage]

    // MARK: WHOOP 4.0 Bluetooth & coach memory
    var strapStatus: StrapLiveStatus = StrapLiveStatus()
    var discoveredStraps: [DiscoveredStrap] = []
    var coachMemory: [CoachMemoryItem] = []
    var bluetoothDataset: WhoopDataset?

    // MARK: Transient UI state
    var isSendingCoach: Bool = false
    var isSyncingWhoop: Bool = false
    var statusMessage: String?
    var errorMessage: String?

    // MARK: Settings
    var mode: DataMode
    var scenario: SyntheticScenario
    var aiProvider: AiProvider
    var aiModel: String
    var whoopClientId: String
    var whoopRedirectUri: String
    var whoopLastSyncedAt: Date?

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
        var journal = persisted.journal

        if let savedSynthetic = persisted.syntheticDataset {
            syntheticDataset = savedSynthetic
        } else {
            let generated = SyntheticWhoopGenerator.generate(scenario: scenario, seed: 42)
            syntheticDataset = generated.dataset
            if journal.isEmpty {
                journal = generated.journal
            }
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

        let storedBluetooth = Self.loadBluetoothDataset()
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
        self.coachMessages = persisted.coachMessages
        self.cachedAiApiKey = aiKey
        self.cachedWhoopClientSecret = clientSecret
        self.cachedWhoopTokens = tokens
        self.syntheticDataset = syntheticDataset
        self.liveDataset = live
        self.journalEntries = journal
        self.bluetoothDataset = storedBluetooth
        self.coachMemory = NoopSQLiteStore.shared.loadMemory()

        let activeDataset: WhoopDataset
        switch resolvedMode {
        case .live: activeDataset = live ?? syntheticDataset
        case .bluetooth: activeDataset = storedBluetooth ?? syntheticDataset
        case .synthetic: activeDataset = syntheticDataset
        }
        let initial = NoopAnalyticsEngine.buildSnapshot(
            dataset: activeDataset,
            journal: journal,
            scenario: scenario
        )
        self.snapshot = initial
        self.selectedDate = initial.latestDay.date
        self.strapStatus.totalStoredSamples = NoopSQLiteStore.shared.totalSampleCount()

        if persisted.syntheticDataset == nil {
            persist()
        }

        configureBluetoothCallbacks()

        if let tabOverride = env["NOOP_INITIAL_TAB"]?.lowercased() {
            switch tabOverride {
            case "overview": self.selectedTab = .overview
            case "trends": self.selectedTab = .trends
            case "journal": self.selectedTab = .journal
            case "coach": self.selectedTab = .coach
            case "settings": self.selectedTab = .settings
            default: break
            }
        }
    }

    // MARK: Computed

    var selectedDay: DaySummary {
        snapshot.days.first(where: { $0.date == selectedDate }) ?? snapshot.latestDay
    }

    var aiHasKey: Bool { cachedAiApiKey != nil }

    var aiDetectedProvider: AiProvider? {
        NoopCoachService.detectProvider(apiKey: cachedAiApiKey, preferred: aiProvider)
    }

    var aiKeyPreview: String? {
        NoopCoachService.maskedKeyPreview(cachedAiApiKey)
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
        guard snapshot.days.contains(where: { $0.date == date }) else { return }
        selectedDate = date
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
        journalEntries = generated.journal
        mode = .synthetic
        rebuildSnapshot()
        persist()
        showStatus("Scénario « \(scenario.titleFr) » généré")
    }

    func setDataMode(_ mode: DataMode) {
        if mode == .bluetooth {
            self.mode = .bluetooth
            refreshBluetoothDataset()
            if bluetoothDataset == nil {
                showStatus("En attente des premières données du bracelet — affichage synthétique en attendant")
            }
            persist()
            return
        }
        if mode == .live && liveDataset == nil {
            if whoopConnected {
                self.mode = .live
                Task { await syncWhoop() }
            } else {
                showError("Connectez d'abord votre WHOOP 4.0 dans Réglages.")
                return
            }
        } else {
            self.mode = mode
        }
        rebuildSnapshot()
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
        showStatus("Journal enregistré")
    }

    // MARK: Coach

    func sendCoachMessage(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSendingCoach else { return }

        let priorHistory = coachMessages
        coachMessages.append(CoachMessage(role: .user, content: trimmed))
        isSendingCoach = true
        defer { isSendingCoach = false }

        let reply = await coachService.reply(
            userMessage: trimmed,
            history: priorHistory,
            snapshot: snapshot,
            selectedDate: selectedDate,
            apiKey: cachedAiApiKey,
            provider: aiProvider,
            customModel: Self.nonEmpty(aiModel),
            athleteMemory: coachMemory
        )
        coachMessages.append(reply)
        persist()
    }

    func askCoachFromOverview(_ prompt: String) {
        selectedTab = .coach
        Task { await sendCoachMessage(prompt) }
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
            showStatus("Mémoire du coach mise à jour")
        } catch {
            showError("Impossible d'enregistrer la mémoire : \(error.localizedDescription)")
        }
    }

    func deleteCoachMemory(id: String) {
        do {
            try NoopSQLiteStore.shared.deleteMemoryItem(id: id)
            reloadCoachMemory()
        } catch {
            showError("Impossible de supprimer la mémoire : \(error.localizedDescription)")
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
        showStatus("Bracelet oublié")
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
                showError("Impossible d'enregistrer la clé dans le Keychain : \(error.localizedDescription)")
                return
            }
        }
        persist()
        showStatus("Réglages IA enregistrés")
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
            showError("Impossible d'enregistrer dans le Keychain : \(error.localizedDescription)")
            return
        }
        persist()
        showStatus("Identifiants WHOOP enregistrés")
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
            showError("WHOOP non connecté.")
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
            showStatus("Synchronisation WHOOP terminée")
        } catch {
            showError("Synchronisation WHOOP impossible : \(error.localizedDescription)")
        }
    }

    func disconnectWhoop() {
        KeychainStore.shared.delete(forKey: KeychainStore.Keys.whoopTokens)
        cachedWhoopTokens = nil
        liveDataset = nil
        whoopLastSyncedAt = nil
        mode = .synthetic
        rebuildSnapshot()
        persist()
        showStatus("WHOOP déconnecté")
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
            if status.state.isOnline { showStatus("Synchro du bracelet terminée") }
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
        bluetoothDataset = Self.loadBluetoothDataset()
        strapStatus.totalStoredSamples = NoopSQLiteStore.shared.totalSampleCount()
        if mode == .bluetooth {
            rebuildSnapshot()
        }
    }

    private func reloadCoachMemory() {
        coachMemory = NoopSQLiteStore.shared.loadMemory()
    }

    private static func loadBluetoothDataset() -> WhoopDataset? {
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
            weightKilogram: 75.4,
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
            dataset: dataset,
            journal: journalEntries,
            scenario: scenario
        )
        snapshot = rebuilt
        if !rebuilt.days.contains(where: { $0.date == selectedDate }) {
            selectedDate = rebuilt.latestDay.date
        }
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
            coachMessages: coachMessages
        )
        try? NoopPersistence.shared.saveState(state)
    }

    // MARK: - Private: banners

    private func showStatus(_ message: String) {
        errorMessage = nil
        statusMessage = message
        statusDismissTask?.cancel()
        statusDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            self?.statusMessage = nil
        }
    }

    private func showError(_ message: String) {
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
