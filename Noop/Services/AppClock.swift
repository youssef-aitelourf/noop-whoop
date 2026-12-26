import Foundation

/// The time the check-in goes by. Debug builds can start at another one, `-NoopTime 17:04`,
/// so that the morning and the evening can be tested at any hour.
enum AppClock {
    static var now: Date {
        #if DEBUG
        Date().addingTimeInterval(offset)
        #else
        Date()
        #endif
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
