import Foundation
import NoopCore
import UserNotifications

/// The four daily reminders. iOS does not let the app compute at a set time, so they carry no figure.
@MainActor
final class PointReminders: NSObject {
    static let shared = PointReminders()

    /// Set once the app can act on a touched reminder, which may be what launched it.
    var onOpen: (() -> Void)? {
        didSet {
            if hasPendingOpen, let onOpen {
                hasPendingOpen = false
                onOpen()
            }
        }
    }
    private var hasPendingOpen = false

    nonisolated private static let prefix = "noop.point."

    nonisolated private static var identifiers: [String] { DayMoment.allCases.map { prefix + $0.rawValue } }

    /// To call at launch, before iOS hands over a touched reminder.
    func install() {
        UNUserNotificationCenter.current().delegate = self
    }

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    nonisolated static func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    nonisolated private static func isAuthorized() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional || status == .ephemeral
    }

    /// Writes them again, in the current language. Never asks for the permission.
    static func schedule() async {
        guard await isAuthorized() else { return }
        for moment in DayMoment.allCases {
            let content = UNMutableNotificationContent()
            content.title = DayPointText.title(moment)
            content.body = String(localized: "Ton point est prêt.")
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: AppClock.trigger(hour: moment.minutes / 60, minute: moment.minutes % 60), repeats: true
            )
            let request = UNNotificationRequest(
                identifier: prefix + moment.rawValue, content: content, trigger: trigger
            )
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
        clearDelivered()
    }

    static func clearDelivered() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    private func open() {
        if let onOpen { onOpen() } else { hasPendingOpen = true }
    }
}

extension PointReminders: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let isPoint = response.notification.request.identifier.hasPrefix(Self.prefix)
            && response.actionIdentifier == UNNotificationDefaultActionIdentifier
        completionHandler()
        if isPoint { Task { @MainActor in self.open() } }
    }

    /// The app is open: the card already says it.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([])
    }
}
