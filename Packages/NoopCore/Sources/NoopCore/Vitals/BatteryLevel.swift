import Foundation

/// The strap battery as the top-bar button shows it: a whole percent inside the battery.
public struct BatteryLevel: Equatable, Sendable {
    public enum Alert: Equatable, Sendable { case low, medium, normal }

    /// 0...100.
    public let percent: Int
    public let alert: Alert
    /// How full the drawn battery is, 0...1.
    public var fill: Double { Double(percent) / 100 }

    /// Nil when no reading is known: the button is not shown, no value is made up.
    public init?(_ reading: Double?) {
        guard let reading, reading.isFinite else { return nil }
        // Clamped as a Double first: a huge finite reading would overflow Int.
        percent = Int(min(100, max(0, reading)).rounded())
        alert = switch percent {
        case ...15: .low
        case 16...30: .medium
        default: .normal
        }
    }
}
