import Foundation
import IronroadCore

/// Why a sell or buy attempt was refused, before anything was written.
public enum ShopTransactionRefusal: Sendable, Equatable {
    // Sell-side (Decision 3 of `docs/superpowers/plans/2026-09-06-coins-and-shop.md`):
    // reported at the route as `409 shop_refuses` with a `reason`.
    case unknownItem
    case isCoins
    case worn
    case ledgerSide
    /// Requested more than is currently held.
    case insufficientHeld
    /// Food or a potion the open encounter's board counts on (decision 10):
    /// resuming replays the fight with the bag it opened with, so selling it
    /// would leave the fight unable to be submitted. Surplus still sells.
    case heldForOpenFight

    // Buy-side (Decision 4): each its own named route response. There is no
    // full-bag refusal here because `SQLiteFightStore.submit` applies none
    // when it credits a fight's drops — buying follows that same precedent
    // exactly, per the plan's own "a full bag whatever the fight store does".
    case notInStock
    case insufficientCoins

    /// A zero or negative quantity. The route is expected to catch this as a
    /// malformed request before it ever reaches the store; kept here too so
    /// the store never has to rely on that.
    case invalidQuantity
}

/// The outcome of one attempted `POST /shop/sell` or `POST /shop/buy`.
public enum ShopTransactionResult: Sendable, Equatable {
    case recorded(ShopTransactionResponse)
    /// The same transaction id, the same `{kind, itemID, quantity}`,
    /// replayed: nothing written twice.
    case duplicate(ShopTransactionResponse)
    /// The same transaction id under a different body.
    case conflict
    case refused(ShopTransactionRefusal)
}

/// The merchant's three verbs: read today's stock, sell a bag item for
/// coins, buy a stocked item with coins. Every write is one SQLite
/// transaction with its audit row (Decision 5).
public protocol ShopStore: Sendable {
    func stock(at date: Date, for user: UserID) async throws -> ShopPayload

    func sell(
        _ request: ShopTransactionRequest, at date: Date, for user: UserID
    ) async throws -> ShopTransactionResult

    func buy(
        _ request: ShopTransactionRequest, at date: Date, for user: UserID
    ) async throws -> ShopTransactionResult
}
