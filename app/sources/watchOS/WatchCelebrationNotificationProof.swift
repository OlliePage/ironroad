#if DEBUG
import Foundation
import IronroadCore

/// Real OS categories, permission and long look; fixed in-memory canonical reads.
/// Simulator push supplies event51. No token registration or APNs claim is made.
@MainActor
enum WatchCelebrationNotificationProof {
    static var isRequested: Bool { WatchMasterProof.screen == "celebration-notification" }
    static let eventID = "evt_00000000000000000000000000000051"

    // The app and its notification-response delegate must use this same instance.
    static let coordinator: WatchNotificationCoordinator = {
        precondition(isRequested)
        let api = WatchCelebrationOutcomeAPI(
            unseen: try! outcome(seenAt: nil),
            seen: try! outcome(seenAt: WatchMasterProof.date.addingTimeInterval(1))
        )
        let coordinator = WatchNotificationCoordinator(
            center: SystemWatchNotificationCenter(),
            application: WatchCelebrationNoAPNsApplication(), haptics: SystemWatchHaptics(),
            installation: NotificationInstallation(platform: .watchos,
                storage: WatchCelebrationInstallationStorage()),
            environmentProvider: { nil }, appVersion: "1.0", receiptStorage: .memory()
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)
        return coordinator
    }()

    private static func outcome(seenAt: Date?) throws -> WorkoutOutcomePayload {
        let before = Double(LevelCurve.xp(forLevel: 60))
        let after = Double(LevelCurve.xp(forLevel: 61))
        return try WorkoutOutcomePayload(
            id: eventID, source: .hevy, sourceWorkoutID: "celebration-notification-workout",
            workoutID: "celebration-notification-workout", workoutTitle: "Conditioning workout",
            occurredAt: WatchMasterProof.date.addingTimeInterval(-300), finalizedAt: WatchMasterProof.date,
            energyXP: .init(status: .neutralUnavailable, tier: nil,
                multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: after - before, totalLevelBefore: Skill.allCases.count + 59,
            totalLevelAfter: Skill.allCases.count + 60,
            skillAwards: [.init(skill: .conditioning, xpAwarded: after - before,
                totalXPBefore: before, totalXPAfter: after, levelBefore: 60, levelAfter: 61)],
            reward: nil,
            presentation: .init(contentVersion: 1, category: .levelUp, categoryIdentifier: .levelUp,
                title: "Congratulations!", body: "Your Conditioning level is now 61.",
                iconToken: .skill(.conditioning), actionIdentifier: .viewLevels, actionTitle: "View levels",
                route: .workoutOutcome), seenAt: seenAt
        ).validated()
    }
}

@MainActor
private final class WatchCelebrationNoAPNsApplication: WatchRemoteNotificationApplication {
    let isInBackground = false
    // Keep the actual permission flow without asking Apple for a device token.
    func registerForRemoteNotifications() {}
    func unregisterForRemoteNotifications() {}
}
#endif
