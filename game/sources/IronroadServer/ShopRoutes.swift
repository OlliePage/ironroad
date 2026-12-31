import Foundation
import Hummingbird
import IronroadCore
import Logging

/// Shop requests keep the normal player permissions. The store owns prices,
/// inventory changes and replaying a transaction that already succeeded.
struct ShopRoutes: Sendable {
    let shop: (any ShopStore)?
    let loseFightLeftOpen: @Sendable (UserID) async throws -> Void
    let now: @Sendable () -> Date
    let logger: Logger

    func mount(on players: PlayerRoutes) {
        players.get("/shop", .read) { _, _, caller -> Response in
            guard let shop else { return shopUnavailable() }
            do {
                try await loseFightLeftOpen(caller.user)
                return try apiJSONResponse(
                    .ok, try await shop.stock(at: now(), for: caller.user)
                )
            } catch {
                logger.error("Could not read the shop", metadata: ["error": .string(String(describing: error))])
                return shopUnavailable()
            }
        }

        players.post("/shop/sell", .appWrite) { request, _, caller in
            await trade(.sell, request, for: caller.user)
        }
        players.post("/shop/buy", .appWrite) { request, _, caller in
            await trade(.buy, request, for: caller.user)
        }
    }

    private enum Trade: String { case sell, buy }

    private func trade(_ kind: Trade, _ request: Request, for user: UserID) async -> Response {
        guard let shop else { return shopUnavailable() }
        do {
            let data = try await collectAppMutationBody(request, limit: ShopConstants.maximumBodyBytes)
            let transaction = try decodeExactJSON(
                ShopTransactionRequest.self, from: data,
                keys: ["transactionID", "itemID", "quantity", "thousandths"]
            )
            guard matchesShopTransactionIDPattern(transaction.transactionID) else {
                return apiError(.badRequest, code: "shop_request_invalid",
                    message: "transactionID must be a lowercase UUID prefixed with 'shop-'.",
                    reason: "transactionID")
            }

            // Reject malformed requests before settling a fight. The trade must
            // then see the inventory left after any loss.
            try await loseFightLeftOpen(user)
            let result: ShopTransactionResult
            switch kind {
            case .sell: result = try await shop.sell(transaction, at: now(), for: user)
            case .buy: result = try await shop.buy(transaction, at: now(), for: user)
            }
            switch result {
            case .recorded(let response), .duplicate(let response):
                return try apiJSONResponse(.ok, response)
            case .conflict:
                return apiError(.conflict, code: "shop_transaction_conflict",
                    message: "This transaction id was already recorded with a different body.")
            case .refused(let refusal):
                switch kind {
                case .sell: return sellRefusalResponse(refusal)
                case .buy: return buyRefusalResponse(refusal)
                }
            }
        } catch StrictJSONError.tooLarge {
            return apiError(.contentTooLarge, code: "payload_too_large",
                message: "The request body exceeds \(ShopConstants.maximumBodyBytes) bytes.")
        } catch is DecodingError, StrictJSONError.invalid {
            return apiError(.badRequest, code: "shop_request_invalid",
                message: "The request does not match the shop transaction contract.")
        } catch {
            logger.error("Could not \(kind.rawValue) an item", metadata: ["error": .string(String(describing: error))])
            return shopUnavailable()
        }
    }

    private func shopUnavailable() -> Response {
        apiError(.serviceUnavailable, code: "service_unavailable",
            message: "The shop is temporarily unavailable.")
    }
}

/// Mirrors `DerivedAwards.validate`'s own belt-and-braces whole-string
/// check: `range(of:options:.regularExpression)` alone would accept a match
/// that merely starts at the right place, and `ShopConstants
/// .transactionIDPattern`'s `\A…\z` anchors are what stop a trailing line
/// terminator slipping past `^…$` under Foundation's ICU regex engine.
private func matchesShopTransactionIDPattern(_ id: String) -> Bool {
    guard let match = id.range(
        of: ShopConstants.transactionIDPattern, options: .regularExpression
    ) else { return false }
    return match == id.startIndex..<id.endIndex
}

