import ActivityKit
import Foundation

/// Shared Live Activity model between the main `Noop` app and the `NoopWidgets` extension.
struct LiveWorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var heartRate: Int?
        var zone: Int
        var steps: Int
        var strain: Double
        /// Short status badge for strength rest recovery (e.g. "Prêt ✓", "≤ 110 bpm", "Set 154"), nil when not applicable.
        var restStatus: String?
        var isRestReady: Bool
    }

    var sportName: String
    var sportSymbol: String
    var startedAt: Date
    var isStrength: Bool
}
