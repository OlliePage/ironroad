import Foundation
import IronroadCore

/// The decision made from a remote notification's payload alone: which of
/// the three things `IronroadAppDelegate.application(_:didReceiveRemoteNotification:)`
/// and `IronroadWatchAppDelegate.didReceiveRemoteNotification(_:)` do next.
///
/// Extracted so this decision has its own test coverage (review, 25 Sep,
/// should-fix: the two new app-delegate methods it replaces read the same
/// inline logic, untested — the app tests that shipped alongside them
/// exercised `WatchNotificationCoordinator.receive`/
/// `EquipmentDiscoveryNotificationSelection.receive` directly, methods this
/// change never touched, so they would still pass with the delegate routing
/// reverted). Both delegates still perform the actual side effects
/// themselves (each coordinator is a platform-specific `@MainActor` singleton
/// this file must not depend on), but the routing decision itself is now
/// identical, shared code.
enum RemoteNotificationRoute: Equatable {
    /// The operator's manual "update available" push (`scripts/SendUpdatePush.swift`,
    /// outside the outbox): carries no workout event and must reach neither
    /// the equipment nor the outcome path below.
    case ignoredUpdate
    case equipmentFound(categoryIdentifier: String)
    case outcome
}

enum RemoteNotificationRouting {
    /// Reads `aps.category` directly rather than a `UNNotification`'s own
    /// `categoryIdentifier`: a `.silentBackground` delivery (D4 follow-up,
    /// Ollie 25 Sep) carries no `alert`, so there is no `UNNotification` for
    /// it at all — `willPresent`/`didReceive` never fire for one — and this
    /// is the only place either delegate reads that category for one.
    static func route(userInfo: [AnyHashable: Any]) -> RemoteNotificationRoute {
        let categoryIdentifier = (userInfo["aps"] as? [String: Any])?["category"] as? String
        guard categoryIdentifier != AppBuildInfo.updateNotificationCategory else {
            return .ignoredUpdate
        }
        if categoryIdentifier == WorkoutOutcomeCategoryIdentifier.equipmentFound.rawValue {
            return .equipmentFound(categoryIdentifier: categoryIdentifier ?? "")
        }
        return .outcome
    }
}
