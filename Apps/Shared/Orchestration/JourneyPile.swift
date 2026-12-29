import Foundation
import IronroadCore

/// What the last lost fight left on the road, as the map's plate, its card, a
/// walk that comes to it and the card before the next fight all tell it. There
/// is one at a time: losing that fight takes it for good.
public struct JourneyPile: Sendable, Equatable {
    public let leg: Int
    /// How far on it is. 0 means it can be picked up.
    public let legsAhead: Int
    public let items: [ItemStack]
    /// When the road takes the next thing, `PileRot.nextToGo`.
    public let nextLossAt: Date
    /// The decay pause is on, and holds it as it lies.
    public let isHeld: Bool

    public var isInReach: Bool { legsAhead == 0 }

    public init(leg: Int, legsAhead: Int, items: [ItemStack], nextLossAt: Date, isHeld: Bool = false) {
        self.leg = leg
        self.legsAhead = legsAhead
        self.items = items
        self.nextLossAt = nextLossAt
        self.isHeld = isHeld
    }

    /// The pile to tell a traveller standing at `position` about, or nil when
    /// nothing of theirs lies on this region's road. Reach is worked out from
    /// `position` rather than read, because a walk moves it before the pile is
    /// read again.
    public init?(in payload: PilePayload?, regionID: String, position: Int) {
        guard let pile = payload?.piles?.first(where: { $0.regionID == regionID }) else { return nil }
        self.init(
            leg: pile.leg, legsAhead: max(0, pile.leg - position), items: pile.items,
            nextLossAt: pile.nextLossAt, isHeld: pile.isHeld ?? false
        )
    }
}

extension JourneyArrivalSteps {
    /// `steps` with a stop at the pile if the walk comes to it, before
    /// anything else on that leg: what was dropped can be had back without
    /// another fight.
    public static func stopping(
        _ steps: [JourneyArrivalStep], atPileIn payload: PilePayload?, regionID: String
    ) -> [JourneyArrivalStep] {
        guard let last = steps.last,
              let pile = JourneyPile(in: payload, regionID: regionID, position: last.leg),
              let index = steps.firstIndex(where: { $0.leg == pile.leg })
        else { return steps }
        let stop = JourneyArrivalStep(leg: pile.leg, show: .pile(pile))
        var stopping = steps
        if stopping[index].show == nil { stopping[index] = stop } else { stopping.insert(stop, at: index) }
        return stopping
    }
}

/// Every word the pile shows.
public enum JourneyPileCopy {
    public static let title = "What you dropped"
    public static let here = "It lies here, where you fell."
    public static let pickUp = "Pick up"
    public static let leave = "Leave it"
    public static let close = "Close"
    public static let failed = "Couldn't pick it up. Trying again is safe: nothing is taken twice."
    public static let writeKey = ConnectionCopy.needsFullAccess(to: "pick it up")
    public static let fallAgain = "Fall again before you pick it up and all of it is gone for good."

    public static let staticCopy = [title, here, pickUp, leave, close, failed, writeKey, fallAgain]

    /// Before a fight: what lies out there, and that losing takes it.
    public static func atStake(_ pile: JourneyPile, place: String) -> String {
        "You left \(contents(pile)) at \(place). Fall here and it is gone for good."
    }

    static func contents(_ pile: JourneyPile) -> String {
        pile.items.map { stack in
            let name = ItemCatalog.name(of: stack.itemID)
            return stack.quantity == 1 ? name : "\(stack.quantity) × \(name)"
        }.joined(separator: ", ")
    }

    /// The plate on the map: how far on it is, or that it is in reach.
    public static func distance(_ pile: JourneyPile) -> String {
        switch pile.legsAhead {
        case 0: "Here"
        case 1: "1 leg on"
        default: "\(pile.legsAhead) legs on"
        }
    }

    public static func place(_ pile: JourneyPile, name: String) -> String {
        pile.isInReach ? here : "It lies at \(name), \(distance(pile)). Walk there to pick it up."
    }

    /// One thing goes at a time, the dearest first, so this says which.
    public static func nextLoss(_ pile: JourneyPile, now: Date) -> String {
        let next = PileRot.nextToGo(from: pile.items).map(ItemCatalog.name(of:)) ?? "the best of it"
        let days = Int((pile.nextLossAt.timeIntervalSince(now) / 86_400).rounded(.up))
        let when = days <= 1 ? "within a day" : "in \(days) days"
        return pile.isHeld ? "Your pause holds it. When the pause ends, the road takes \(next) \(when)."
            : "The road takes \(next) \(when)."
    }
}
