import Foundation
import UserNotifications

/// The daily reminders of the versions that had fixed hours. iOS keeps them across updates: they are taken away.
enum PointReminders {
    private static let doneKey = "NoopPointRemindersRemoved"

    /// Once, off the main thread, and well after the first screen: iOS may take minutes to answer, and both share
    /// a system lock when the app starts, so doing it at once could hold back the first screen.
    static func removeAll() {
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return }
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: .seconds(10))
            let identifiers = ["morning", "midday", "afternoon", "evening"].map { "noop.point." + $0 }
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
            center.removeDeliveredNotifications(withIdentifiers: identifiers)
            UserDefaults.standard.set(true, forKey: doneKey)
        }
    }
}
