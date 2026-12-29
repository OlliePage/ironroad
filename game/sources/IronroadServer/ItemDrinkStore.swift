import Foundation
import IronroadCore

public enum ItemDrinkResult: Sendable, Equatable {
    case drunk(ItemDrinkResponse)
    case noEffect
    /// The drink that waits.
    case alreadyWaiting(ItemID)
    case notHeld
    case requestConflict
}

public protocol ItemDrinkStore: Sendable {
    func drink(_ request: ItemDrinkRequest, at date: Date, for user: UserID) async throws -> ItemDrinkResult
}
