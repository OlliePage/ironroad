#if DEBUG
import Foundation
import IronroadCore

/// Fixed reads through the real coordinator, sheet, render receipt and action.
/// This fixture owns only memory; the native notification proof stays separate.
@MainActor
enum WatchCelebrationOutcomeProof {
    static var isRequested: Bool { WatchMasterProof.screen == "celebration-outcome" || showsABox }
    static let eventID = "evt_00000000000000000000000000000415"

    /// A workout with a loot box, and its iPhone and server.
    /// - `box-outcome`: the player has opened it on the iPhone since.
    /// - `box-shut`: it waits, and the Watch opens it. `box-long`: seven kinds of everyday item come out.
    /// - `box-away`: it waits, and the iPhone is out of reach.
    private static var showsABox: Bool { ["box-outcome", "box-shut", "box-long", "box-away"].contains(WatchMasterProof.screen) }
    private static var boxIsOpen = WatchMasterProof.screen == "box-outcome"
    private static let boxItems: [SessionDropItemPayload] = WatchMasterProof.screen == "box-long"
        ? ["lamp_lesser", "fragment_iron_frame", "fragment_ash_icons", "fragment_moor_palette", "stack_pin_dirk", "whey_shake",
           "whey_lump"].map { .init(itemID: $0, quantity: 1) }
        : [.init(itemID: "lamp_lesser", quantity: 2), .init(itemID: "leather_hood", quantity: 1)]

    static var drops: SessionDropsPayload {
        .init(bundles: [.init(workoutID: "box-proof-workout", occurredAt: WatchMasterProof.date,
                              state: boxIsOpen ? .opened : .unopened, items: boxItems)], fragmentSets: [])
    }

    static func openBox(_ dropID: String) async throws -> OpenDropsResponse {
        try await Task.sleep(for: .milliseconds(500))
        if WatchMasterProof.screen == "box-away" { throw DropRelayFailure.phoneAway }
        let isRepeat = boxIsOpen
        boxIsOpen = true
        return .init(workoutID: dropID, items: boxItems, opened: true, duplicate: isRepeat, newItemIDs: isRepeat ? [] : ["leather_hood"])
    }

    static func coordinator() -> WatchNotificationCoordinator {
        precondition(isRequested)
        let services = WatchCelebrationOutcomeServices()
        let result = showsABox ? boxOutcome : outcome
        let api = WatchCelebrationOutcomeAPI(
            unseen: try! result(nil),
            seen: try! result(WatchMasterProof.date.addingTimeInterval(1))
        )
        let coordinator = WatchNotificationCoordinator(
            center: services, application: services, haptics: services,
            installation: NotificationInstallation(platform: .watchos,
                storage: WatchCelebrationInstallationStorage()),
            environmentProvider: { nil }, appVersion: "1.0", receiptStorage: .memory()
        )
        coordinator.configure(clientProvider: { api }, retryImmediately: false)
        return coordinator
    }

