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

/// The existing native category action opens the app's authenticated canonical
/// fetch. No custom button or receipt acknowledgement runs inside this scene.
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
        if let preview = state.preview {
            WatchLevelUpNotificationCard(preview: preview)
        } else {
            VStack(spacing: 6) {
                Text(state.envelope.title)
                    .font(.headline)
                Text(state.envelope.body)
                    .font(.body)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Local skill pixels plus the exact recorded alert copy, laid out for the
/// Watch long look. There are deliberately no inferred numerical level facts.
struct WatchLevelUpNotificationCard: View {
    let preview: LevelUpNotificationPreview

    var body: some View {
        VStack(spacing: 7) {
            SkillIcon(skill: preview.skill)
                .frame(width: 32, height: 32)
            Text(preview.title)
                .font(IronroadStyle.gameFont(size: 17))
                .foregroundStyle(Color(red: 0.08, green: 0.08, blue: 0.62))
                .accessibilityAddTraits(.isHeader)
            Text(preview.body)
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(Color(red: 0.12, green: 0.10, blue: 0.08))
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity)
        .background { LevelUpParchment() }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("watch.notification.level-up.preview")
    }
}
