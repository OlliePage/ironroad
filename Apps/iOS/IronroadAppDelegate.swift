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
            guard !ProcessInfo.processInfo.arguments.contains(
                "--ironroad-ui-smoke"
            ) else { return true }
        #endif

        UNUserNotificationCenter.current().delegate = self
        PhoneNotificationCoordinator.shared.prepareForLaunch()
        Task { @MainActor in
            #if DEBUG
                let override = PhoneExperience.launchOverride(arguments: ProcessInfo.processInfo.arguments)
            #else
                let override: PhoneExperience? = nil
            #endif
            if PhoneExperiencePreference(initialOverride: override).selection == .journey {
                await HealthKitSleepClient.shared.resumeBackgroundObservationIfEnabled()
            }
            await PhoneNotificationCoordinator.shared
                .refreshAuthorizationAndRegistration()
        }
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        Task { @MainActor in
            await PhoneNotificationCoordinator.shared
                .didRegisterForRemoteNotifications(deviceToken: deviceToken)
        }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: any Error
    ) {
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
