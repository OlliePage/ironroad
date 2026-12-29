import Foundation
import IronroadCore

/// What the iPhone's switches say for the account this Watch is set up with.
struct WatchOutingPermission: Equatable, Sendable {
    let scope: String
    /// "Recorded workouts". Nil means not known, which changes nothing.
    let readsOutings: Bool?
    /// "Watch can make changes" is off.
    let changesOff: Bool
    /// False while the iPhone can get no key for this Watch. What is kept stays:
    /// that can change, and it is not the player's "off".
    var isPossible = true

    var isOff: Bool { changesOff || readsOutings == false }
}

/// How the server answered one outing.
enum WatchOutingSendResult: Sendable {
    /// 200, a repeat and a "Same activity?" included.
    case taken(HealthActivityReceiptPayload)
    /// 409: the server holds this outing already, with other figures.
    case alreadyHeld
    /// 400: never to be sent again.
    case rejected
    /// 429
    case busy
    /// Anything else. A 404 or 5xx is `.serverBusy`, a 401 `.needsKey` and a
    /// 403 `.notAllowed`.
    case wait(WatchOutingWait)
}

/// How the server answered for the visitor.
enum WatchVisitResult: Sendable {
    case settled(RandomEventCompletionReceipt)
    /// 400, 404 or 409: this will never settle him.
    case refused
    case busy
    case wait(WatchOutingWait)
}

/// The only way an outing leaves the Watch. After a 401 the sender asks the
/// iPhone for a new key; the store only stops.
@MainActor
protocol WatchOutingSending: AnyObject {
    func sendOuting(_ body: Data) async -> WatchOutingSendResult
    /// Nil when the server did not say.
    func visits() async -> RandomEventsPayload?
    func completeVisit(_ eventID: Int64, body: Data) async -> WatchVisitResult
}

/// Something that a round of sending changed on the server: an outing, or the visitor.
struct WatchOutingNews: Equatable, Sendable {
    /// The newest outing taken for the first time and already paid. Its result
    /// is the one filed under `activityID`.
    let newest: HealthActivityReceiptPayload?
    let settledVisitor: Bool
}
