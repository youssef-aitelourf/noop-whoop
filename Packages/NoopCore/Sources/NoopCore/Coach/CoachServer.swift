import Foundation

/// A model the user's server offers for the coach.
public struct CoachModel: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let note: String

    public init(id: String, name: String, note: String = "") {
        self.id = id
        self.name = name
        self.note = note
    }

    public var displayNote: String { ServerMessage.localized(note) }

    /// The name of a model that is not in the list: its id without the vendor, "anthropic/x" gives "x".
    public static func readableName(_ id: String, in models: [CoachModel] = []) -> String {
        models.first { $0.id == id }?.name ?? id.split(separator: "/").last.map(String.init) ?? id
    }
}

/// The server holds the AI key and the model choice.
public struct CoachServerState: Codable, Equatable, Sendable {
    /// False when the server has no AI key.
    public let available: Bool
    public let model: String
    public let models: [CoachModel]

    public init(available: Bool, model: String, models: [CoachModel]) {
        self.available = available
        self.model = model
        self.models = models
    }
}

public struct CoachTurn: Codable, Equatable, Sendable {
    /// The most the server accepts, counted as Unicode scalars like the server does.
    public static let contentLimit = 8000
    public static let instructionsLimit = 40000

    public let role: CoachRole
    public let content: String

    public init(role: CoachRole, content: String) {
        self.role = role
        self.content = content
    }

    static func cut(_ text: String, to limit: Int) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.prefix(max(0, limit))))
    }
}

public struct CoachServerReply: Codable, Equatable, Sendable {
    public let text: String
    public let model: String

    public init(text: String, model: String) {
        self.text = text
        self.model = model
    }
}

/// Asks the user's server: instructions first, then the conversation, ending with the user.
public typealias CoachServerRoute = @Sendable (String, [CoachTurn]) async throws -> CoachServerReply
