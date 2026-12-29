import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// Review, 25 Sep, should-fix: the previous version of the two app-delegate
/// `didReceiveRemoteNotification` methods this file's function replaces had
/// no test of their own — the AppsTests suites that shipped alongside them
/// exercised `WatchNotificationCoordinator.receive`/
/// `EquipmentDiscoveryNotificationSelection.receive` directly, methods
/// neither delegate change touched, so those tests would still pass with the
/// routing reverted. This suite is that missing coverage, for every category
/// a silent quiet-hours wake-up (or an ordinary alert) can carry.
@Suite("Remote notification routing")
struct RemoteNotificationRoutingTests {
    private static let eventID = "evt_0123456789abcdef0123456789abcdef"

    @Test("The operator's manual update push is ignored, never routed to either coordinator")
    func updatePushIsIgnored() {
        let userInfo: [AnyHashable: Any] = [
            "aps": ["category": AppBuildInfo.updateNotificationCategory]
        ]
        #expect(RemoteNotificationRouting.route(userInfo: userInfo) == .ignoredUpdate)
    }

    @Test("An equipment-found push routes to the equipment path with its category")
    func equipmentFoundPushRoutesToEquipment() {
        let userInfo: [AnyHashable: Any] = [
            "schema_version": 1,
            "event_id": Self.eventID,
            "route": "workout_outcome",
            "aps": ["category": WorkoutOutcomeCategoryIdentifier.equipmentFound.rawValue, "content-available": 1]
        ]
        #expect(RemoteNotificationRouting.route(userInfo: userInfo)
            == .equipmentFound(categoryIdentifier: WorkoutOutcomeCategoryIdentifier.equipmentFound.rawValue))
    }

    @Test("Every other outcome category routes to the outcome path", arguments: [
        WorkoutOutcomeCategoryIdentifier.workoutSummary,
        .levelUp, .rewardReady, .decayWarning, .correction
    ])
    func otherCategoriesRouteToOutcome(_ category: WorkoutOutcomeCategoryIdentifier) {
        let userInfo: [AnyHashable: Any] = [
            "schema_version": 1,
            "event_id": Self.eventID,
            "route": "workout_outcome",
            "aps": ["category": category.rawValue, "content-available": 1]
        ]
        #expect(RemoteNotificationRouting.route(userInfo: userInfo) == .outcome)
    }

    @Test("A payload with no aps.category at all still routes to the outcome path, never crashing")
    func missingCategoryRoutesToOutcome() {
        #expect(RemoteNotificationRouting.route(userInfo: [:]) == .outcome)
        #expect(RemoteNotificationRouting.route(userInfo: ["aps": [String: Any]()]) == .outcome)
    }

    // MARK: - A visitor's arrival (it-random-events-ui)

    @Test("A visitor's arrival is never looked up as a result: nothing happens until a tap, which opens the visitor")
    func visitorArrival() {
        let category = WorkoutOutcomeCategoryIdentifier.visitorArrival.rawValue
        let userInfo: [AnyHashable: Any] = [
            "schema_version": 1,
            "event_id": Self.eventID,
            "route": "workout_outcome",
            "aps": ["category": category, "content-available": 1]
        ]
        #expect(RemoteNotificationRouting.route(userInfo: userInfo) == .visitor)
        #expect(RemoteNotificationRouting.tapRoute(categoryIdentifier: category, userInfo: userInfo) == .visitor)
    }

    // MARK: - Planner nudges (pr-xp-forecast-nudges)

    private static var planNudgeInfo: [AnyHashable: Any] {
        [
            "schema_version": 1,
            "event_id": eventID,
            "route": "plan_nudge",
            "aps": ["category": WorkoutOutcomeCategoryIdentifier.planNudge.rawValue],
            "plan_nudge": ["nudge": "sessionSlipped", "day": "2026-10-07", "planID": "plan-02"]
        ]
    }

    @Test("A planner nudge never reaches the outcome path, which would look up an event that is not one")
    func planNudgeSkipsOutcome() {
        #expect(RemoteNotificationRouting.route(userInfo: Self.planNudgeInfo) == .planNudge)
    }

    @Test("A tapped planner nudge carries the screen it names")
    func tappedPlanNudge() {
        #expect(RemoteNotificationRouting.tapRoute(
            categoryIdentifier: WorkoutOutcomeCategoryIdentifier.planNudge.rawValue, userInfo: Self.planNudgeInfo)
            == .planNudge(.init(nudge: .sessionSlipped, day: "2026-10-07", planID: "plan-02")))
    }

    @Test("A tapped planner nudge whose payload cannot be read opens the app and nothing else")
    func unreadablePlanNudge() {
        var userInfo = Self.planNudgeInfo
        userInfo["plan_nudge"] = ["nudge": "somethingNew", "day": "2026-10-07"]
        #expect(RemoteNotificationRouting.tapRoute(
            categoryIdentifier: WorkoutOutcomeCategoryIdentifier.planNudge.rawValue, userInfo: userInfo) == .ignoredUpdate)
    }

    // MARK: - Tap routing (nt-diary-celebration / nt-diary-notices)

    @Test("A tapped diaryTier push routes to the diary path, ahead of the outcome route")
    func tappedDiaryTierPushRoutesToDiaryPush() {
        let userInfo: [AnyHashable: Any] = [
            "aps": ["alert": ["title": "Barbell Diary", "body": "Medium tier complete"]],
            "ironroad": ["kind": "diaryTier", "diary": "barbell", "tier": "medium", "diaryComplete": false]
        ]
        #expect(RemoteNotificationRouting.tapRoute(categoryIdentifier: nil, userInfo: userInfo)
            == .diaryPush(DiaryTierPushPayload(diary: "barbell", tier: .medium, diaryComplete: false)))
    }

    @Test("A tapped whole-diary push decodes diaryComplete through the same tap route")
    func tappedDiaryCompletePushRoutesToDiaryPush() {
        let userInfo: [AnyHashable: Any] = [
            "ironroad": ["kind": "diaryTier", "diary": "hills", "tier": "elite", "diaryComplete": true]
        ]
        #expect(RemoteNotificationRouting.tapRoute(categoryIdentifier: nil, userInfo: userInfo)
            == .diaryPush(DiaryTierPushPayload(diary: "hills", tier: .elite, diaryComplete: true)))
    }

    @Test("The diary path takes priority even when the notification also carries an outcome category")
    func diaryPushOutranksAnOutcomeCategory() {
        let userInfo: [AnyHashable: Any] = [
            "schema_version": 1,
            "event_id": Self.eventID,
            "route": "workout_outcome",
            "aps": ["category": WorkoutOutcomeCategoryIdentifier.levelUp.rawValue],
            "ironroad": ["kind": "diaryTier", "diary": "barbell", "tier": "easy", "diaryComplete": false]
        ]
        #expect(RemoteNotificationRouting.tapRoute(
            categoryIdentifier: WorkoutOutcomeCategoryIdentifier.levelUp.rawValue, userInfo: userInfo
        ) == .diaryPush(DiaryTierPushPayload(diary: "barbell", tier: .easy, diaryComplete: false)))
    }

    @Test("A tapped update push is still ignored ahead of the diary check")
    func tappedUpdatePushIsIgnored() {
        #expect(RemoteNotificationRouting.tapRoute(
            categoryIdentifier: AppBuildInfo.updateNotificationCategory, userInfo: [:]
        ) == .ignoredUpdate)
    }

    @Test("A tapped alert of a rest or of a run opens the workout, and is never looked up as a result", arguments: [RestAlert.category, TimeAlert.category])
    func tappedRestAlertOpensTheWorkout(_ category: String) {
        #expect(RemoteNotificationRouting.tapRoute(categoryIdentifier: category, userInfo: [:]) == .workout)
    }

    @Test("A tapped equipment-found push still routes to equipment when there is no diary data")
    func tappedEquipmentFoundPushRoutesToEquipment() {
        let userInfo: [AnyHashable: Any] = [
            "schema_version": 1, "event_id": Self.eventID, "route": "workout_outcome"
        ]
        #expect(RemoteNotificationRouting.tapRoute(
            categoryIdentifier: WorkoutOutcomeCategoryIdentifier.equipmentFound.rawValue, userInfo: userInfo
        ) == .equipmentFound(categoryIdentifier: WorkoutOutcomeCategoryIdentifier.equipmentFound.rawValue))
    }

    @Test("A tapped ordinary outcome push, with no diary data, still routes to the outcome path")
    func tappedOutcomePushRoutesToOutcome() {
        let userInfo: [AnyHashable: Any] = [
            "schema_version": 1, "event_id": Self.eventID, "route": "workout_outcome"
        ]
        #expect(RemoteNotificationRouting.tapRoute(
            categoryIdentifier: WorkoutOutcomeCategoryIdentifier.levelUp.rawValue, userInfo: userInfo
        ) == .outcome)
    }

    // MARK: - DiaryTierPushPayload.from(userInfo:) (coordinator review 28
    // Sep: merging PR #240 kept master's Core struct, whose typed
    // `DiaryID`/`DiaryTier` init has no room for the wire's raw strings, so
    // this decoder lives here rather than in IronroadCoreTests. The tests
    // above already exercise it indirectly through `tapRoute`; these two
    // close the direct-decode gap the old Core-level suite covered.)

    @Test("Returns nil for a push with no ironroad custom data")
    func decodeNilWithoutCustomData() {
        let userInfo: [AnyHashable: Any] = ["aps": ["alert": "Some other push"]]
        #expect(DiaryTierPushPayload.from(userInfo: userInfo) == nil)
    }

    @Test("Returns nil for an unrelated ironroad kind, rather than throwing")
    func decodeNilForOtherKind() {
        let userInfo: [AnyHashable: Any] = ["ironroad": ["kind": "somethingElse"]]
        #expect(DiaryTierPushPayload.from(userInfo: userInfo) == nil)
    }
}
