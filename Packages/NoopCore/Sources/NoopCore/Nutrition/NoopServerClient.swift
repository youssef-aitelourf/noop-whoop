import Foundation

public enum NoopServerError: LocalizedError, Equatable, Sendable {
    case invalidAddress
    case offline
    /// The session has ended, or the e-mail and password do not match.
    case unauthorized(String)
    case refused(status: Int, message: String)
    case unexpectedAnswer

    public var errorDescription: String? {
        switch self {
        case .invalidAddress: coreText("Adresse invalide. Exemple : noop.example.com")
        case .offline: coreText("Serveur injoignable. Vérifie ta connexion, puis réessaie.")
        case .unauthorized(let message), .refused(_, let message): ServerMessage.localized(message)
        case .unexpectedAnswer: coreText("Le serveur a répondu quelque chose d'inattendu.")
        }
    }
}

public struct ServerSession: Codable, Equatable, Sendable {
    public let token: String
    public let expiresAt: Date
    public let email: String
}

/// A block of iPhone data kept on the server. The server stores it without reading it.
public struct BackupBlock<Content: Codable & Sendable>: Codable, Sendable {
    public let updatedAt: Date
    public let schemaVersion: Int
    public let data: Content

    // Written out because the keys inside `data` must not be converted.
    private enum CodingKeys: String, CodingKey {
        case updatedAt = "updated_at"
        case schemaVersion = "schema_version"
        case data
    }

    public init(updatedAt: Date, schemaVersion: Int, data: Content) {
        self.updatedAt = updatedAt
        self.schemaVersion = schemaVersion
        self.data = data
    }
}

public struct BackupBlockInfo: Codable, Equatable, Sendable {
    public let block: String
    public let updatedAt: Date
    public let size: Int
}

/// What a recording is about.
public enum VoicePurpose: String, Encodable, Sendable {
    case meal, coach
}

/// Calls to the user's own Noop server.
public struct NoopServerClient: Sendable {
    public let baseURL: URL
    private let token: String?
    private let session: URLSession

    public init(baseURL: URL, token: String? = nil, session: URLSession = NoopServerClient.privateSession) {
        self.baseURL = baseURL
        self.token = token
        self.session = session
    }

