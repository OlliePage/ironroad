import Foundation
import UserNotifications

/// The rest alert by the device's own notifications, so it comes with no signal
/// and with the app closed.
@MainActor
struct LocalRestAlert: RestAlerting {
    private var center: UNUserNotificationCenter { .current() }

    func set(endsAt: Date, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = RestAlert.category
        // The system refuses an interval of nought.
        let left = max(1, endsAt.timeIntervalSinceNow)
        center.add(UNNotificationRequest(identifier: RestAlert.request, content: content,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)))
    }

    func cancel() {
        center.removePendingNotificationRequests(withIdentifiers: [RestAlert.request])
        // One already on the Lock Screen has nothing more to say either.
        center.removeDeliveredNotifications(withIdentifiers: [RestAlert.request])
    }
}
