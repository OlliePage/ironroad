import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// The merchant, over `bag_item`. `.stock` still reads today's rotation and
/// the caller's coin balance (`GET /shop`), but `sell` and `buy` (`POST
/// /shop/sell`/`/shop/buy`) both refuse every request outright: Coins are
/// retired (Ollie, 24 Sep 2026 — "just remove coins from the game now ...
/// we use kinetics here"), and no client has ever shipped against either
/// route (see `docs/superpowers/plans/2026-09-24-it-coins-removed.md`), so
/// the shop closes rather than being repriced in this item. The former
/// sell/buy machinery — `perform`'s shared transaction shape, the
/// `shop_transaction` audit insert, and each named refusal reason
/// (`ShopStock.sellable`, held quantity, stock lookup, coin balance) — is
/// gone with it rather than kept unreachable; `docs/superpowers/plans/
/// 2026-09-24-it-coins-removed.md` and this file's git history are where
/// whoever re-points the shop at a Kinetics ledger should start, since the
/// pricing changes too (fractional, fixed-point Kinetics by rarity —
/// decision 22 renamed to Kinetics, not a straight revival of these coin
/// amounts).
public struct SQLiteShopStore: ShopStore {
    private let database: IronroadDatabase
    private let rules: ShopRules

    public init(database: IronroadDatabase, rules: ShopRules = .default) {
        self.database = database
        self.rules = rules
    }

    public func stock(at date: Date, for user: UserID) async throws -> ShopPayload {
        try await database.writer.read { db in
            ShopPayload.build(
                userSeed: ShopStock.userSeed(user), at: date,
                coins: try coinBalance(db, for: user), rules: rules
            )
        }
    }

    public func sell(
        _ request: ShopTransactionRequest, at date: Date, for user: UserID
    ) async throws -> ShopTransactionResult {
        .refused(.coinsRetired)
    }

    public func buy(
        _ request: ShopTransactionRequest, at date: Date, for user: UserID
    ) async throws -> ShopTransactionResult {
        .refused(.coinsRetired)
    }
}

private func coinBalance(_ db: Database, for user: UserID) throws -> Int {
    try Int.fetchOne(
        db,
        sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
        arguments: [user.rawValue, ItemCatalog.coins.rawValue]
    ) ?? 0
}
