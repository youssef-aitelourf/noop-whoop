import Foundation
import NoopCore

extension CoachHistory {
    private static let batch = 100

    /// Fetches what a new iPhone misses, then sends what the server does not have. Failures stay silent.
    func synchronize() {
        guard !isErasing else { return }
        guard syncing == nil else {
            needsAnotherPass = true
            return
        }
        syncing = Task {
            repeat {
                needsAnotherPass = false
                await pass()
            } while needsAnotherPass && !isErasing
            syncing = nil
        }
    }

    /// For a pull to refresh, which shows its spinner until the end.
    func synchronizeAndWait() async {
        synchronize()
        await syncing?.value
    }

    private func pass() async {
        await load()
        guard isLoaded else { return }
        guard let account = accountKey else {
            if !state.fetched.isEmpty {
                state.fetched = []
                saveState()
            }
            return
        }
        claimLines(for: account)
        guard !nutrition.needsPassword else { return }
        if !state.fetched.contains(account) {
            do {
                try await fetch(account)
                state.fetched.insert(account)
                saveState()
            } catch {
                // Tried again at the next pass.
            }
        }
        do {
            let pending = lines.filter {
                let id = $0.event.id.uuidString
                return $0.isExample != true && owner(of: $0) == account
                    && state.sent[id] == nil && !state.rejected.contains(id)
            }
            .map(\.event)
            for start in stride(from: 0, to: pending.count, by: Self.batch) {
                try await send(Array(pending[start ..< min(start + Self.batch, pending.count)]), to: account)
            }
        } catch {
            // The lines stay pending: offline, session over, server error or older server.
        }
    }

    private func fetch(_ account: String) async throws {
        var last: CoachLogEvent?
        var more = true
        while more, !isErasing {
            let before = last
            let page = try await nutrition.call { try await $0.coachLog(before: before, limit: 200) }
            guard accountKey == account else { throw CancellationError() }
            for event in page.events { state.sent[event.id.uuidString] = account }
            write(page.events.map { Line(owner: account, event: $0) })
            saveState()
            last = page.events.last
            more = page.more && last != nil
        }
    }

    /// One bad line makes the server refuse the whole batch: split it until that line is alone.
    private func send(_ events: [CoachLogEvent], to account: String) async throws {
        guard accountKey == account, !isErasing else { throw CancellationError() }
        do {
            try await nutrition.call { try await $0.appendCoachLog(events) }
            for event in events { state.sent[event.id.uuidString] = account }
        } catch NoopServerError.refused(let status, _) where status == 422 || status == 413 {
            if events.count == 1 {
                state.rejected.insert(events[0].id.uuidString)
            } else {
                let half = events.count / 2
                try await send(Array(events[..<half]), to: account)
                try await send(Array(events[half...]), to: account)
            }
        }
        saveState()
    }

    enum EraseError: LocalizedError {
        case notLoaded
        var errorDescription: String? {
            String(localized: "L'historique local n'est pas encore accessible. Déverrouille l'iPhone et réessaie.")
        }
    }

    /// The connected account only. The server first: when it cannot be reached, nothing is erased anywhere.
    func erase() async throws {
        isErasing = true
        defer { isErasing = false }
        await syncing?.value
        await load()
        guard isLoaded else { throw EraseError.notLoaded }
        let account = accountKey
        if account != nil {
            do {
                try await nutrition.call { try await $0.deleteCoachLog() }
            } catch NoopServerError.refused(status: 404, _) {
                // An older server keeps no history.
            }
        }
        removeLines(of: account)
    }
}
