import IronroadCore
import SwiftUI

/// Bridges a diaryTier/diaryComplete push notification tap (nt-diary-notices)
/// from `IronroadAppDelegate` — which sits outside the SwiftUI view tree —
/// into `PhoneRootScreen`'s `PhoneDiaryCelebrationQueue`, the same way
/// `PhoneNotificationCoordinator.shared` bridges the existing workout-outcome
/// route token. `PhoneDiaryCelebrationQueue` itself is not a singleton (it
/// is built once per `PhoneRootScreen`, tied to that screen's own
/// `PhoneDiaryStore`), so this small published slot is what lets the
/// delegate hand a tapped push to whichever root screen is actually mounted.
@MainActor
final class PhoneDiaryPushRouter: ObservableObject {
    static let shared = PhoneDiaryPushRouter()

    @Published var pendingPush: DiaryTierPushPayload?

    /// `push` has been opened. Another one tapped meanwhile is still waiting.
    func finish(_ push: DiaryTierPushPayload) {
        if pendingPush == push { pendingPush = nil }
    }
}
