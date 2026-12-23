import Foundation
import IronroadCore

public enum ItemDrinkResult: Sendable, Equatable {
    case drunk(ItemDrinkResponse)
    case noEffect
    case alreadyWaiting
    case notHeld
    case requestConflict
}

public protocol ItemDrinkStore: Sendable {
    func drink(_ request: ItemDrinkRequest, at date: Date, for user: UserID) async throws -> ItemDrinkResult
}
