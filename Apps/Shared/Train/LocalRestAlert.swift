import Foundation
import UserNotifications

/// An alert by the device's own notifications, so it comes with no signal and
/// with the app closed. It is a rest's, unless it is told otherwise.
@MainActor
struct LocalRestAlert: RestAlerting {
    var request = RestAlert.request
    var category = RestAlert.category

    private var center: UNUserNotificationCenter { .current() }

    func set(endsAt: Date, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = category
        // The system refuses an interval of nought.
        let left = max(1, endsAt.timeIntervalSinceNow)
        BesideTrial.say("A2 the system's notice is set, \(String(format: "%.1f", left)) s ahead")
        center.add(UNNotificationRequest(identifier: request, content: content,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)))
    }

    func cancel() {
        let request = request
        center.getPendingNotificationRequests { all in
            if all.contains(where: { $0.identifier == request }) { BesideTrial.say("A2 the system's notice is taken back before it was given") }
        }
        center.getDeliveredNotifications { all in
            if all.contains(where: { $0.request.identifier == request }) { BesideTrial.say("A2 the system's notice HAD BEEN GIVEN, and is cleared away") }
        }
        center.removePendingNotificationRequests(withIdentifiers: [request])
        // One already on the Lock Screen has nothing more to say either.
        center.removeDeliveredNotifications(withIdentifiers: [request])
    }
}
