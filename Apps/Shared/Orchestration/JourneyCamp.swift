import Foundation
import IronroadCore

/// The page at a campfire: where a fall brings the traveller back to and what
/// that would cost, and the food they carry into the next fight.
///
/// Walking to a campfire is the rest: the server records it on the way in, so
/// nothing here is asked for. It gives nothing back either. Every fight starts
/// with all the hit points there are, and Energy is the real world's.
public struct JourneyCamp: Sendable, Equatable {
    public struct Food: Sendable, Equatable, Identifiable {
        public let id: ItemID
        public let name: String
        public let quantity: Int
        /// What one of it gives back in a fight.
        public let heals: Int

        public var title: String { quantity == 1 ? name : "\(name) × \(CountFormat.whole(quantity))" }
    }

    public let title: String
    public let rest: [String]
    /// The most filling first. Nil until the bag has been read.
    public let food: [Food]?

    /// - Parameters:
    ///   - leg: The campfire's own.
    ///   - carried: Everything in the bag, nil while it has not been read.
    public init(leg: Int, state: JourneyStatePayload?, region: WorldMapRegion, carried: [ItemStack]?) {
        title = Self.name(ofLeg: leg, in: region)
        rest = Self.rest(at: leg, state: state, region: region)
        food = carried?.compactMap { stack in
            guard let item = ItemCatalog.item(stack.itemID), item.kind == .food, stack.quantity > 0 else { return nil }
            return Food(id: item.id, name: item.name, quantity: stack.quantity, heals: item.heals)
        }.sorted { ($1.heals, $0.name) < ($0.heals, $1.name) }
    }

    /// A walk rests at every campfire it passes, and the last of them counts
    /// from the moment it was paid for. So a stop short of that one says so.
    private static func rest(at leg: Int, state: JourneyStatePayload?, region: WorldMapRegion) -> [String] {
        let wakes = max(leg, state?.respawnLeg ?? leg)
        let line = wakes == leg ? JourneyWalkCopy.rested : JourneyCampCopy.wakesFurtherOn(name(ofLeg: wakes, in: region))
        guard let boss = region.nodes.first(where: { $0.kind == .boss }),
              boss.speciesToFight(bossDefeated: state?.bossDefeated) != nil, boss.legIndex > wakes else { return [line] }
        return [line, JourneyCampCopy.fallAt(
            name(ofLeg: boss.legIndex, in: region), legsBack: boss.legIndex - wakes, movePointsPerLeg: state?.movePointsPerLeg)]
    }

    private static func name(ofLeg leg: Int, in region: WorldMapRegion) -> String {
        region.node(atLegIndex: leg).map { ParchmentMapProjection(region: region, avatarLegIndex: leg).title(for: $0) } ?? region.name
    }
}

/// Every word on the page at a campfire that is not `JourneyWalkCopy`'s.
public enum JourneyCampCopy {
    public static let food = "Food"
    public static let noFood = "You carry no food."
    public static let bagUnread = "Couldn't read your inventory."
    public static let open = "Rest, food and gear"

    public static let staticCopy = [food, noFood, bagUnread, open]

    public static func wakesFurtherOn(_ campfire: String) -> String {
        "This walk goes on to \(campfire), so that is where you will wake if you fall."
    }

    public static func fallAt(_ boss: String, legsBack: Int, movePointsPerLeg: Int?) -> String {
        let cost = movePointsPerLeg.map { ": \(JourneyWalkCopy.counted(legsBack * $0, "Move Point")) to walk again" }
        return "Fall at \(boss) and you are \(JourneyWalkCopy.counted(legsBack, "leg")) back\(cost ?? "")."
    }

    public static func carried(_ food: [JourneyCamp.Food]) -> String {
        guard !food.isEmpty else { return noFood }
        return "You carry \(CountFormat.whole(food.reduce(0) { $0 + $1.heals * $1.quantity })) hit points of food."
    }

    public static func heals(_ food: JourneyCamp.Food) -> String {
        "Heals \(CountFormat.whole(food.heals))\(food.quantity == 1 ? "" : " each")"
    }
}
