import Foundation
import IronroadCore

/// Why a lamp spend was refused, before anything was written.
public enum LampSpendRefusal: Sendable, Equatable {
    /// The item is unknown, or is not one of the four lamps.
    case notALamp
    /// Fewer lamps of that grade are in the bag than the request rubs.
    case insufficientHeld
    /// A lamp in the batch would land on a skill already at 99.
    case skillAtMaximumLevel
    /// Zero, negative, or above `LampSpendConstants.maximumQuantity`.
    case invalidQuantity
}

/// The outcome of one attempted `POST /bag/lamps/spend`.
public enum LampSpendResult: Sendable, Equatable {
    case recorded(LampSpendResponse)
    /// The same request id and the same body, replayed: nothing written twice.
    case duplicate(LampSpendResponse)
    /// The same request id under a different body.
    case conflict
    case refused(LampSpendRefusal)
}

/// Rubbing lamps from the bag (`it-lamps`). One call removes the lamps and
/// pays their XP as granted XP in a single transaction.
public protocol LampStore: Sendable {
    func spend(_ request: LampSpendRequest, at date: Date, for user: UserID) async throws -> LampSpendResult
}
