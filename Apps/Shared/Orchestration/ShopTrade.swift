import Foundation
import IronroadCore

/// One trade the player has agreed to. It is kept on the device from before it
/// is sent until it is answered, under the one id it will ever have: the server
/// pays each id once, so sending it again can never pay twice.
public struct ShopTrade: Codable, Sendable, Equatable {
    public let kind: ShopTransactionKind
    public let request: ShopTransactionRequest

    /// `thousandths` is the whole price the player was shown.
    public init(kind: ShopTransactionKind, itemID: ItemID, quantity: Int, thousandths: Int64, id: UUID = UUID()) {
        self.kind = kind
        request = ShopTransactionRequest(
            transactionID: ShopConstants.transactionIDPrefix + id.uuidString.lowercased(),
            itemID: itemID.rawValue, quantity: quantity, thousandths: thousandths)
    }

    public var itemID: ItemID { ItemID(rawValue: request.itemID) }

    /// Whether an answer is about this trade, and not another one or another
    /// account's.
    public func isAnswered(by response: ShopTransactionResponse) -> Bool {
        response.transactionID == request.transactionID && response.kind == kind.rawValue
            && response.itemID == request.itemID && response.quantity == request.quantity
            && response.thousandths == (kind == .sell ? request.thousandths : -request.thousandths)
    }
}

/// `POST /shop/sell` and `/shop/buy`'s answers, read from the status and the
/// error code.
public enum ShopReply: Sendable, Equatable {
    case traded(ShopTransactionResponse)
    case refused(Refusal)

    /// The server said no by name, and wrote nothing.
    public enum Refusal: Sendable, Equatable, CaseIterable {
        case closed, priceChanged, notInStock, insufficientKinetics
        /// It cannot be sold now: too few are held, one is worn, or a fight
        /// needs it.
        case notSellable
        /// It reads 0. It broke after the stall was read.
        case broken
        /// The server could not read the trade, or knows its id as another one.
        case notTaken
    }

    /// Anything else leaves it unknown whether the trade happened.
    public enum Failure: Error, Sendable, Equatable {
        case unauthorised
        /// A 409 whose code this build does not know.
        case otherConflict
        case server(status: Int)
        case malformed
    }

    public static func read(status: Int, body: Data) -> Result<ShopReply, Failure> {
        switch status {
        case 200..<300:
            guard let response = try? APIJSONCoding.decode(ShopTransactionResponse.self, from: body) else {
                return .failure(.malformed)
            }
            return .success(.traded(response))
        case 400:
            return error(body)?.code == "shop_request_invalid" ? .success(.refused(.notTaken)) : .failure(.server(status: status))
        case 401, 403:
            return .failure(.unauthorised)
        case 409:
            switch error(body)?.code {
            case "shop_closed": return .success(.refused(.closed))
            case "shop_price_changed": return .success(.refused(.priceChanged))
            case "not_in_stock": return .success(.refused(.notInStock))
            case "insufficient_kinetics": return .success(.refused(.insufficientKinetics))
            case "shop_refuses": return .success(.refused(error(body)?.reason == "broken" ? .broken : .notSellable))
            case "shop_transaction_conflict": return .success(.refused(.notTaken))
            default: return .failure(.otherConflict)
            }
        default:
            return .failure(.server(status: status))
        }
    }

    private static func error(_ body: Data) -> ErrorBody.Detail? {
        (try? JSONDecoder().decode(ErrorBody.self, from: body))?.error
    }

    private struct ErrorBody: Decodable {
        struct Detail: Decodable {
            let code: String
            let reason: String?
        }
        let error: Detail
    }
}

/// Where one account's unanswered trade lives between launches: a file on the
/// phone, memory in tests.
public protocol ShopPendingTradeStore {
    func pendingTrade() throws -> ShopTrade?
    func save(_ trade: ShopTrade?) throws
}

/// What one attempt to trade came to.
public enum ShopTradeOutcome {
    case traded(ShopTransactionResponse)
    case refused(ShopReply.Refusal)
    /// An earlier trade has no answer yet, so this one was not sent.
    case blocked
    /// The trade could not be saved for a safe retry, so it was not sent.
    case notSaved
    /// It may or may not have happened. The trade stays saved for the retry.
    case unanswered(any Error)
}

/// The protection against paying twice, kept out of the view layer so that
/// `swift test` holds it.
public enum ShopTrader {
    /// Sends `trade`, saving it first. Nothing sends a saved trade by itself:
    /// the player asks for that by passing the same one again.
    public static func send(
        _ trade: ShopTrade,
        store: some ShopPendingTradeStore,
        send: (ShopTrade) async throws -> ShopReply,
        isolation: isolated (any Actor)? = #isolation
    ) async -> ShopTradeOutcome {
        do {
            if let waiting = try store.pendingTrade() {
                guard waiting == trade else { return .blocked }
            } else {
                try store.save(trade)
            }
        } catch {
            return .notSaved
        }
        let reply: ShopReply
        do {
            reply = try await send(trade)
        } catch {
            return .unanswered(error)
        }
        switch reply {
        case .traded(let response):
            guard trade.isAnswered(by: response) else { return .unanswered(ShopReply.Failure.malformed) }
            // If this fails the trade is offered again, and the server answers
            // it as it did before.
            try? store.save(nil)
            return .traded(response)
        case .refused(let refusal):
            try? store.save(nil)
            return .refused(refusal)
        }
    }
}
