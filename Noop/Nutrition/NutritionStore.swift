import Foundation
import NoopCore
import Observation

/// The Noop account and everything the server owns: meals, favorites, goals and profile.
/// The iPhone keeps the last days it opened, to read them without a network.
@Observable
@MainActor
final class NutritionStore {
    struct Account: Codable, Equatable {
        let serverURL: URL
        let email: String
    }

    enum SetupStep: Int, CaseIterable {
        case login, profile, goals, steps
    }

    private(set) var account: Account?
    private(set) var profile: BodyProfile?
    private(set) var goals: [NutritionGoal] = []
    private(set) var days: [String: NutritionDay] = [:]
    /// The totals of days that were never opened, for the charts of the home cards. Kept in memory only.
    private(set) var totals: [String: NutritionDayTotals] = [:]
    private(set) var favorites: [Food] = []

    /// The session has ended: the password is needed again, nothing is erased.
    private(set) var needsPassword = false
    private(set) var isOffline = false
    private(set) var setupPostponed = false
    private var stepsAsked = false
    /// Its file cannot be read yet (locked iPhone): this is not a signed-out account, and nothing is written.
    private(set) var isUnreadable = false
    /// Its file was damaged: the account has to be connected again.
    private(set) var wasCorrupt = false

    var selectedDate = LocalDay.today
    private var today = LocalDay.today

    /// Lets the data copy clean up after an account, whichever screen signs out.
    @ObservationIgnored var onAccountClosed: () -> Void = {}
    @ObservationIgnored var onEntrySaved: (NutritionEntry) -> Void = { _ in }
    @ObservationIgnored var onEntryDeleted: (UUID) -> Void = { _ in }
    @ObservationIgnored private var token: String?
    @ObservationIgnored private let file: URL
    /// One request per day at a time.
    @ObservationIgnored private var loadingDays: [String: Task<Void, Error>] = [:]

    private static let keptDays = 14

    init(file: URL = NoopPersistence.shared.fileURL.deletingLastPathComponent().appending(path: "nutrition.json")) {
        self.file = file
        reload()
    }

    /// Also called once an unreadable file can be read.
    func reload() {
        let read = StoredFile.read(at: file) { try JSONDecoder().decode(Saved.self, from: $0) }
        isUnreadable = read.isUnreadable
        wasCorrupt = read.isCorrupt
        // The copy is kept: a clean file, so that the damage is reported once.
        if read.isCorrupt { save() }
        guard let saved = read.value else { return }
        account = saved.account
        profile = saved.profile
        goals = saved.goals ?? []
        days = saved.days ?? [:]
        setupPostponed = saved.setupPostponed ?? false
        stepsAsked = saved.stepsAsked ?? false
        // The token can be read whenever this file can: both open at the first unlock.
        if account != nil {
            token = KeychainStore.shared.read(forKey: KeychainStore.Keys.serverToken)
            needsPassword = token == nil
        }
    }

    // MARK: Account

    var isConnected: Bool { account != nil }

    /// First thing still missing, nil when everything is set up.
    var nextSetupStep: SetupStep? {
        if account == nil { return .login }
        if profile == nil { return .profile }
        if goals.isEmpty { return .goals }
        if !stepsAsked, StepCounter.isAvailable, !StepCounter.isAuthorized, !StepCounter.isDenied { return .steps }
        return nil
    }

    /// Whether the setup screen opens by itself.
    var shouldOfferSetup: Bool { !isUnreadable && nextSetupStep != nil && !setupPostponed }

    func postponeSetup() {
        setupPostponed = true
        save()
    }

    func markStepsAsked() {
        stepsAsked = true
        save()
    }

    /// Also used to enter the password again. Nothing changes unless the whole connection succeeds.
    func login(address: String, email: String, password: String) async throws {
        guard let url = NoopServerClient.baseURL(from: address) else { throw NoopServerError.invalidAddress }
        let session = try await NoopServerClient(baseURL: url).login(email: email, password: password)
        let client = NoopServerClient(baseURL: url, token: session.token)
        async let profile = client.profile()
        async let goals = client.goals()
        async let favorites = client.favorites()
        let loaded = try await (profile: profile, goals: goals, favorites: favorites)

        try KeychainStore.shared.save(session.token, forKey: KeychainStore.Keys.serverToken)
        let newAccount = Account(serverURL: url, email: session.email)
        if newAccount != account {
            days = [:]
            totals = [:]
            loadingDays = [:]
            onAccountClosed()
        }
        token = session.token
        account = newAccount
        self.profile = loaded.profile
        self.goals = loaded.goals
        self.favorites = loaded.favorites
        needsPassword = false
        isOffline = false
        setupPostponed = false
        save()
    }

