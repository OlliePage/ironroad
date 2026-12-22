import Foundation
import IronroadCore

/// Drinking from the phone's bag: what a stack's menu offers, the line in the
/// strip under the grid, and what to make of the server's answer. Pure, so it
/// is tested without SwiftUI. What a drink does, and the words for it, are
/// `ItemDrinking`'s.
public enum BagDrinkPresentation {
    public enum Action: Sendable, Equatable {
        case drink, use

        public var verb: String {
            switch self {
            case .drink: ItemDrinking.menuVerb
            case .use: "Use"
            }
        }
    }

    /// What a stack's menu offers above Examine, in order. Nothing for an item
    /// without that menu, or while the one switch for mixing and drinking is off.
    public static func actions(for itemID: ItemID, mixingAvailable: Bool) -> [Action] {
        guard mixingAvailable else { return [] }
        return (ItemDrinking.message(for: itemID) == nil ? [] : [.drink])
            + (ItemRecipeBook.builtIn.uses(itemID) ? [.use] : [])
    }

    /// The last result, else what waits, else nothing. A bag that shows the
    /// boost waiting has confirmed a drink whose answer was lost, so that line
    /// takes over: the shake may have been the last one, leaving nothing to try
    /// again with.
    public static func footer(lastResult: String?, waitingDrinks: [ItemID]) -> String? {
        let waiting = ItemDrinking.waitingMessage(for: waitingDrinks)
        if lastResult == ItemDrinking.unconfirmedMessage, let waiting { return waiting }
        return lastResult ?? waiting
    }

    /// What is left of the last result once the bag's waiting drinks have
    /// changed. With the boost used, a result that promised it goes; with one
    /// waiting, a drink that couldn't be confirmed has been. Anything else
    /// stays: a mix's own answer can be the first to show the boost was used.
    public static func lastResult(_ result: String?, nowWaiting drinks: [ItemID]) -> String? {
        guard let result else { return nil }
        let outOfDate = ItemDrinking.waitingMessage(for: drinks) == nil
            ? ItemDrinking.promisesBoost(result) : result == ItemDrinking.unconfirmedMessage
        return outOfDate ? nil : result
    }

    /// How a request came back.
    public enum Answer: Sendable, Equatable {
        case reply(ItemDrinkResponse)
        /// The server said no, in this sentence.
        case refusal(String)
        /// Nothing came back, or nothing that says whether the shake was drunk.
        case lost
    }

    public enum Outcome: Sendable, Equatable {
        case drunk(BagPayload, notice: String)
        case refused(notice: String)
        /// It may have happened all the same: read the bag again, and keep the
        /// request so that trying again is safe.
        case unconfirmed
    }

    /// A reply about another item, or with a bag the inventory would not show,
    /// is as good as lost.
    public static func outcome(of request: ItemDrinkRequest, _ answer: Answer) -> Outcome {
        switch answer {
        case .lost: return .unconfirmed
        case .refusal(let sentence): return .refused(notice: sentence)
        case .reply(let reply):
            guard reply.itemID == request.itemID, (try? BagInventoryProjection.rows(reply.bag)) != nil else { return .unconfirmed }
            guard reply.duplicate else { return .drunk(reply.bag, notice: reply.message) }
            // The first answer's promise may have been kept since. A player who takes a replay
            // for a new drink would then go without the boost, so it says which this is.
            let now = ItemDrinking.waitingMessage(for: reply.bag.waitingDrinks) ?? ItemDrinking.spentMessage
            return .drunk(reply.bag, notice: "\(ItemDrinking.landedMessage) \(now)")
        }
    }
}

/// Drinks sent but not yet answered, by item. One whose answer was lost may
/// still have landed, so trying the item again must go out under the same
/// request id: the server then repeats its first answer instead of taking
/// another shake. Memory is enough. If the app closes first, a boost that
/// landed is still waiting, and the server refuses a second one while it is.
public struct BagDrinkPendingRequests: Sendable, Equatable {
    private var byItem: [ItemID: ItemDrinkRequest] = [:]

    public init() {}

    /// The request to send: the unanswered one for this item if there is one,
    /// otherwise a fresh id, held until `settle`.
    public mutating func request(
        for itemID: ItemID, newRequestID: () -> String = { UUID().uuidString.lowercased() }
    ) -> ItemDrinkRequest {
        if let pending = byItem[itemID] { return pending }
        let request = ItemDrinkRequest(requestID: newRequestID(), itemID: itemID)
        byItem[itemID] = request
        return request
    }

    /// The server answered this request, whether it was drunk, replayed or
    /// refused.
    public mutating func settle(_ request: ItemDrinkRequest) {
        byItem = byItem.filter { $0.value.requestID != request.requestID }
    }

    /// A bag that shows these waiting has answered for them too. Kept any
    /// longer, a lost request would have the first shake after that boost is
    /// spent repeat the old answer and stay in the bag.
    public mutating func settle(waiting drinks: [ItemID]) {
        for itemID in drinks { byItem[itemID] = nil }
    }

    /// Whether nothing has settled this request yet.
    public func isUnanswered(_ request: ItemDrinkRequest) -> Bool { byItem[request.itemID] == request }
}