/// Decision 3's "anything else is `409 shop_refuses` with a reason": every
/// case `ShopStore.sell` can actually return. `.notInStock` and
/// `.insufficientKinetics` are buy-only and never reach here, but the switch
/// stays exhaustive rather than partial so a future case added to the
/// shared `ShopTransactionRefusal` cannot fall through silently.
private func sellRefusalResponse(_ refusal: ShopTransactionRefusal) -> Response {
    switch refusal {
    case .invalidQuantity:
        return apiError(.badRequest, code: "shop_request_invalid",
            message: "quantity must be at least 1.", reason: "quantity")
    case .unknownItem:
        return apiError(.conflict, code: "shop_refuses",
            message: "That item does not exist.", reason: "unknown_item")
    case .worn:
        return apiError(.conflict, code: "shop_refuses",
            message: "A worn item cannot be sold.", reason: "worn")
    case .lastOne:
        return apiError(.conflict, code: "shop_refuses",
            message: "The last one cannot be sold.", reason: "last_one")
    case .keepsake:
        return apiError(.conflict, code: "shop_refuses",
            message: "A reward cannot be sold.", reason: "keepsake")
    case .priceChanged:
        return shopPriceChangedResponse()
    case .ledgerSide:
        return apiError(.conflict, code: "shop_refuses",
            message: "This item cannot be sold.", reason: "ledger_side")
    case .unpriced:
        return apiError(.conflict, code: "shop_refuses",
            message: "This item has no price.", reason: "no_price")
    case .insufficientHeld:
        return apiError(.conflict, code: "shop_refuses",
            message: "Not enough of that item is held.", reason: "insufficient_held")
    case .heldForOpenFight:
        return apiError(.conflict, code: "shop_refuses",
            message: "That is packed for the fight still open. Finish it first.", reason: "held_for_open_fight")
    case .broken(let repairThousandths):
        return apiError(.conflict, code: "shop_refuses",
            message: "It is broken. The repair costs \(KineticsFormat.named(repairThousandths)).", reason: "broken")
    case .closed:
        return shopClosedResponse()
    case .notInStock, .insufficientKinetics:
        // Unreachable: `ShopStore.sell` never returns either case. Kept only
        // so the switch stays exhaustive; the reason is neutral rather than
        // borrowing another case's meaning, which `"unknown_item"` would.
        return apiError(.conflict, code: "shop_refuses",
            message: "That item cannot be sold.", reason: "refused")
    }
}

/// `IRONROAD_SHOP_OPEN` is off, for either trade.
private func shopClosedResponse() -> Response {
    apiError(.conflict, code: "shop_closed", message: "The shop is closed.")
}

/// The player agreed to another total, so nothing was traded.
private func shopPriceChangedResponse() -> Response {
    apiError(.conflict, code: "shop_price_changed", message: "The price has changed.")
}

/// Decision 4's two named buy refusals. The refusals listed last are sell-only
/// and never reach here; an unrecognised
/// item id is reported the same as one simply absent from today's stock, since
/// both describe "you cannot buy that", the one buy-side question Decision 4
/// asks.
private func buyRefusalResponse(_ refusal: ShopTransactionRefusal) -> Response {
    switch refusal {
    case .invalidQuantity:
        return apiError(.badRequest, code: "shop_request_invalid",
            message: "quantity must be at least 1.", reason: "quantity")
    case .notInStock, .unknownItem:
        return apiError(.conflict, code: "not_in_stock",
            message: "That item is not in today's stock.")
    case .insufficientKinetics:
        return apiError(.conflict, code: "insufficient_kinetics",
            message: "Not enough Kinetics for that purchase.")
    case .closed:
        return shopClosedResponse()
    case .priceChanged:
        return shopPriceChangedResponse()
    case .worn, .lastOne, .ledgerSide, .keepsake, .unpriced, .insufficientHeld, .heldForOpenFight, .broken:
        // Unreachable: `ShopStore.buy` never returns any of these
        // sell-only cases. Kept only so the switch stays exhaustive; the
        // reason is neutral rather than borrowing another case's meaning.
        return apiError(.conflict, code: "not_in_stock",
            message: "That item is not in today's stock.", reason: "refused")
    }
}
