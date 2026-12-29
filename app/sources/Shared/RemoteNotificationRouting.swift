import Foundation
import IronroadCore

/// Decodes the custom `"ironroad"` push dictionary (nt-diary-notices' wire
/// contract) into Core's `DiaryTierPushPayload`. Kept in the app layer
/// rather than Core (coordinator review, 28 Sep — merging PR #240 kept
/// master's Core struct, whose memberwise `init` takes typed `DiaryID`/
/// `DiaryTier` for the server side, not the wire's raw strings), so this
/// round-trips through `Codable`/`JSONSerialization` instead of a second
/// initializer Core does not need.
extension DiaryTierPushPayload {
    static func from(userInfo: [AnyHashable: Any]) -> Self? {
        guard let raw = userInfo["ironroad"] as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: raw),
              let payload = try? JSONDecoder().decode(Self.self, from: data),
              payload.kind == "diaryTier" else { return nil }
        return payload
    }
}

/// Decodes a planner nudge's `"plan_nudge"` push dictionary
/// (`pr-xp-forecast-nudges`): which forecast screen a tap opens.
extension XPForecastNudgePushPayload {
    static func from(userInfo: [AnyHashable: Any]) -> Self? {
        guard let raw = userInfo["plan_nudge"] as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: raw) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}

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
    /// The operator's manual "update available" push (`tools/scripts/SendUpdatePush.swift`,
    /// outside the outbox): carries no workout event and must reach neither
    /// the equipment nor the outcome path below.
    case ignoredUpdate
    case equipmentFound(categoryIdentifier: String)
    /// A planner nudge has no outcome to fetch; nothing happens until a tap.
    case planNudge
    case bonusWeekend
    /// A visitor's arrival is not a result either; the board opens on a tap.
    case visitor
    case outcome
}

/// Where a *tapped* notification (`userNotificationCenter(_:didReceive
/// response:)`) sends the player, as opposed to `RemoteNotificationRoute`
/// above, which is the silent/foreground delivery decision. A diaryTier or
/// whole-diary push (nt-diary-celebration/nt-diary-notices) carries none of
/// the workout-outcome shape's `schema_version`/`event_id`/`route` fields at
/// all — it is custom `"ironroad"` data alongside the ordinary alert — so it
/// is checked ahead of, and instead of, the outcome/equipment categories.
enum RemoteNotificationTapRoute: Equatable {
    /// The rest between two sets is over, or the time of a run is up (`TrainAlert`).
    case workout
    case ignoredUpdate
    case diaryPush(DiaryTierPushPayload)
    case planNudge(XPForecastNudgePushPayload)
    case bonusWeekend
    /// Somebody has come: who, and what they ask (`it-random-events-ui`).
    case visitor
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
        if categoryIdentifier == WorkoutOutcomeCategoryIdentifier.bonusWeekend.rawValue { return .bonusWeekend }
        if categoryIdentifier == WorkoutOutcomeCategoryIdentifier.visitorArrival.rawValue { return .visitor }
        if categoryIdentifier == WorkoutOutcomeCategoryIdentifier.planNudge.rawValue {
            return .planNudge
        }
        return .outcome
    }

    /// `categoryIdentifier` comes from the tapped `UNNotification` itself
    /// (`response.notification.request.content.categoryIdentifier`), never
    /// re-read from `userInfo["aps"]["category"]` — `IronroadAppDelegate`
    /// is the one place that distinction matters, and this keeps it exact.
    static func tapRoute(categoryIdentifier: String?, userInfo: [AnyHashable: Any]) -> RemoteNotificationTapRoute {
        // First, because it came from this device and there is no result to look up.
        if let categoryIdentifier, TrainAlert.categories.contains(categoryIdentifier) { return .workout }
        guard categoryIdentifier != AppBuildInfo.updateNotificationCategory else {
            return .ignoredUpdate
        }
        if let diaryPush = DiaryTierPushPayload.from(userInfo: userInfo) {
            return .diaryPush(diaryPush)
        }
        if categoryIdentifier == WorkoutOutcomeCategoryIdentifier.bonusWeekend.rawValue { return .bonusWeekend }
        if categoryIdentifier == WorkoutOutcomeCategoryIdentifier.visitorArrival.rawValue { return .visitor }
        if categoryIdentifier == WorkoutOutcomeCategoryIdentifier.planNudge.rawValue {
            // A nudge whose payload cannot be read still never reaches the
            // outcome path, which would look up an event that is not one.
            return XPForecastNudgePushPayload.from(userInfo: userInfo).map { .planNudge($0) } ?? .ignoredUpdate
        }
        if categoryIdentifier == WorkoutOutcomeCategoryIdentifier.equipmentFound.rawValue {
            return .equipmentFound(categoryIdentifier: categoryIdentifier ?? "")
        }
        return .outcome
    }
}
