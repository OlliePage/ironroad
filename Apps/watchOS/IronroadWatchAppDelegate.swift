import Foundation
import HealthKit
import IronroadCore
import WatchKit
@preconcurrency import UserNotifications

@MainActor
final class IronroadWatchAppDelegate: NSObject, WKApplicationDelegate,
    @preconcurrency UNUserNotificationCenterDelegate
{
    /// The workout, for the system's own calls. Set as the app starts.
    static weak var train: WatchTrain?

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
        if BesideTrial.isOn {
            BesideTrial.say("the app opened \(BesideTrial.phase.map { "for \($0)" } ?? "with no arguments")")
            let phase = BesideTrial.phase
            Task { @MainActor in
                if phase == "health" {
                    let health = WatchWorkoutSession()
                    await health.ask(for: WorkoutRecordingKind(activity: .running, isIndoor: false))
                    BesideTrial.say("Health lets the Watch save workouts: \(HKHealthStore().authorizationStatus(for: .workoutType()) == .sharingAuthorized)")
                }
                BesideTrial.say("A4 the Watch has \(Self.train?.store.unsent.count ?? -1) workouts waiting to be sent, and one in hand: \(Self.train?.store.workout != nil)")
                if phase == "count" { await BesideTrial.countWorkouts("on the Watch, at the end") }
                if phase == "handle" { _ = await Self.train?.beside?.asked(nil) }
                BesideTrial.say("phase \(phase ?? "none") done")
            }
        }
        #endif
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

    /// The app closed in the middle of a workout, and Apple's session went on without it.
    func handleActiveWorkoutRecovery() {
        BesideTrial.say("Apple opened the Watch's app again for a session that was going")
        Task { @MainActor in
            await Self.train?.recoverSession()
            await Self.train?.throwAwayHelper()
        }
    }

    /// START was pressed on the iPhone, which would have this Watch help.
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        let kind = WorkoutConfiguration.kind(workoutConfiguration)
        BesideTrial.say("Q8 the Watch was asked to handle \(kind.map { "\($0.activity.rawValue)" } ?? "a lift")")
        Task { @MainActor in
            let isHelping = await Self.train?.beside?.asked(kind)
            BesideTrial.say("the Watch helps: \(String(describing: isHelping))")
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
            // Nobody taps a silent push, whether the app is active or the wrist is down.
            await Self.notificationCoordinator.receive(userInfo: userInfo, isTapped: false)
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
        if TrainAlert.categories.contains(notification.request.content.categoryIdentifier) {
            // The rest's or the run's own page is in front, and it taps the wrist.
            completionHandler([])
            return
        }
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
                isTapped: false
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
        if TrainAlert.categories.contains(response.notification.request.content.categoryIdentifier) {
            completionHandler()
            Task { @MainActor in WatchRestSelection.shared.tappedAt = Date() }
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
                isTapped: true
            )
        }
    }
}
