import Foundation
import IronroadCore

/// Why a sell or buy attempt was refused, before anything was written.
public enum ShopTransactionRefusal: Sendable, Equatable {
    /// `IRONROAD_SHOP_OPEN` is off.
    case closed

    // Selling: each is `409 shop_refuses` with a `reason`.
    case unknownItem
    case worn
    case ledgerSide
    /// Nobody has decided what it is worth (`KineticsPrices`).
    case unpriced
    /// Requested more than is currently held.
    case insufficientHeld
    /// Food or a potion the open encounter's board counts on (decision 10):
    /// resuming replays the fight with the bag it opened with, so selling it
    /// would leave the fight unable to be submitted. Surplus still sells.
    case heldForOpenFight

    // Buying: each has a response of its own. There is no full-bag refusal,
    // because `SQLiteFightStore.submit` applies none to a fight's drops.
    case notInStock
    case insufficientKinetics

    /// Zero, below zero, or more than one trade may move.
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
/// Kinetics, buy a stocked item with them. Every trade is one SQLite
/// transaction with its ledger row.
public protocol ShopStore: Sendable {
    func stock(at date: Date, for user: UserID) async throws -> ShopPayload

    func sell(
        _ request: ShopTransactionRequest, at date: Date, for user: UserID
    ) async throws -> ShopTransactionResult

    func buy(
        _ request: ShopTransactionRequest, at date: Date, for user: UserID
    ) async throws -> ShopTransactionResult
}
