import Foundation

/// One line of the coach's history. Lines are only ever added: nothing rewrites the past.
public struct CoachLogEvent: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// A message of the user or of the coach, with its visuals and its proposals.
        case message
        /// What the user did with a proposal.
        case decision
    }

    public enum Outcome: String, Codable, Sendable {
        case accepted, refused
        /// Accepted, but the change could not be saved. `detail` says why.
        case failed
    }

    /// Created on the iPhone: sending a line twice never adds it twice.
    public let id: UUID
    public let at: Date
    public let kind: Kind
    public var message: CoachMessage?
    public var proposalId: String?
    /// The change as it was applied, with the user's corrections.
    public var action: CoachAction?
    public var outcome: Outcome?
    /// What a changed value was before, in words.
    public var before: String?
    public var detail: String?

    private init(id: UUID, at: Date, kind: Kind) {
        self.id = id
        self.at = at
        self.kind = kind
    }

    /// The line takes the message's identifier, so that an old conversation can be filed more than once safely.
    public static func message(_ message: CoachMessage) -> CoachLogEvent {
        var event = CoachLogEvent(id: UUID(uuidString: message.id) ?? UUID(), at: message.timestamp, kind: .message)
        event.message = message
        return event
    }

    public static func decision(
        _ outcome: Outcome, proposalId: String, action: CoachAction, before: String? = nil, detail: String? = nil,
        at: Date = Date()
    ) -> CoachLogEvent {
        var event = CoachLogEvent(id: UUID(), at: at, kind: .decision)
        event.proposalId = proposalId
        event.action = action
        event.outcome = outcome
        event.before = before
        event.detail = detail
        return event
    }
}
