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
        .levelUp, .rewardReady, .decayWarning, .correction, .visitorArrival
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
}
