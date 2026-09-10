import Foundation
import WatchKit
@preconcurrency import UserNotifications

@MainActor
final class IronroadWatchAppDelegate: NSObject, WKApplicationDelegate,
    @preconcurrency UNUserNotificationCenterDelegate
{
    func applicationDidFinishLaunching() {
        UNUserNotificationCenter.current().delegate = self
        WatchNotificationCoordinator.shared.prepareForLaunch()
        Task { @MainActor in
            await WatchNotificationCoordinator.shared
                .refreshAuthorizationAndRegistration()
        }
    }

    func applicationDidBecomeActive() {
        Task { @MainActor in
            await WatchNotificationCoordinator.shared
                .refreshAuthorizationAndRegistration()
        }
    }

    func didRegisterForRemoteNotifications(withDeviceToken deviceToken: Data) {
        Task { @MainActor in
            await WatchNotificationCoordinator.shared
                .didRegisterForRemoteNotifications(deviceToken: deviceToken)
        }
    }

    func didFailToRegisterForRemoteNotificationsWithError(_ error: any Error) {
        WatchNotificationCoordinator.shared
            .didFailToRegisterForRemoteNotifications()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (
            UNNotificationPresentationOptions
        ) -> Void
    ) {
        if notification.request.content.categoryIdentifier == AppBuildInfo.updateNotificationCategory {
            completionHandler([.banner, .list])
            return
        }
        let userInfo = notification.request.content.userInfo
        completionHandler([])
        Task { @MainActor in
            await WatchNotificationCoordinator.shared.receive(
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
        guard response.actionIdentifier != UNNotificationDismissActionIdentifier else {
            completionHandler()
            return
        }
        if response.notification.request.content.categoryIdentifier == AppBuildInfo.updateNotificationCategory {
            completionHandler()
            return
        }
        let userInfo = response.notification.request.content.userInfo
        completionHandler()
        Task { @MainActor in
            await WatchNotificationCoordinator.shared.receive(
                userInfo: userInfo,
                isForeground: false
            )
        }
    }
}
