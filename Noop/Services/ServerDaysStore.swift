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
    private(set) var isFetching = false

    /// Called after each answer or failure: the days on screen are chosen again.
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private let nutrition: NutritionStore
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var kept: (account: NutritionStore.Account, response: ServerDaysResponse)?
    @ObservationIgnored private var task: Task<Void, Never>?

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
        let saved = StoredFile.read(at: file) { data -> (NutritionStore.Account, ServerDaysResponse) in
            let saved = try JSONDecoder().decode(Saved.self, from: data)
            return (saved.account, try ServerDaysResponse.decode(saved.response))
        }
        kept = saved.value.map { (account: $0.0, response: $0.1) }
    }

    /// The last good answer, only for the account it was given to.
    var response: ServerDaysResponse? {
        guard let kept, kept.account == nutrition.account else { return nil }
        return kept.response
    }

    /// After an upload of raw files and when the app comes back: the last `ServerDays.windowDays` days.
    func refresh() {
        guard let baseURL, nutrition.isConnected, !nutrition.needsPassword else { return }
        task?.cancel()
        task = Task { [weak self] in await self?.fetch(from: baseURL) }
    }

    private func fetch(from baseURL: URL) async {
        isFetching = true
        defer { isFetching = false }
        for attempt in 0...Self.retryDelays.count {
            guard !Task.isCancelled, let account = nutrition.account,
                  let client = nutrition.vigieClient(baseURL: baseURL)
            else { return }
            let range = ServerDays.range(today: LocalDay.today)
            let answer: ServerDaysResponse
            do {
                answer = try await client.days(from: range.from, to: range.to)
            } catch {
                // Offline, or refused: what is kept stays, and the choice says how old it is.
                if !(error is CancellationError) { onChange() }
                return
            }
            // Signed out, or another account, while the answer was on its way.
            guard !Task.isCancelled, nutrition.account == account else { return }
            if answer.days != nil { keep(answer, for: account) }
            onChange()
            guard answer.stale, attempt < Self.retryDelays.count else { return }
            try? await Task.sleep(for: Self.retryDelays[attempt])
        }
    }

    private func keep(_ answer: ServerDaysResponse, for account: NutritionStore.Account) {
        guard let data = try? answer.encoded(), let encoded = try? JSONEncoder().encode(Saved(account: account, response: data))
        else { return }
        kept = (account, answer)
        let file = file
        Task.detached(priority: .utility) {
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
