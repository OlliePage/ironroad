import Foundation
import IronroadCore
import WatchKit
@preconcurrency import UserNotifications

@MainActor
final class IronroadWatchAppDelegate: NSObject, WKApplicationDelegate,
    @preconcurrency UNUserNotificationCenterDelegate
{
    func applicationDidFinishLaunching() {
        #if DEBUG
        guard !EquipmentArtProof.isRequested && !EquipmentDiscoveryProof.isRequested else { return }
        #endif
        UNUserNotificationCenter.current().delegate = self
        WatchNotificationCoordinator.shared.prepareForLaunch()
        Task { @MainActor in
            await WatchNotificationCoordinator.shared
                .refreshAuthorizationAndRegistration()
        }
    }

    func applicationDidBecomeActive() {
        #if DEBUG
        guard !EquipmentArtProof.isRequested && !EquipmentDiscoveryProof.isRequested else { return }
        #endif
        Task { @MainActor in
            await WatchNotificationCoordinator.shared
                .refreshAuthorizationAndRegistration()
        }
    }

    func didRegisterForRemoteNotifications(withDeviceToken deviceToken: Data) {
        #if DEBUG
        guard !EquipmentArtProof.isRequested && !EquipmentDiscoveryProof.isRequested else { return }
        #endif
        Task { @MainActor in
            await WatchNotificationCoordinator.shared
                .didRegisterForRemoteNotifications(deviceToken: deviceToken)
        }
    }

    func didFailToRegisterForRemoteNotificationsWithError(_ error: any Error) {
        #if DEBUG
        guard !EquipmentArtProof.isRequested && !EquipmentDiscoveryProof.isRequested else { return }
        #endif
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
        #if DEBUG
        guard !EquipmentArtProof.isRequested && !EquipmentDiscoveryProof.isRequested else { completionHandler([]); return }
        #endif
        if notification.request.content.categoryIdentifier == AppBuildInfo.updateNotificationCategory {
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
        #if DEBUG
        guard !EquipmentArtProof.isRequested && !EquipmentDiscoveryProof.isRequested else { completionHandler(); return }
        #endif
        guard response.actionIdentifier != UNNotificationDismissActionIdentifier else {
            completionHandler()
            return
        }
        if response.notification.request.content.categoryIdentifier == AppBuildInfo.updateNotificationCategory {
            completionHandler()
            return
        }
        let userInfo = response.notification.request.content.userInfo
        if response.notification.request.content.categoryIdentifier
            == WorkoutOutcomeCategoryIdentifier.equipmentFound.rawValue {
            completionHandler()
            _ = EquipmentDiscoveryNotificationSelection.shared.receive(userInfo,
                categoryIdentifier: response.notification.request.content.categoryIdentifier)
            return
        }
        completionHandler()
        Task { @MainActor in
            await WatchNotificationCoordinator.shared.receive(
                userInfo: userInfo,
                isForeground: false
            )
        }
    }
}
