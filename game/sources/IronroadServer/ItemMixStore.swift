import Foundation
import IronroadCore

public enum ItemMixResult: Sendable, Equatable {
    case mixed(ItemMixResponse)
    case insufficientIngredients
    case requestConflict
}

public protocol ItemMixStore: Sendable {
    func mix(_ request: ItemMixRequest, at date: Date, for user: UserID) async throws -> ItemMixResult
}
