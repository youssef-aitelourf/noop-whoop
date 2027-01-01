import Foundation

/// When the server last confirmed a strap file, and for which account. Another account, or none, sees no
/// upload: the freshness of its days is never judged by someone else's.
public struct StrapUploadMark {
    public static let key = "raw.lastStrapSentAt"
    public let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// `owner` identifies the account without naming it (a hash).
    public func date(for owner: String?) -> Date? {
        guard let owner, let saved = defaults.dictionary(forKey: Self.key), saved["owner"] as? String == owner
        else { return nil }
        return saved["at"] as? Date
    }

    public func record(_ date: Date, for owner: String) {
        defaults.set(["owner": owner, "at": date], forKey: Self.key)
    }

    /// Signed out, or another account.
    public func forget() {
        defaults.removeObject(forKey: Self.key)
    }
}
