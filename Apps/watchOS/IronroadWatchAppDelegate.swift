import Foundation
import IronroadCore
import WatchKit
@preconcurrency import UserNotifications

@MainActor
final class IronroadWatchAppDelegate: NSObject, WKApplicationDelegate,
    @preconcurrency UNUserNotificationCenterDelegate
{
    private static var notificationCoordinator: WatchNotificationCoordinator {
        #if DEBUG
        if WatchCelebrationNotificationProof.isRequested {
            return WatchCelebrationNotificationProof.coordinator
        }
        #endif
        return .shared
    }

    func applicationDidFinishLaunching() {
        #if DEBUG
        guard !WatchCelebrationOutcomeProof.isRequested && !WatchNotificationRetryProof.isRequested && !EquipmentArtProof.isRequested && !EquipmentDiscoveryProof.isRequested else { return }
        #endif
        UNUserNotificationCenter.current().delegate = self
        Self.notificationCoordinator.prepareForLaunch()
        Task { @MainActor in
            await Self.notificationCoordinator
                .refreshAuthorizationAndRegistration()
        }
    }

    func applicationDidBecomeActive() {
        #if DEBUG
        guard !WatchCelebrationOutcomeProof.isRequested && !WatchNotificationRetryProof.isRequested && !EquipmentArtProof.isRequested && !EquipmentDiscoveryProof.isRequested else { return }
        #endif
        Task { @MainActor in
            await Self.notificationCoordinator
                .refreshAuthorizationAndRegistration()
        }
    }

    func didRegisterForRemoteNotifications(withDeviceToken deviceToken: Data) {
        #if DEBUG
        guard !WatchCelebrationOutcomeProof.isRequested && !WatchNotificationRetryProof.isRequested && !EquipmentArtProof.isRequested && !EquipmentDiscoveryProof.isRequested else { return }
        #endif
        Task { @MainActor in
            await Self.notificationCoordinator
                .didRegisterForRemoteNotifications(deviceToken: deviceToken)
        }
    }

    func didFailToRegisterForRemoteNotificationsWithError(_ error: any Error) {
        #if DEBUG
        guard !WatchCelebrationOutcomeProof.isRequested && !WatchNotificationRetryProof.isRequested && !EquipmentArtProof.isRequested && !EquipmentDiscoveryProof.isRequested else { return }
        #endif
        Self.notificationCoordinator
            .didFailToRegisterForRemoteNotifications()
    }

    /// D4 follow-up (Ollie, 25 Sep): "things inside the app ignore quiet
    /// hours." During quiet hours the server holds the visible alert but
    /// sends this content-available push immediately, so an open or
    /// backgrounded Watch app fetches and reacts exactly as it does for a
    /// foreground alert today — the automatic result sheet and haptic
    /// (`WatchNotificationCoordinator.receive`), and the automatic
    /// equipment-find reveal. There is no `UNNotification` for a silent
    /// push — `willPresent`/`didReceive` above never fire for one — so the
    /// category (needed to route an equipment find) is read directly from
    /// `aps.category` here instead of `content.categoryIdentifier`.
    func didReceiveRemoteNotification(
        _ userInfo: [AnyHashable: Any]
    ) async -> WKBackgroundFetchResult {
        #if DEBUG
        guard !WatchCelebrationOutcomeProof.isRequested && !WatchNotificationRetryProof.isRequested && !EquipmentArtProof.isRequested && !EquipmentDiscoveryProof.isRequested else { return .noData }
        #endif
        switch RemoteNotificationRouting.route(userInfo: userInfo) {
        case .ignoredUpdate:
            return .noData
        case .equipmentFound(let categoryIdentifier):
            let handled = EquipmentDiscoveryNotificationSelection.shared.receive(
                userInfo, categoryIdentifier: categoryIdentifier
            )
            return handled ? .newData : .noData
        case .bonusWeekend, .planNudge:
            return .noData
        case .outcome:
            let isForeground = WKApplication.shared().applicationState == .active
            await Self.notificationCoordinator.receive(userInfo: userInfo, isForeground: isForeground)
            return .newData
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (
            UNNotificationPresentationOptions
        ) -> Void
    ) {
        #if DEBUG
        guard !WatchCelebrationOutcomeProof.isRequested && !WatchNotificationRetryProof.isRequested && !EquipmentArtProof.isRequested && !EquipmentDiscoveryProof.isRequested else { completionHandler([]); return }
        #endif
        if notification.request.content.categoryIdentifier == AppBuildInfo.updateNotificationCategory
            || notification.request.content.categoryIdentifier == WorkoutOutcomeCategoryIdentifier.bonusWeekend.rawValue
            || notification.request.content.categoryIdentifier == WorkoutOutcomeCategoryIdentifier.planNudge.rawValue {
            completionHandler([.banner, .list])
            return
        }
        let userInfo = notification.request.content.userInfo
        if notification.request.content.categoryIdentifier
            == WorkoutOutcomeCategoryIdentifier.equipmentFound.rawValue {
            completionHandler([])
            _ = EquipmentDiscoveryNotificationSelection.shared.receive(userInfo,
                categoryIdentifier: notification.request.content.categoryIdentifier)
            return
        }
        completionHandler([])
        Task { @MainActor in
            await Self.notificationCoordinator.receive(
                userInfo: userInfo,
                isForeground: true
            )
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        #if DEBUG
        guard !WatchCelebrationOutcomeProof.isRequested && !WatchNotificationRetryProof.isRequested && !EquipmentArtProof.isRequested && !EquipmentDiscoveryProof.isRequested else { completionHandler(); return }
        #endif
        guard response.actionIdentifier != UNNotificationDismissActionIdentifier else {
            completionHandler()
            return
        }
        if response.notification.request.content.categoryIdentifier == AppBuildInfo.updateNotificationCategory
            || response.notification.request.content.categoryIdentifier == WorkoutOutcomeCategoryIdentifier.bonusWeekend.rawValue {
            completionHandler()
            return
        }
        let userInfo = response.notification.request.content.userInfo
        if response.notification.request.content.categoryIdentifier
            == WorkoutOutcomeCategoryIdentifier.planNudge.rawValue {
            completionHandler()
            Task { @MainActor in WatchForecastNudgeSelection.shared.receive() }
            return
        }
        if response.notification.request.content.categoryIdentifier
            == WorkoutOutcomeCategoryIdentifier.equipmentFound.rawValue {
            completionHandler()
            _ = EquipmentDiscoveryNotificationSelection.shared.receive(userInfo,
                categoryIdentifier: response.notification.request.content.categoryIdentifier)
            return
        }
        completionHandler()
        Task { @MainActor in
            await Self.notificationCoordinator.receive(
                userInfo: userInfo,
                isForeground: false
            )
        }
    }
}