    /// Erases what belongs to the account on this iPhone. The server is told if it can be reached.
    func logout() {
        if let client {
            Task { try? await client.logout() }
        }
        onAccountClosed()
        KeychainStore.shared.delete(forKey: KeychainStore.Keys.serverToken)
        token = nil
        account = nil
        profile = nil
        goals = []
        days = [:]
        totals = [:]
        loadingDays = [:]
        favorites = []
        needsPassword = false
        isOffline = false
        setupPostponed = true
        save()
    }

    // MARK: Days

    var selectedDay: NutritionDay { days[selectedDate] ?? NutritionDay(date: selectedDate) }

    /// False while a day has never been loaded: its zeros mean nothing yet.
    var isSelectedDayKnown: Bool { days[selectedDate] != nil }

    func goal(on date: String) -> NutritionGoal? { NutritionGoal.applying(on: date, from: goals) }

    /// The goal a day is shown against: what the account says, else what came with the day.
    func shownGoal(on date: String) -> NutritionGoal? {
        goal(on: date) ?? days[date]?.goal ?? totals[date]?.goal
    }

    /// What was eaten on a day. Nil without an entry, or when the day is not known here.
    func eaten(on date: String) -> Nutrients? {
        if let day = days[date] { return day.entries.isEmpty ? nil : day.totals }
        guard let day = totals[date], day.entryCount > 0 else { return nil }
        return day.totals
    }

    var canGoToNextDay: Bool { selectedDate < LocalDay.today }

    func moveSelectedDay(by offset: Int) {
        guard let date = Self.date(selectedDate, movedBy: offset), date <= LocalDay.today else { return }
        selectedDate = date
    }

    func goToToday() {
        today = LocalDay.today
        selectedDate = today
    }

    /// Someone looking at today follows it past midnight.
    func refreshToday() {
        let current = LocalDay.today
        if selectedDate == today { selectedDate = current }
        today = current
    }

    /// Refreshes profile, goals, and favorites from the server. Failures stay silent.
    func refreshAccountState() async {
        guard isConnected, !needsPassword else { return }
        do {
            let loaded = try await call { client in
                async let loadedProfile = client.profile()
                async let loadedGoals = client.goals()
                async let loadedFavorites = client.favorites()
                return try await (profile: loadedProfile, goals: loadedGoals, favorites: loadedFavorites)
            }
            profile = loaded.profile
            goals = loaded.goals
            favorites = loaded.favorites
            save()
        } catch {
            // Keep cached values offline.
        }
    }

    func loadDay(_ date: String) async throws {
        if let running = loadingDays[date] { return try await running.value }
        let request = Task {
            let loaded = try await call { try await $0.day(date) }
            days[date] = loaded
            save()
        }
        loadingDays[date] = request
        defer { if loadingDays[date] == request { loadingDays[date] = nil } }
        try await request.value
    }

    /// The totals of the `count` days ending at `end`. Without a network, what is known stays.
    func loadTotals(ending end: String, count: Int) async {
        guard isConnected, !needsPassword, let first = Self.date(end, movedBy: 1 - count),
              let loaded = try? await call({ try await $0.days(from: first, to: end) })
        else { return }
        for day in loaded { totals[day.date] = day }
    }

    /// Totals of the last days for the coach, oldest first.
    func recentTotals(count: Int = 7) async throws -> [NutritionDayTotals] {
        let last = LocalDay.today
        guard let first = Self.date(last, movedBy: 1 - count) else { return [] }
        return try await call { try await $0.days(from: first, to: last) }
    }

