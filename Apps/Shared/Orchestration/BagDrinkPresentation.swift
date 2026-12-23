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

    /// The last result a player was told, and what it was about. The words can
    /// be a newer server's, so what they are about is kept beside them and
    /// never read out of them.
    public enum Notice: Sendable, Equatable {
        case drink(String)
        case other(String)

        public var text: String {
            switch self {
            case .drink(let text), .other(let text): text
            }
        }
    }

    /// The last result, else what waits, else nothing. A bag just read that
    /// shows the boost waiting has confirmed a drink whose answer was lost, so
    /// that line takes over: the shake may have been the last one, leaving
    /// nothing to try again with. The last saved bag confirms nothing, because
    /// a workout may have used its boost since.
    public static func footer(lastResult: Notice?, waitingDrinks: [ItemID], bagIsLastKnown: Bool) -> String? {
        let waiting = ItemDrinking.waitingMessage(for: waitingDrinks)
        if lastResult == unconfirmed, !bagIsLastKnown, let waiting { return waiting }
        return lastResult?.text ?? waiting
    }

    /// What is left of the last result once the bag's waiting drinks have
    /// changed. With the boost used, what a drink said goes, unless it is this
    /// app's own word that the drink is unconfirmed or already used. With one
    /// waiting, a drink that couldn't be confirmed has been. A mix's result
    /// stays: its own answer can be the first to show the boost was used.
    public static func lastResult(_ result: Notice?, nowWaiting drinks: [ItemID]) -> Notice? {
        guard let result else { return nil }
        if ItemDrinking.waitingMessage(for: drinks) != nil { return result == unconfirmed ? nil : result }
        guard case .drink = result else { return result }
        return result == unconfirmed || result == spent ? result : nil
    }

    private static let unconfirmed = Notice.drink(ItemDrinking.unconfirmedMessage)
    private static let spent = Notice.drink("\(ItemDrinking.landedMessage) \(ItemDrinking.spentMessage)")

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
