import Foundation
import IronroadCore

/// What a lost fight left on the road, as the map's plate, its card and a walk
/// that comes to it all tell it.
///
/// The server picks up every pile the traveller has reached in one go, so the
/// piles in reach are shown as one. With none in reach it is the nearest ahead.
public struct JourneyPile: Sendable, Equatable {
    /// Where it lies; for several in one, the nearest the entrance.
    public let leg: Int
    /// How far on it is. 0 means it can be picked up.
    public let legsAhead: Int
    public let items: [ItemStack]
    /// When the road takes the next thing.
    public let nextLossAt: Date

    public var isInReach: Bool { legsAhead == 0 }

    public init(leg: Int, legsAhead: Int, items: [ItemStack], nextLossAt: Date) {
        self.leg = leg
        self.legsAhead = legsAhead
        self.items = items
        self.nextLossAt = nextLossAt
    }

    /// The pile to tell a traveller standing at `position` about, or nil when
    /// nothing of theirs lies on this region's road. Reach is worked out from
    /// `position` rather than read, because a walk moves it before the piles
    /// are read again.
    public init?(in payload: PilePayload?, regionID: String, position: Int) {
        let here = (payload?.piles ?? []).filter { $0.regionID == regionID }
        let inReach = here.filter { $0.leg <= position }
        guard let nearest = (inReach.isEmpty ? here : inReach).min(by: { $0.leg < $1.leg }) else { return nil }
        let told = inReach.isEmpty ? [nearest] : inReach
        var order: [ItemID] = []
        var totals: [ItemID: Int] = [:]
        for stack in told.flatMap(\.items) {
            if totals[stack.itemID] == nil { order.append(stack.itemID) }
            totals[stack.itemID, default: 0] += stack.quantity
        }
        self.init(
            leg: nearest.leg, legsAhead: max(0, nearest.leg - position),
            items: order.map { ItemStack(itemID: $0, quantity: totals[$0] ?? 0) },
            nextLossAt: told.map(\.nextLossAt).min() ?? nearest.nextLossAt
        )
    }
}

extension JourneyArrivalSteps {
    /// `steps` with a stop at the first pile the walk comes to, before
    /// anything else on that leg: what was dropped can be had back without
    /// another fight. One stop, because picking up takes all of them.
    public static func stopping(
        _ steps: [JourneyArrivalStep], atPileIn payload: PilePayload?, regionID: String
    ) -> [JourneyArrivalStep] {
        let dropped = Set((payload?.piles ?? []).filter { $0.regionID == regionID }.map(\.leg))
        guard let last = steps.last, let index = steps.firstIndex(where: { dropped.contains($0.leg) }),
              let pile = JourneyPile(in: payload, regionID: regionID, position: last.leg)
        else { return steps }
        let leg = steps[index].leg
        var stopping = steps
        if stopping[index].show == nil {
            stopping[index] = JourneyArrivalStep(leg: leg, show: .pile(pile))
        } else {
            stopping.insert(JourneyArrivalStep(leg: leg, show: .pile(pile)), at: index)
        }
        return stopping
    }
}

extension PilePayload {
    /// What is left once everything `position` reaches has been picked up.
    public func leaving(regionID: String, reachedBy position: Int) -> PilePayload {
        PilePayload(
            fightID: fightID, speciesID: speciesID, droppedAt: droppedAt, remaining: remaining,
            piles: piles?.filter { $0.regionID != regionID || $0.leg > position }
        )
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

    public static let staticCopy = [title, here, pickUp, leave, close, failed, writeKey]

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

    /// Beating a region's boss closes its road, and nobody goes back for it.
    public static func lostWithTheRoad(boss: String) -> String {
        "Beat \(boss) and whatever still lies here is lost."
    }

    /// One thing goes at a time, so this is the whole of the warning.
    public static func nextLoss(_ pile: JourneyPile, now: Date) -> String {
        let days = Int((pile.nextLossAt.timeIntervalSince(now) / 86_400).rounded(.up))
        return days <= 1 ? "The road takes something from it within a day."
            : "The road takes something from it in \(days) days."
    }
}