    static func date(_ key: String, movedBy offset: Int) -> String? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let date = try? Date(key, strategy: .iso8601.year().month().day()),
              let moved = calendar.date(byAdding: .day, value: offset, to: date)
        else { return nil }
        return LocalDay.key(for: moved, timeZone: .gmt)
    }

    // MARK: Meals

    /// The only entry point for adding a food. Sending the same draft again never adds it twice.
    @discardableResult
    func add(_ draft: EntryDraft) async throws -> NutritionEntry {
        let entry = try await call { try await $0.add(draft) }
        loadingDays = [:]
        await place(entry)
        onEntrySaved(entry)
        return entry
    }

    func update(_ entry: NutritionEntry, with patch: EntryPatch) async throws {
        let changed = try await call { try await $0.update(entry: entry.id, with: patch) }
        loadingDays = [:]
        if changed.date != entry.date, let previous = days[entry.date] {
            days[entry.date] = previous.removing(entry.id)
            save()
        }
        await place(changed)
        onEntrySaved(changed)
    }

    func delete(_ entry: NutritionEntry) async throws {
        do {
            try await call { try await $0.delete(entry: entry.id) }
        } catch NoopServerError.refused(status: 404, _) {
            // Already deleted, by a first try whose answer was lost.
        }
        loadingDays = [:]
        days[entry.date] = days[entry.date]?.removing(entry.id)
        save()
        onEntryDeleted(entry.id)
    }

    private func place(_ entry: NutritionEntry) async {
        if let day = days[entry.date] {
            days[entry.date] = day.replacing(entry)
            save()
        } else {
            // The entry is saved: failing to read the rest of the day back is not an error.
            try? await loadDay(entry.date)
        }
    }

    // MARK: Foods

    func search(_ text: String) async throws -> [Food] {
        try await call { try await $0.searchFoods(text) }
    }

    func food(id: String) async throws -> Food {
        try await call { try await $0.food(id: id) }
    }

    func food(barcode: String) async throws -> Food? {
        try await call { try await $0.food(barcode: barcode) }
    }

    func saveCustomFood(_ draft: CustomFoodDraft) async throws -> Food {
        try await call { try await $0.save(draft) }
    }

    func deleteCustomFood(id: String) async throws {
        try await call { try await $0.deleteCustomFood(id: id) }
        favorites.removeAll { $0.id == id }
    }

    func recentFoods() async throws -> [RecentFood] {
        try await call { try await $0.recentFoods() }
    }

    func loadFavorites() async throws {
        favorites = try await call { try await $0.favorites() }
    }

    func isFavorite(_ foodId: String) -> Bool {
        favorites.contains { $0.id == foodId }
    }

    func setFavorite(_ isFavorite: Bool, food: Food) async throws {
        try await call { try await $0.setFavorite(isFavorite, foodId: food.id) }
        favorites.removeAll { $0.id == food.id }
        if isFavorite { favorites.insert(food, at: 0) }
    }

    /// Saves nothing: the user accepts the proposal first.
    func parse(_ text: String, meal: Meal?, correcting current: [ProposedFood] = []) async throws -> FoodProposal {
        let time = Date().formatted(Date.VerbatimFormatStyle(
            format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
            timeZone: .current, calendar: Calendar(identifier: .gregorian)
        ))
        return try await call {
            try await $0.parse(text, meal: meal, localTime: time, current: current.map(ProposalContext.init))
        }
    }

    // MARK: Voice

    /// Nil without a usable account: dictation then stays with Apple.
    func voice(for purpose: VoicePurpose) -> Dictation.Transcriber? {
        guard isConnected, !needsPassword else { return nil }
        return { audio in
            try await self.call { try await $0.transcribe(audio, purpose: purpose, language: AppLanguage.current) }
        }
    }

    // MARK: Profile and goals

    func saveProfile(_ profile: BodyProfile) async throws {
        self.profile = try await call { try await $0.save(profile) }
        save()
    }

    /// Applies from today: past days keep the goal they had.
    func saveGoal(_ targets: MacroTargets) async throws {
        let goal = try await call { try await $0.save(targets, from: LocalDay.today) }
        goals = (goals.filter { $0.startDate != goal.startDate } + [goal]).sorted { $0.startDate < $1.startDate }
        loadingDays = [:]
        // The days kept here carry their goal: the screens and the coach must see the new one.
        for (date, day) in days where date >= goal.startDate {
            days[date] = NutritionDay(date: date, entries: day.entries, goal: self.goal(on: date))
        }
        save()
    }

    // MARK: Requests

    var client: NoopServerClient? {
        guard let account, let token else { return nil }
        return NoopServerClient(baseURL: account.serverURL, token: token)
    }

    /// Vigie checks this account's token with the server: it has no account of its own.
    func vigieClient(baseURL: URL) -> VigieClient? {
        guard account != nil, let token else { return nil }
        return VigieClient(baseURL: baseURL, token: token)
    }

    /// Every request goes through here, so the offline and expired states are always right.
    func call<Answer: Sendable>(
        _ request: @Sendable (NoopServerClient) async throws -> Answer
    ) async throws -> Answer {
        guard let client, let usedToken = token else {
            throw NoopServerError.unauthorized(String(localized: "Connecte-toi à ton compte Vigie."))
        }
        do {
            let answer = try await request(client)
            // Signed out, or signed in again, while the answer was on its way.
            guard token == usedToken else { throw CancellationError() }
            isOffline = false
            return answer
        } catch let error as NoopServerError where token == usedToken {
            switch error {
            case .offline: isOffline = true
            case .unauthorized: needsPassword = true
            default: isOffline = false
            }
            throw error
        }
    }

    // MARK: Saving

    private struct Saved: Codable {
        var account: Account?
        var profile: BodyProfile?
        var goals: [NutritionGoal]?
        var days: [String: NutritionDay]?
        var setupPostponed: Bool?
        var stepsAsked: Bool?
    }

    private func save() {
        guard !isUnreadable else { return }
        for date in days.keys.sorted().dropLast(Self.keptDays) where date != selectedDate { days[date] = nil }
        let saved = Saved(
            account: account, profile: profile, goals: goals, days: days,
            setupPostponed: setupPostponed, stepsAsked: stepsAsked
        )
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
