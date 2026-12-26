import Foundation

/// The time the points of the day go by. Debug builds can start at another one, `-NoopTime 17:04`,
/// so that the four moments can be tested at any hour.
enum AppClock {
    static var now: Date {
        #if DEBUG
        Date().addingTimeInterval(offset)
        #else
        Date()
        #endif
    }

    /// When the clock of the iPhone rings for this time of the app.
    static func trigger(hour: Int, minute: Int) -> DateComponents {
        #if DEBUG
        if let date = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) {
            return Calendar.current.dateComponents([.hour, .minute], from: date.addingTimeInterval(-offset))
        }
        #endif
        return DateComponents(hour: hour, minute: minute)
    }

    #if DEBUG
    private static let offset: TimeInterval = {
        let parts = (UserDefaults.standard.string(forKey: "NoopTime") ?? "").split(separator: ":").compactMap { Int($0) }
        let real = Date()
        guard parts.count == 2,
              let wanted = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: real)
        else { return 0 }
        return wanted.timeIntervalSince(real)
    }()
    #endif
}
