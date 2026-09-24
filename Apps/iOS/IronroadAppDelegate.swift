import Foundation
import IronroadCore
import UIKit
@preconcurrency import UserNotifications

@MainActor
final class IronroadAppDelegate: NSObject, UIApplicationDelegate,
    @preconcurrency UNUserNotificationCenterDelegate
{
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [
            UIApplication.LaunchOptionsKey: Any
        ]? = nil
    ) -> Bool {
        #if DEBUG
            guard !DeveloperLaunchMode.isIsolated else { return true }
        #endif

        UNUserNotificationCenter.current().delegate = self
        PhoneNotificationCoordinator.shared.prepareForLaunch()
        Task { @MainActor in
            await HealthKitSleepClient.shared.resumeBackgroundObservationIfEnabled()
            await HealthKitWorkoutClient.shared.resumeBackgroundObservationIfEnabled()
            await HealthKitMindfulClient.shared.resumeBackgroundObservationIfEnabled()
            await PhoneNotificationCoordinator.shared
                .refreshAuthorizationAndRegistration()
        }
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        #if DEBUG
            guard !DeveloperLaunchMode.isIsolated else { return }
        #endif
        Task { @MainActor in
            await PhoneNotificationCoordinator.shared
                .didRegisterForRemoteNotifications(deviceToken: deviceToken)
        }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: any Error
    ) {
        #if DEBUG
            guard !DeveloperLaunchMode.isIsolated else { return }
        #endif
        PhoneNotificationCoordinator.shared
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
            guard !DeveloperLaunchMode.isIsolated else { completionHandler([]); return }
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
        // Decide suppression immediately; event fetching must not hold Apple's
        // delegate completion deadline open for a network round trip.
        completionHandler([])
        Task { @MainActor in
            await PhoneNotificationCoordinator.shared.receive(
                userInfo: userInfo,
                origin: .foreground
            )
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        #if DEBUG
            guard !DeveloperLaunchMode.isIsolated else { completionHandler(); return }
        #endif
        guard response.actionIdentifier != UNNotificationDismissActionIdentifier else {
            completionHandler()
            return
        }
        // Tapping an update opens the app normally, without a workout lookup,
        // inbox fallback or seen receipt for a nonexistent workout event.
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
            await PhoneNotificationCoordinator.shared.receive(
                userInfo: userInfo,
                origin: .response
            )
        }
    }
}
