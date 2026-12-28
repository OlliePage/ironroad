import Foundation
import IronroadCore

/// Why a piece was not mended. Nothing was written, and nothing was paid.
public enum MendRefusal: Sendable, Equatable {
    /// `IRONROAD_GEAR_WEAR` is off, so nothing wears either.
    case closed
    /// The player has not rested at a campfire yet.
    case noCampfire
    /// Not a piece that wears out.
    case notMendable
    case notHeld
    /// It has lost nothing yet, so mending it would buy nothing.
    case stillGood
    case noSpare
    case insufficientKinetics
}

public enum MendResult: Sendable, Equatable {
    case mended(MendReceipt)
    /// The same transaction id for another piece or another payment.
    case conflict
    case refused(MendRefusal)
}

/// What wears a player's gear out, and what makes it good again. One switch
/// holds both, so nothing can wear where nothing can be mended.
public protocol GearMendStore: Sendable {
    /// The workouts behind each piece since it was last mended. Nil while
    /// nothing wears.
    func wear(for user: UserID) async throws -> [ItemID: Int]?
    func mending(for user: UserID) async throws -> MendingPayload
    func mend(_ request: MendRequest, at date: Date, for user: UserID) async throws -> MendResult
}