    /// Keeps no cookie and writes no answer to disk.
    public static let privateSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration)
    }()

    /// Accepts "noop.example.com" as well as a full address. Only a server on this machine may do without HTTPS.
    public static func baseURL(from text: String) -> URL? {
        var address = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty else { return nil }
        if !address.contains("://") { address = "https://" + address }
        guard var parts = URLComponents(string: address), let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil
        else { return nil }
        let isLocal = host == "localhost" || host == "127.0.0.1"
        guard parts.scheme == "https" || (parts.scheme == "http" && isLocal) else { return nil }
        guard isLocal || host.contains(".") else { return nil }
        parts.host = host
        parts.path = ""
        parts.query = nil
        parts.fragment = nil
        return parts.url
    }

    // MARK: Account

    public func login(email: String, password: String) async throws -> ServerSession {
        try await send("POST", ["auth", "login"], body: ["email": email, "password": password])
    }

    public func logout() async throws {
        try await sendIgnoringAnswer("POST", ["auth", "logout"])
    }

    // MARK: Raw data

    /// Returns once the server has the whole file on its disk. Sending it twice changes nothing.
    public func sendRaw(_ file: RawFile, content: Data) async throws {
        let query = [
            "lane": file.lane.rawValue, "started_ms": String(file.startedMs), "ended_ms": String(file.endedMs),
            "records": String(file.records),
        ]
        _ = try await data(
            "PUT", ["raw", file.sha256], query: query, body: content, timeout: 120, contentType: "application/octet-stream"
        )
    }

    // MARK: Profile and goals

    /// Nil until the profile has been filled in.
    public func profile() async throws -> BodyProfile? {
        do {
            return try await send("GET", ["profile"])
        } catch NoopServerError.refused(status: 404, _) {
            return nil
        }
    }

    public func save(_ profile: BodyProfile) async throws -> BodyProfile {
        try await send("PUT", ["profile"], body: profile)
    }

    public func goals() async throws -> [NutritionGoal] {
        try await send("GET", ["goals"])
    }

    public func save(_ targets: MacroTargets, from startDate: String) async throws -> NutritionGoal {
        struct Body: Encodable {
            let protein: Double, netCarbs: Double, fat: Double, startDate: String
        }
        return try await send("PUT", ["goals"], body: Body(
            protein: targets.protein, netCarbs: targets.netCarbs, fat: targets.fat, startDate: startDate
        ))
    }

    // MARK: Foods

    public func searchFoods(_ text: String, limit: Int = 40) async throws -> [Food] {
        try await send("GET", ["foods", "search"], query: ["q": text, "limit": String(limit)])
    }

    public func food(id: String) async throws -> Food {
        try await send("GET", ["foods", id])
    }

    /// Nil when neither the food base nor the user's own products have this barcode.
    public func food(barcode: String) async throws -> Food? {
        do {
            return try await send("GET", ["foods", "barcode", barcode])
        } catch NoopServerError.refused(status: 404, _) {
            return nil
        }
    }

    public func save(_ draft: CustomFoodDraft) async throws -> Food {
        try await send("PUT", ["custom-foods"], body: draft)
    }

    public func deleteCustomFood(id: String) async throws {
        try await sendIgnoringAnswer("DELETE", ["custom-foods", id])
    }

    public func recentFoods() async throws -> [RecentFood] {
        try await send("GET", ["foods", "recent"])
    }

    public func favorites() async throws -> [Food] {
        try await send("GET", ["favorites"])
    }

    public func setFavorite(_ isFavorite: Bool, foodId: String) async throws {
        try await sendIgnoringAnswer(isFavorite ? "PUT" : "DELETE", ["favorites", foodId])
    }

    // MARK: Meals

    public func day(_ date: String) async throws -> NutritionDay {
        try await send("GET", ["days", date])
    }

    public func days(from first: String, to last: String) async throws -> [NutritionDayTotals] {
        try await send("GET", ["days"], query: ["from": first, "to": last])
    }

    public func add(_ draft: EntryDraft) async throws -> NutritionEntry {
        try await send("POST", ["entries"], body: draft)
    }

    public func update(entry id: UUID, with patch: EntryPatch) async throws -> NutritionEntry {
        try await send("PATCH", ["entries", id.uuidString.lowercased()], body: patch)
    }

    public func delete(entry id: UUID) async throws {
        try await sendIgnoringAnswer("DELETE", ["entries", id.uuidString.lowercased()])
    }

    /// Understands a sentence. Saves nothing. `current` is the proposal being corrected.
    public func parse(
        _ text: String, meal: Meal?, localTime: String, current: [ProposalContext]
    ) async throws -> FoodProposal {
        struct Body: Encodable {
            let text: String, meal: Meal?, localTime: String, current: [ProposalContext]
        }
        return try await send(
            "POST", ["parse"], body: Body(text: text, meal: meal, localTime: localTime, current: current), timeout: 60
        )
    }

    // MARK: Voice

    /// The words of a WAV recording, "" when nothing intelligible was said.
    public func transcribe(_ wav: Data, purpose: VoicePurpose, language: AppLanguage) async throws -> String {
        struct Body: Encodable {
            let audio: String, format: String, purpose: VoicePurpose, language: String
        }
        struct Answer: Decodable { let text: String }
        let body = Body(audio: wav.base64EncodedString(), format: "wav", purpose: purpose, language: language.rawValue)
        let answer: Answer = try await send("POST", ["voice"], body: body, timeout: 60)
        return answer.text
    }

    // MARK: Coach

    public func coach() async throws -> CoachServerState {
        try await send("GET", ["coach"])
    }

    public func setCoachModel(_ model: String) async throws -> CoachServerState {
        try await send("PUT", ["coach"], body: ["model": model])
    }

    /// The model can take a while.
    public func coachReply(instructions: String, messages: [CoachTurn]) async throws -> CoachServerReply {
        struct Body: Encodable {
            let instructions: String, messages: [CoachTurn]
        }
        return try await send(
            "POST", ["coach", "reply"], body: Body(instructions: instructions, messages: messages), timeout: 75
        )
    }

    /// 100 lines at most. Lines the server already has are ignored.
    public func appendCoachLog(_ events: [CoachLogEvent]) async throws {
        struct Line: Encodable {
            let id: UUID, at: Date, kind: CoachLogEvent.Kind, payload: CoachLogEvent
        }
        let lines = events.map { Line(id: $0.id, at: $0.at, kind: $0.kind, payload: $0) }
        let body = try Self.plainEncoder.encode(["events": lines])
        _ = try await data("POST", ["coach", "log"], query: [:], body: body, timeout: 60)
    }

    /// Newest first. A line this version cannot read is skipped.
    public func coachLog(before event: CoachLogEvent? = nil, limit: Int = 100) async throws -> (events: [CoachLogEvent], more: Bool) {
        struct Line: Decodable {
            let payload: CoachLogEvent?
            enum CodingKeys: CodingKey { case payload }
            init(from decoder: Decoder) throws {
                payload = try? decoder.container(keyedBy: CodingKeys.self).decode(CoachLogEvent.self, forKey: .payload)
            }
        }
        struct Page: Decodable {
            let events: [Line], more: Bool
        }
        var query = ["limit": String(limit)]
        if let event {
            query["before"] = event.at.formatted(.iso8601)
            query["before_id"] = event.id.uuidString.lowercased()
        }
        let payload = try await data("GET", ["coach", "log"], query: query, body: nil, timeout: 60)
        guard let page = try? Self.plainDecoder.decode(Page.self, from: payload) else {
            throw NoopServerError.unexpectedAnswer
        }
        return (page.events.compactMap(\.payload), page.more)
    }

    public func deleteCoachLog() async throws {
        _ = try await data("DELETE", ["coach", "log"], query: [:], body: nil, timeout: 60)
    }

    // MARK: Copy of the iPhone's data

    public func backupList() async throws -> [BackupBlockInfo] {
        try await send("GET", ["backup"])
    }

    public func backup<Content>(_ block: String, as type: Content.Type) async throws -> BackupBlock<Content> {
        // The data goes back exactly as this app wrote it, so its keys are not converted.
        let data = try await data("GET", ["backup", block], query: [:], body: nil, timeout: 60)
        guard let block = try? Self.plainDecoder.decode(BackupBlock<Content>.self, from: data) else {
            throw NoopServerError.unexpectedAnswer
        }
        return block
    }

    public func saveBackup<Content>(_ block: String, _ backup: BackupBlock<Content>, force: Bool = false) async throws {
        let body = try Self.plainEncoder.encode(backup)
        _ = try await data(
            "PUT", ["backup", block], query: force ? ["force": "true"] : [:], body: body, timeout: 60
        )
    }

    public func export() async throws -> Data {
        try await data("GET", ["export"], query: [:], body: nil, timeout: 60)
    }

    // MARK: Requests

    private func send<Answer: Decodable>(
        _ method: String, _ path: [String], query: [String: String] = [:], timeout: TimeInterval = 15
    ) async throws -> Answer {
        try decode(await data(method, path, query: query, body: nil, timeout: timeout))
    }

    private func send<Answer: Decodable>(
        _ method: String, _ path: [String], body: some Encodable, timeout: TimeInterval = 15
    ) async throws -> Answer {
        try decode(await data(method, path, query: [:], body: Self.encoder.encode(body), timeout: timeout))
    }

    private func sendIgnoringAnswer(_ method: String, _ path: [String]) async throws {
        _ = try await data(method, path, query: [:], body: nil, timeout: 15)
    }

    private func decode<Answer: Decodable>(_ data: Data) throws -> Answer {
        do {
            return try Self.decoder.decode(Answer.self, from: data)
        } catch {
            throw NoopServerError.unexpectedAnswer
        }
    }

    private func data(
        _ method: String, _ path: [String], query: [String: String], body: Data?, timeout: TimeInterval,
        contentType: String = "application/json"
    ) async throws -> Data {
        var url = baseURL.appending(path: "v1")
        for part in path { url.append(component: part) }
        if !query.isEmpty {
            url.append(queryItems: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) })
        }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpBody = body
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }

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
        if (200..<300).contains(status) { return answer.data }

        throw Self.failure(status: status, body: answer.data)
    }

    /// What a refusal of the server means. Also used for Vigie, which answers the same way.
    static func failure(status: Int, body: Data) -> NoopServerError {
        struct Failure: Decodable { let detail: String }
        let message = (try? JSONDecoder().decode(Failure.self, from: body))?.detail
        switch status {
        case 401: return .unauthorized(message ?? coreText("Session terminée."))
        // The proxy answers these when the server behind it is stopped.
        case 502...504 where message == nil: return .offline
        default:
            return .refused(status: status, message: message ?? coreText("Le serveur a refusé la demande (\(status))."))
        }
    }

    // MARK: Formats

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom(decodeDate)
        return decoder
    }()

    private static let plainEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let plainDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom(decodeDate)
        return decoder
    }()

    /// Python writes fractions of a second only when there are some.
    @Sendable static func decodeDate(_ decoder: any Decoder) throws -> Date {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        if let date = try? Date(text, strategy: .iso8601) { return date }
        if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return date }
        throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 date")
    }
}

/// The session token must never follow a redirection to another address.
final class RedirectRefusal: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }
}
