import IronroadCore
import SwiftUI
import WatchKit
@preconcurrency import UserNotifications

/// Bounded notification data only. This model has no connection, coordinator,
/// haptic or receipt dependency: drawing a push never accepts canonical Stats.
@MainActor
final class WatchLevelUpNotificationState: ObservableObject {
    @Published private(set) var preview: LevelUpNotificationPreview?
    @Published private(set) var envelope = WatchNotificationEnvelope(title: "Workout update", body: "")

    func receive(_ content: UNNotificationContent) {
        preview = LevelUpNotificationPreview.parse(
            userInfo: content.userInfo, title: content.title, body: content.body,
            categoryIdentifier: content.categoryIdentifier
        )
        envelope = .init(title: content.title, body: content.body)
    }
}

/// An ordinary notification response opens the app's canonical fetch. The
/// category has no custom action; native dismissal never acknowledges a receipt.
@MainActor
final class WatchLevelUpNotificationController: WKUserNotificationHostingController<WatchLevelUpNotificationView> {
    private let state = WatchLevelUpNotificationState()

    override var body: WatchLevelUpNotificationView { .init(state: state) }

    override func didReceive(_ notification: UNNotification) {
        state.receive(notification.request.content)
    }
}

struct WatchLevelUpNotificationView: View {
    @ObservedObject var state: WatchLevelUpNotificationState

    var body: some View {
        content
    }

    @ViewBuilder private var content: some View {
        if let preview = state.preview {
            WatchLevelUpNotificationCard(preview: preview)
        } else {
            VStack(spacing: 6) {
                IronroadStyle.wordsText(state.envelope.title, size: 17)
                    .font(IronroadStyle.gameFont(size: 17))
                IronroadStyle.wordsText(state.envelope.body, size: 16)
                    .font(IronroadStyle.gameFont(size: 16))
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Local skill pixels plus the exact recorded alert copy, laid out for the
/// Watch long look. There are deliberately no inferred numerical level facts.
struct WatchLevelUpNotificationCard: View {
    let preview: LevelUpNotificationPreview

    var body: some View {
        WatchCelebrationPlate(subject: preview.subject, title: preview.title, message: preview.body)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(Color.black)
        .accessibilityIdentifier("watch.notification.level-up.preview")
    }
}
