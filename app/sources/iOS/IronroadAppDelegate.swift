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
        UNUserNotificationCenter.current().delegate = self
        #if DEBUG
            guard !DeveloperLaunchMode.isIsolated else { return true }
        #endif

        PhoneNotificationCoordinator.shared.prepareForLaunch()
        Task { @MainActor in
            await HealthKitSleepClient.shared.resumeBackgroundObservationIfEnabled()
            await HealthKitWorkoutClient.shared.resumeBackgroundObservationIfEnabled()
            await HealthKitMindfulClient.shared.resumeBackgroundObservationIfEnabled()
            await HealthKitBodyMassClient.shared.resumeBackgroundObservationIfEnabled()
            await PhoneNotificationCoordinator.shared
                .refreshAuthorizationAndRegistration()
        }
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        // SwiftUI still owns the window; this only settles its size and buttons.
        if session.role == .windowApplication { configuration.delegateClass = IronroadSceneDelegate.self }
        return configuration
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

    /// D4 follow-up (Ollie, 25 Sep): "things inside the app ignore quiet
    /// hours." During quiet hours the server holds the visible alert but
    /// sends this content-available push immediately, so an open or
    /// backgrounded app fetches and reacts exactly as it does for a
    /// foreground alert today. There is no `UNNotification` for a silent
    /// push — `willPresent`/`didReceive` above never fire for one — so the
    /// category (needed to route an equipment find) is read directly from
    /// `aps.category` here instead of `content.categoryIdentifier`.
    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        #if DEBUG
            guard !DeveloperLaunchMode.isIsolated else { return .noData }
        #endif
        switch RemoteNotificationRouting.route(userInfo: userInfo) {
        case .ignoredUpdate:
            return .noData
        case .equipmentFound(let categoryIdentifier):
            let handled = EquipmentDiscoveryNotificationSelection.shared.receive(
                userInfo, categoryIdentifier: categoryIdentifier
            )
            return handled ? .newData : .noData
        case .bonusWeekend, .visitor:
            return await IconShortcutWake.shared.eventBegan(isInFront: application.applicationState == .active)
        case .planNudge:
            return .noData
        case .outcome:
            // `.foreground`'s origin never forces navigation to a detail
            // screen (that is `.response`, reserved for an actual user tap);
            // it only readies the banner/inbox state, and only while the app
            // is on screen.
            await PhoneNotificationCoordinator.shared.receive(userInfo: userInfo, origin: .foreground)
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
        // With the app in front the rest's own clock says it, and a run says it itself.
        if TrainAlert.categories.contains(notification.request.content.categoryIdentifier) { completionHandler([]); return }
        #if DEBUG
            guard !DeveloperLaunchMode.isIsolated else { completionHandler([]); return }
        #endif
        if notification.request.content.categoryIdentifier == AppBuildInfo.updateNotificationCategory
            || notification.request.content.categoryIdentifier == WorkoutOutcomeCategoryIdentifier.bonusWeekend.rawValue
            || notification.request.content.categoryIdentifier == WorkoutOutcomeCategoryIdentifier.visitorArrival.rawValue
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
            // These alerts are this device's own, so an isolated app has them too.
            guard !DeveloperLaunchMode.isIsolated || TrainAlert.categories.contains(response.notification.request.content.categoryIdentifier) else {
                completionHandler()
                return
            }
        #endif
        guard response.actionIdentifier != UNNotificationDismissActionIdentifier else {
            completionHandler()
            return
        }
        let userInfo = response.notification.request.content.userInfo
        completionHandler()
        // `PhoneDiaryPushRouter` hands a diaryPush route to whichever
        // `PhoneRootScreen` is mounted, which refreshes the book and opens
        // that tier's celebration, or the diary's own page if it is already
        // acknowledged (`PhoneDiaryCelebrationQueue.handlePushTap`,
        // nt-diary-celebration / nt-diary-notices).
        switch RemoteNotificationRouting.tapRoute(
            categoryIdentifier: response.notification.request.content.categoryIdentifier, userInfo: userInfo
        ) {
        case .workout:
            PhoneWorkoutRouter.shared.pending = true
        case .ignoredUpdate:
            // Tapping an update opens the app normally, without a workout
            // lookup, inbox fallback or seen receipt for a nonexistent
            // workout event.
            return
        case .diaryPush(let payload):
            PhoneDiaryPushRouter.shared.pendingPush = payload
        case .bonusWeekend:
            PhoneBonusWeekendRouter.shared.pending = true
        case .visitor:
            PhoneVisitorRouter.shared.pending = true
        case .planNudge(let payload):
            PhoneForecastNudgeRouter.shared.pending = payload
        case .equipmentFound(let categoryIdentifier):
            _ = EquipmentDiscoveryNotificationSelection.shared.receive(userInfo, categoryIdentifier: categoryIdentifier, isTapped: true)
        case .outcome:
            Task { @MainActor in
                await PhoneNotificationCoordinator.shared.receive(userInfo: userInfo, origin: .response)
            }
        }
    }
}