    private static func outcome(seenAt: Date?) throws -> WorkoutOutcomePayload {
        let gains: [(skill: Skill, before: Int, after: Int)] = [(.chest, 29, 30), (.triceps, 11, 12)]
        let awards = gains.map { gain in
            let before = Double(LevelCurve.xp(forLevel: gain.before))
            let after = Double(LevelCurve.xp(forLevel: gain.after))
            return WorkoutOutcomeSkillAward(skill: gain.skill, xpAwarded: after - before,
                totalXPBefore: before, totalXPAfter: after,
                levelBefore: gain.before, levelAfter: gain.after)
        }
        let before = Skill.allCases.count + gains.reduce(0) { $0 + $1.before - 1 }
        let after = Skill.allCases.count + gains.reduce(0) { $0 + $1.after - 1 }
        return try WorkoutOutcomePayload(
            id: eventID, source: .hevy, sourceWorkoutID: "celebration-proof-workout",
            workoutID: "celebration-proof-workout", workoutTitle: "Chest and triceps",
            occurredAt: WatchMasterProof.date.addingTimeInterval(-300), finalizedAt: WatchMasterProof.date,
            energyXP: .init(status: .neutralUnavailable, tier: nil,
                multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: awards.reduce(0) { $0 + $1.xpAwarded },
            totalLevelBefore: before, totalLevelAfter: after, skillAwards: awards, reward: nil,
            presentation: .init(contentVersion: 1, category: .levelUp, categoryIdentifier: .levelUp,
                title: "2 levels gained!", body: "Chest 29 → 30 · Triceps 11 → 12.",
                iconToken: .skill(.chest), actionIdentifier: .viewLevels, actionTitle: "View levels",
                route: .workoutOutcome), seenAt: seenAt
        ).validated()
    }

    private static func boxOutcome(seenAt: Date?) throws -> WorkoutOutcomePayload {
        let before = Double(LevelCurve.xp(forLevel: 29)), totalLevel = Skill.allCases.count + 28
        return try WorkoutOutcomePayload(
            id: eventID, source: .hevy, sourceWorkoutID: "box-proof-workout",
            workoutID: "box-proof-workout", workoutTitle: "Push workout",
            occurredAt: WatchMasterProof.date.addingTimeInterval(-300), finalizedAt: WatchMasterProof.date,
            energyXP: .init(status: .neutralUnavailable, tier: nil,
                multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: 831, totalLevelBefore: totalLevel, totalLevelAfter: totalLevel,
            skillAwards: [.init(skill: .chest, xpAwarded: 831, totalXPBefore: before, totalXPAfter: before + 831,
                levelBefore: 29, levelAfter: 29)],
            reward: .sealed(dropID: "box-proof-workout"),
            presentation: .init(contentVersion: 3, category: .rewardReady, categoryIdentifier: .rewardReady,
                title: "Loot found", body: "831 XP earned from Push workout. A loot box is waiting.",
                iconToken: .adventureLog, actionIdentifier: .openLoot, actionTitle: "Open loot",
                route: .workoutOutcome), seenAt: seenAt
        ).validated()
    }
}

actor WatchCelebrationOutcomeAPI: WatchWorkoutOutcomeAPI {
    let unseen: WorkoutOutcomePayload
    let seen: WorkoutOutcomePayload

    init(unseen: WorkoutOutcomePayload, seen: WorkoutOutcomePayload) {
        self.unseen = unseen
        self.seen = seen
    }

    func inboxItem(eventID: String) async throws -> ProgressionInboxItem {
        guard eventID == unseen.id else { throw WorkoutOutcomeClientError.notFound }
        return .outcome(unseen)
    }

    func markItemSeen(eventID: String) async throws -> ProgressionInboxItem {
        guard eventID == unseen.id else { throw WorkoutOutcomeClientError.notFound }
        return .outcome(seen)
    }

    func registerPush(installationID: String, platform: NotificationPushPlatform,
        environment: NotificationPushEnvironment, token: Data, expectedRevision: Int?,
        appVersion: String) async throws -> DevicePushRegistrationResult {
        throw WorkoutOutcomeClientError.invalidRequest
    }

    func disablePush(installationID: String, platform: NotificationPushPlatform,
        token: Data, expectedRevision: Int) async throws -> DevicePushDisableResult {
        throw WorkoutOutcomeClientError.invalidRequest
    }

    func updateTimeZone(installationID: String, platform: NotificationPushPlatform,
        timeZone: String) async throws -> Bool {
        throw WorkoutOutcomeClientError.invalidRequest
    }

    func pushRegistration(installationID: String, platform: NotificationPushPlatform)
        async throws -> PushServerRegistration<NotificationPushEnvironment> {
        throw WorkoutOutcomeClientError.invalidRequest
    }
}

@MainActor
private final class WatchCelebrationOutcomeServices: WatchNotificationCenterClient,
    WatchRemoteNotificationApplication, WatchHapticPlaying
{
    func registerPhaseOneCategories() {}
    func authorizationState() async -> WatchNotificationAuthorizationState { .notDetermined }
    func requestAuthorization() async throws -> Bool { throw WorkoutOutcomeClientError.invalidRequest }
    let isInBackground = false
    func registerForRemoteNotifications() {
        preconditionFailure("Canonical outcome fixture must not register for remote notifications")
    }
    func play(_ haptic: WatchOutcomeHaptic) {}
}

actor WatchCelebrationInstallationStorage: NotificationInstallationStorage {
    private var values: [String: Data] = [:]
    func load(account: String) -> Data? { values[account] }
    func store(_ data: Data, account: String) { values[account] = data }
    func accounts() -> [String] { Array(values.keys) }
}
#endif
