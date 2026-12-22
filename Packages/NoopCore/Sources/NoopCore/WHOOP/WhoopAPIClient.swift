import Foundation

public enum WhoopAPIError: LocalizedError, Sendable, Equatable {
    case invalidConfiguration(String)
    case invalidURL(String)
    case invalidResponse
    case unauthorized
    case rateLimited
    case httpError(statusCode: Int, message: String)
    case decodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let detail):
            return coreText("Configuration WHOOP invalide : \(detail)")
        case .invalidURL(let raw):
            return coreText("URL WHOOP invalide : \(raw)")
        case .invalidResponse:
            return coreText("Réponse réseau invalide du serveur WHOOP.")
        case .unauthorized:
            return coreText("Session WHOOP expirée ou non autorisée (401). Reconnecte ton compte.")
        case .rateLimited:
            return coreText("Limite de requêtes WHOOP atteinte (429). Réessaie dans un instant.")
        case .httpError(let code, let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty
                ? coreText("Erreur serveur WHOOP (HTTP \(code)).")
                : coreText("Erreur WHOOP (HTTP \(code)) : \(trimmed)")
        case .decodingFailed(let detail):
            return coreText("Décodage des données WHOOP v2 impossible : \(detail)")
        }
    }
}

public struct WhoopAPIClient: Sendable {
    public static let defaultRedirectURI = "noop://callback"
    public static let authURL = "https://api.prod.whoop.com/oauth/oauth2/auth"
    public static let tokenURL = "https://api.prod.whoop.com/oauth/oauth2/token"
    public static let apiBaseURL = "https://api.prod.whoop.com/developer/v2"
    public static let scopes = "read:recovery read:cycles read:sleep read:workout read:profile read:body_measurement offline"

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: - OAuth 2.0 Flow

