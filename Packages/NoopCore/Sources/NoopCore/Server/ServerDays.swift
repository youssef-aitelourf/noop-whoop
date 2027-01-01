import Foundation

/// Where the days on screen were computed.
public enum DaysOrigin: Equatable, Sendable {
    /// By Vigie, at that time.
    case server(computedAt: Date)
    /// By this iPhone, with the frozen Swift copy of the calculation.
    case offline
}

/// Vigie's answer to `GET /api/v1/days`. `days` is exactly the app's own `whoop_days` format, journal null.
/// `days: null, stale: true`: the first computation is still running, ask again later.
public struct ServerDaysResponse: Codable, Equatable, Sendable {
    public let days: [DaySummary]?
    public let computedAt: Date?
    public let algoVersion: String?
    public let stale: Bool

    private enum CodingKeys: String, CodingKey {
        case days
        case computedAt = "computed_at"
        case algoVersion = "algo_version"
        case stale
    }

    public init(days: [DaySummary]?, computedAt: Date?, algoVersion: String?, stale: Bool) {
        self.days = days
        self.computedAt = computedAt
        self.algoVersion = algoVersion
        self.stale = stale
    }

    /// The keys inside the days are the app's own: they are not converted.
    public static func decode(_ data: Data) throws -> ServerDaysResponse {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom(NoopServerClient.decodeDate)
        return try decoder.decode(ServerDaysResponse.self, from: data)
    }

    /// As kept on disk: read back by `decode`, fractions of a second included.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        return try encoder.encode(self)
    }
}

public enum ServerDays {
    /// What Vigie gives at most in one answer, today included.
    public static let windowDays = 35

    /// The last `windowDays` days, ending `today` (YYYY-MM-DD).
    public static func range(today: String) -> (from: String, to: String) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = today.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let first = calendar.date(byAdding: .day, value: 1 - windowDays, to: day)
        else { return (today, today) }
        let components = calendar.dateComponents([.year, .month, .day], from: first)
        return (String(format: "%04d-%02d-%02d", components.year!, components.month!, components.day!), today)
    }

    /// Vigie writes `computed_at` in whole seconds, with its own clock.
    public static let clockTolerance: TimeInterval = 2

    /// The strap upload the server's days are compared with. While files are being sent, it stays the one of
    /// before: Vigie is only asked once they have all left.
    public static func comparedUpload(settled: Date?, latest: Date?, isBusy: Bool) -> Date? {
        isBusy ? settled : latest
    }

    /// The server's days when it has some, computed after the last upload of strap files, the only ones Vigie
    /// computes from (`clockTolerance` allowed; no upload yet counts as after), and when they reach the iPhone's
    /// latest day. Otherwise the iPhone's own days, all of them, marked offline: exactly as before Vigie.
    /// With the server's days, the days older than its first one come from the iPhone, and every day keeps the
    /// journal written on this iPhone.
    public static func choose(
        server: ServerDaysResponse?, local: [DaySummary], lastUploadAt: Date?
    ) -> (days: [DaySummary], origin: DaysOrigin) {
        guard let server, let serverDays = server.days,
              let first = serverDays.map(\.date).min(), let last = serverDays.map(\.date).max(),
              let computedAt = server.computedAt,
              lastUploadAt.map({ computedAt >= $0.addingTimeInterval(-clockTolerance) }) ?? true,
              // A day the iPhone has and Vigie has not computed yet is never hidden.
              local.allSatisfy({ $0.date <= last }),
              // Without any strap file Vigie answers today's empty day only: that is not a computation.
              serverDays.contains(where: \.hasMeasurement)
        else { return (local, .offline) }
        var journals: [String: JournalEntry] = [:]
        for day in local {
            if let journal = day.journal, journals[day.date] == nil { journals[day.date] = journal }
        }
        let older = local.filter { $0.date < first }
        let computed = serverDays.map { $0.replacingJournal(journals[$0.date]) }
        return ((older + computed).sorted { $0.date < $1.date }, .server(computedAt: computedAt))
    }

    /// Whether the days kept for an account leave the iPhone, once the account has changed: signed out, another
    /// account, or a kept file that could not be understood. Never while the account itself cannot be read.
    public static func forgetsKept<Account: Equatable>(
        kept: Account?, current: Account?, wasCorrupt: Bool, accountUnreadable: Bool
    ) -> Bool {
        guard !accountUnreadable else { return false }
        guard let current, !wasCorrupt else { return true }
        return kept.map { $0 != current } ?? false
    }
}

private extension DaySummary {
    /// Anything the strap measured that day.
    var hasMeasurement: Bool {
        cycle != nil || recovery != nil || sleep != nil || !naps.isEmpty || !workouts.isEmpty
    }

    func replacingJournal(_ journal: JournalEntry?) -> DaySummary {
        DaySummary(
            date: date, cycleId: cycleId, recovery: recovery, cycle: cycle, sleep: sleep, naps: naps,
            workouts: workouts, journal: journal, recoveryZone: recoveryZone, strainTarget: strainTarget,
            sleepDurationMilli: sleepDurationMilli, sleepNeededMilli: sleepNeededMilli,
            sleepDebtMilli: sleepDebtMilli, caloriesBurned: caloriesBurned
        )
    }
}

/// The small line under the rings: « Calculé à 13 h 12 », « Calculé le 31 déc. à 08 h 05 » or « Calcul hors ligne ».
public enum CalculationStamp: Equatable, Sendable {
    /// `day` is nil when the computation is from today.
    case computed(day: String?, time: String)
    case offline

    public init(origin: DaysOrigin, now: Date, language: AppLanguage, timeZone: TimeZone = .current) {
        guard case .server(let computedAt) = origin else {
            self = .offline
            return
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let locale = language.locale
        let time: String
        switch language {
        case .french:
            let parts = calendar.dateComponents([.hour, .minute], from: computedAt)
            time = String(format: "%02d h %02d", parts.hour ?? 0, parts.minute ?? 0)
        case .english:
            time = computedAt.formatted(
                Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone).hour().minute()
            )
        }
        let day = calendar.isDate(computedAt, inSameDayAs: now)
            ? nil
            : computedAt.formatted(
                Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone).day().month(.abbreviated)
            )
        self = .computed(day: day, time: time)
    }
}

/// Calls to Vigie, with the Socle token the app already has. Vigie checks it with Socle.
public struct VigieClient: Sendable {
    public let baseURL: URL
    private let token: String
    private let session: URLSession

    public init(baseURL: URL, token: String, session: URLSession = NoopServerClient.privateSession) {
        self.baseURL = baseURL
        self.token = token
        self.session = session
    }

    /// At most `ServerDays.windowDays` days, both ends included. Nothing of the answer is logged.
    public func days(from first: String, to last: String) async throws -> ServerDaysResponse {
        var url = baseURL.appending(path: "api").appending(path: "v1").appending(path: "days")
        url.append(queryItems: [URLQueryItem(name: "from", value: first), URLQueryItem(name: "to", value: last)])
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let answer: (data: Data, response: URLResponse)
        do {
            answer = try await session.data(for: request, delegate: RedirectRefusal())
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw NoopServerError.offline
        }
        guard let status = (answer.response as? HTTPURLResponse)?.statusCode else {
            throw NoopServerError.unexpectedAnswer
        }
        guard (200..<300).contains(status) else {
            throw NoopServerClient.failure(status: status, body: answer.data)
        }
        do {
            return try ServerDaysResponse.decode(answer.data)
        } catch {
            throw NoopServerError.unexpectedAnswer
        }
    }
}
