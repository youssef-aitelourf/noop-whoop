import Foundation
import NoopCore
import Observation

/// The day scores computed by Vigie. The last good answer is kept on disk, with its account, so that it
/// still shows without a network. The iPhone's own calculation stays the offline fallback (`ServerDays.choose`).
@Observable
@MainActor
final class ServerDaysStore {
    /// Vigie's address, set at build time (`VIGIE_URL`). Nil: Vigie is never asked, the days are always offline.
    let baseURL: URL?
    /// A request, or its retries, is running: the days on screen stay as they were chosen before it.
    @ObservationIgnored private(set) var isFetching = false

    /// Called after each answer, and once the request and its retries are over: the days are chosen again.
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private let nutrition: NutritionStore
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var kept: (account: NutritionStore.Account, response: ServerDaysResponse)?
    /// Its file could not be read (before the first unlock): read again later, never written over meanwhile.
    @ObservationIgnored private var isUnreadable = false
    /// Its file could not be understood: whose it was is unknown, so it leaves at the next change of account.
    @ObservationIgnored private var wasCorrupt = false
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Which request is the current one: a cancelled one no longer changes anything.
    @ObservationIgnored private var generation = 0
    /// Writes and removals reach the disk in the order they were asked for.
    @ObservationIgnored private let disk = DispatchQueue(label: "com.youssefaitelourf.noop.server-days", qos: .utility)

    /// `stale: true`: Vigie is still computing. Asked again after these, then not before the next trigger.
    static let retryDelays: [Duration] = [.seconds(10), .seconds(30), .seconds(60)]

    private struct Saved: Codable {
        let account: NutritionStore.Account
        let response: Data
    }

    init(
        nutrition: NutritionStore,
        baseURL: URL? = ServerDaysStore.configuredURL,
        file: URL = NoopPersistence.shared.fileURL.deletingLastPathComponent().appending(path: "server-days.json")
    ) {
        self.nutrition = nutrition
        self.baseURL = baseURL
        self.file = file
        reload()
    }

    private func reload() {
        let read = StoredFile.read(at: file) { data -> (NutritionStore.Account, ServerDaysResponse) in
            let saved = try JSONDecoder().decode(Saved.self, from: data)
            return (saved.account, try ServerDaysResponse.decode(saved.response))
        }
        isUnreadable = read.isUnreadable
        if read.isCorrupt { wasCorrupt = true }
        if let value = read.value { kept = (account: value.0, response: value.1) }
    }

    /// Once the iPhone is unlocked, the file kept before can be read.
    @discardableResult
    func reloadIfUnreadable() -> Bool {
        guard isUnreadable else { return false }
        let newer = kept
        reload()
        // An answer received meanwhile is newer than the file.
        if let newer { kept = newer }
        return !isUnreadable
    }

    /// The last good answer, only for the account it was given to.
    var response: ServerDaysResponse? {
        guard let kept, kept.account == nutrition.account else { return nil }
        return kept.response
    }

    /// Signed out, another account, or a kept file that could not be understood: the days of the previous
    /// account, and the copies of a corrupt file, leave the iPhone (`ServerDays.forgetsKept`). A request on
    /// its way no longer counts.
    func accountChanged() {
        guard ServerDays.forgetsKept(
            kept: kept?.account, current: nutrition.account, wasCorrupt: wasCorrupt,
            accountUnreadable: nutrition.isUnreadable
        ) else { return }
        kept = nil
        isUnreadable = false
        wasCorrupt = false
        task?.cancel()
        task = nil
        generation += 1
        isFetching = false
        let file = file
        disk.async { StoredFile<ServerDaysResponse>.remove(at: file) }
    }

    /// After an upload of strap files, when the app comes back and when the account changes:
    /// the last `ServerDays.windowDays` days.
    func refresh() {
        reloadIfUnreadable()
        guard let baseURL, nutrition.isConnected, !nutrition.needsPassword else { return }
        task?.cancel()
        generation += 1
        let current = generation
        isFetching = true
        task = Task { [weak self] in
            await self?.fetch(from: baseURL)
            self?.finish(current)
        }
    }

    private func finish(_ request: Int) {
        guard request == generation else { return }
        isFetching = false
        onChange()
    }

    private func fetch(from baseURL: URL) async {
        for attempt in 0...Self.retryDelays.count {
            guard !Task.isCancelled, let account = nutrition.account,
                  let client = nutrition.vigieClient(baseURL: baseURL)
            else { return }
            let range = ServerDays.range(today: LocalDay.today)
            let answer: ServerDaysResponse
            do {
                answer = try await client.days(from: range.from, to: range.to)
            } catch {
                // Offline, or refused: what is kept stays, and the choice at the end says how old it is.
                return
            }
            // Signed out, or another account, while the answer was on its way.
            guard !Task.isCancelled, nutrition.account == account else { return }
            if answer.days != nil { keep(answer, for: account) }
            guard answer.stale, attempt < Self.retryDelays.count else { return }
            onChange()
            try? await Task.sleep(for: Self.retryDelays[attempt])
        }
    }

    private func keep(_ answer: ServerDaysResponse, for account: NutritionStore.Account) {
        kept = (account, answer)
        guard !isUnreadable, let data = try? answer.encoded(),
              let encoded = try? JSONEncoder().encode(Saved(account: account, response: data))
        else { return }
        let file = file
        disk.async {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? encoded.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    /// `VigieDefaultURL` of Info.plist. Debug builds also take `-NoopVigieURL http://localhost:…` (UI tests).
    static var configuredURL: URL? {
        #if DEBUG
        if let address = UserDefaults.standard.string(forKey: "NoopVigieURL"), !address.isEmpty {
            return NoopServerClient.baseURL(from: address)
        }
        #endif
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "VigieDefaultURL") as? String else { return nil }
        let address = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty, !address.hasPrefix("$(") else { return nil }
        return NoopServerClient.baseURL(from: address)
    }
}