    public func buildAuthorizationURL(
        clientId: String,
        redirectURI: String = Self.defaultRedirectURI,
        state: String = UUID().uuidString.replacingOccurrences(of: "-", with: "")
    ) -> URL? {
        let trimmedClientId = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRedirect = redirectURI.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedState = state.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedClientId.isEmpty,
              !trimmedRedirect.isEmpty,
              !trimmedState.isEmpty,
              var components = URLComponents(string: Self.authURL) else {
            return nil
        }

        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: trimmedClientId),
            URLQueryItem(name: "redirect_uri", value: trimmedRedirect),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "state", value: trimmedState),
        ]
        return components.url
    }

    public func exchangeCode(
        code: String,
        clientId: String,
        clientSecret: String,
        redirectURI: String = Self.defaultRedirectURI
    ) async throws -> WhoopOAuthTokens {
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedClientId = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSecret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRedirect = redirectURI.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedCode.isEmpty, !trimmedClientId.isEmpty, !trimmedSecret.isEmpty else {
            throw WhoopAPIError.invalidConfiguration(coreText("Client ID, Client Secret et code OAuth requis."))
        }

        let params: [(String, String)] = [
            ("grant_type", "authorization_code"),
            ("code", trimmedCode),
            ("client_id", trimmedClientId),
            ("client_secret", trimmedSecret),
            ("redirect_uri", trimmedRedirect),
        ]

        return try await requestToken(formParameters: params, fallbackRefreshToken: nil)
    }

    public func refreshTokens(
        refreshToken: String,
        clientId: String,
        clientSecret: String
    ) async throws -> WhoopOAuthTokens {
        let trimmedRefresh = refreshToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedClientId = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSecret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedRefresh.isEmpty, !trimmedClientId.isEmpty, !trimmedSecret.isEmpty else {
            throw WhoopAPIError.invalidConfiguration(coreText("Refresh token, Client ID et Client Secret requis."))
        }

        let params: [(String, String)] = [
            ("grant_type", "refresh_token"),
            ("refresh_token", trimmedRefresh),
            ("client_id", trimmedClientId),
            ("client_secret", trimmedSecret),
            ("scope", Self.scopes),
        ]

        return try await requestToken(formParameters: params, fallbackRefreshToken: trimmedRefresh)
    }

    // MARK: - WHOOP Developer API v2 Paginated Dataset Sync

    public func syncDataset(
        accessToken: String,
        daysBack: Int = 30
    ) async throws -> WhoopDataset {
        let token = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            throw WhoopAPIError.unauthorized
        }

        let clampedDays = max(1, min(180, daysBack))
        let startDate = Date().addingTimeInterval(-Double(clampedDays) * 86_400.0)
        let startISO = Self.formatISO8601(startDate)

        async let profileTask: WhoopProfile = fetchSingle(path: "/user/profile/basic", accessToken: token)
        async let bodyTask: WhoopBodyMeasurement = fetchBodyMeasurementWithFallback(accessToken: token)
        async let cyclesTask: [WhoopCycle] = fetchPaginated(path: "/cycle", startISO: startISO, accessToken: token)
        async let recoveriesTask: [WhoopRecovery] = fetchPaginated(path: "/recovery", startISO: startISO, accessToken: token)
        async let sleepsTask: [WhoopSleep] = fetchPaginated(path: "/activity/sleep", startISO: startISO, accessToken: token)
        async let workoutsTask: [WhoopWorkout] = fetchPaginated(path: "/activity/workout", startISO: startISO, accessToken: token)

        let (profile, body, cycles, recoveries, sleeps, workouts) = try await (
            profileTask,
            bodyTask,
            cyclesTask,
            recoveriesTask,
            sleepsTask,
            workoutsTask
        )

        return WhoopDataset(
            source: .live,
            scenario: nil,
            generatedAt: Self.formatISO8601(Date()),
            profile: profile,
            bodyMeasurement: body,
            cycles: cycles,
            recoveries: recoveries,
            sleeps: sleeps,
            workouts: workouts
        )
    }

    // MARK: - Internal Networking Helpers

    private struct OAuthTokenResponse: Decodable {
        let accessToken: String
        let refreshToken: String?
        let expiresIn: Int?
        let scope: String?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
            case expiresIn = "expires_in"
            case scope
        }
    }

    private struct PaginatedResponse<Record: Decodable>: Decodable {
        let records: [Record]
        let nextToken: String?

        enum CodingKeys: String, CodingKey {
            case records
            case nextToken = "next_token"
        }
    }

    private func requestToken(
        formParameters: [(String, String)],
        fallbackRefreshToken: String?
    ) async throws -> WhoopOAuthTokens {
        guard let url = URL(string: Self.tokenURL) else {
            throw WhoopAPIError.invalidURL(Self.tokenURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Self.formURLEncodedBody(formParameters).data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        try Self.validateHTTPResponse(response, data: data)

        do {
            let decoded = try JSONDecoder().decode(OAuthTokenResponse.self, from: data)
            let expiresIn = TimeInterval(max(60, decoded.expiresIn ?? 3600))
            return WhoopOAuthTokens(
                accessToken: decoded.accessToken,
                refreshToken: decoded.refreshToken ?? fallbackRefreshToken,
                expiresAt: Date().addingTimeInterval(expiresIn),
                scope: decoded.scope ?? Self.scopes
            )
        } catch {
            throw WhoopAPIError.decodingFailed(error.localizedDescription)
        }
    }

    private func fetchBodyMeasurementWithFallback(accessToken: String) async throws -> WhoopBodyMeasurement {
        do {
            return try await fetchSingle(path: "/user/measurement/body", accessToken: accessToken)
        } catch let WhoopAPIError.httpError(statusCode, _) where statusCode == 404 {
            return WhoopBodyMeasurement(heightMeter: 1.78, weightKilogram: 74.0, maxHeartRate: 190)
        }
    }

    private func fetchSingle<T: Decodable>(
        path: String,
        accessToken: String
    ) async throws -> T {
        let rawURL = Self.apiBaseURL + path
        guard let url = URL(string: rawURL) else {
            throw WhoopAPIError.invalidURL(rawURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        try Self.validateHTTPResponse(response, data: data)

        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw WhoopAPIError.decodingFailed("\(path): \(error.localizedDescription)")
        }
    }

    private func fetchPaginated<T: Decodable>(
        path: String,
        startISO: String,
        accessToken: String
    ) async throws -> [T] {
        let rawURL = Self.apiBaseURL + path
        var accumulated: [T] = []
        var nextToken: String? = nil
        var seenTokens = Set<String>()
        let maxPages = 25

        for _ in 0..<maxPages {
            guard var components = URLComponents(string: rawURL) else {
                throw WhoopAPIError.invalidURL(rawURL)
            }

            var queryItems = [
                URLQueryItem(name: "start", value: startISO),
                URLQueryItem(name: "limit", value: "25"),
            ]
            if let token = nextToken, !token.isEmpty {
                queryItems.append(URLQueryItem(name: "nextToken", value: token))
            }
            components.queryItems = queryItems

            guard let url = components.url else {
                throw WhoopAPIError.invalidURL(rawURL)
            }

            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.timeoutInterval = 30
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")

            let (data, response) = try await session.data(for: request)
            try Self.validateHTTPResponse(response, data: data)

            let page: PaginatedResponse<T>
            do {
                page = try JSONDecoder().decode(PaginatedResponse<T>.self, from: data)
            } catch {
                throw WhoopAPIError.decodingFailed("\(path): \(error.localizedDescription)")
            }

            accumulated.append(contentsOf: page.records)

            if let upcoming = page.nextToken?.trimmingCharacters(in: .whitespacesAndNewlines),
               !upcoming.isEmpty,
               seenTokens.insert(upcoming).inserted {
                nextToken = upcoming
            } else {
                break
            }
        }

        return accumulated
    }

    private static func validateHTTPResponse(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw WhoopAPIError.invalidResponse
        }
        switch http.statusCode {
        case 200...299:
            return
        case 401:
            throw WhoopAPIError.unauthorized
        case 429:
            throw WhoopAPIError.rateLimited
        default:
            let bodySnippet = String(data: data.prefix(300), encoding: .utf8) ?? ""
            throw WhoopAPIError.httpError(statusCode: http.statusCode, message: bodySnippet)
        }
    }

    private static func formURLEncodedBody(_ parameters: [(String, String)]) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return parameters.map { key, value in
            let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let encodedVal = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(encodedKey)=\(encodedVal)"
        }.joined(separator: "&")
    }

    private static func formatISO8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
