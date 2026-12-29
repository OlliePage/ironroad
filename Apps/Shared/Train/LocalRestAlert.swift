import Foundation
import UserNotifications

/// An alert by the device's own notifications, so it comes with no signal and
/// with the app closed. It is a rest's, unless it is told otherwise.
@MainActor
struct LocalRestAlert: RestAlerting {
    var request = RestAlert.request
    var category = RestAlert.category
    var notices: any DeviceNotices = SystemNotices()

    /// The system may take seconds to answer, and iOS stops an app whose main thread waits that long. One request
    /// after the other, in the order they were made, so that a cancel never takes away an alert set after it.
    private static let line = DispatchQueue(label: "ironroad.rest-alert", qos: .userInitiated)

    func set(endsAt: Date, title: String, body: String) {
        let (request, category, notices) = (request, category, notices)
        Self.line.async {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.categoryIdentifier = category
            // The system refuses an interval of nought.
            let left = max(1, endsAt.timeIntervalSinceNow)
            notices.add(UNNotificationRequest(identifier: request, content: content,
                                              trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)))
        }
    }

    func cancel() {
        let (request, notices) = (request, notices)
        Self.line.async { notices.remove(request) }
    }
}

/// The notifications this device has of its own. Each call may wait for the system.
protocol DeviceNotices: Sendable {
    func add(_ notice: UNNotificationRequest)
    func remove(_ id: String)
}

private struct SystemNotices: DeviceNotices {
    func add(_ notice: UNNotificationRequest) { UNUserNotificationCenter.current().add(notice) }

    func remove(_ id: String) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        // One already on the Lock Screen has nothing more to say either.
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }
}
