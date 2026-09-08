import Foundation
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
        let userInfo = notification.request.content.userInfo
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
        let userInfo = response.notification.request.content.userInfo
        completionHandler()
        Task { @MainActor in
            await PhoneNotificationCoordinator.shared.receive(
                userInfo: userInfo,
                origin: .response
            )
        }
    }
}
