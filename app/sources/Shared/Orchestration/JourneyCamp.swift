import Foundation
import IronroadCore
import Observation

/// The page at a campfire: where a fall brings the traveller back to and what
/// that would cost, the food they carry into the next fight, and their worn gear.
///
/// Walking to a campfire is the rest: the server records it on the way in, so
/// nothing here is asked for. It gives nothing back either. Every fight starts
/// with all the hit points there are, and Energy is the real world's. Gear is
/// repaired by the same route and at the same price as on the piece's own page.
public struct JourneyCamp: Sendable, Equatable {
    public struct Food: Sendable, Equatable, Identifiable {
        public let id: ItemID
        public let name: String
        public let quantity: Int
        /// What one of it gives back in a fight.
        public let heals: Int

        public var title: String { quantity == 1 ? name : "\(name) × \(CountFormat.whole(quantity))" }
    }

    /// A piece below 100 and what its repair costs now.
    public struct Piece: Sendable, Equatable, Identifiable {
        public let id: ItemID
        public let name: String
        public let left: Int
        public let thousandths: Int64
        /// What the player holds and is short of. Nil when they can pay.
        public let priceShortfall: String?

        public var canAfford: Bool { priceShortfall == nil }
        public var title: String { GearWearCopy.named(name, left: left) }
        public var isBroken: Bool { left == 0 }
    }

    public let title: String
    public let rest: [String]
    /// The most filling first. Nil until the bag has been read.
    public let food: [Food]?
    /// The most worn first. Empty while repairs are stopped.
    public let gear: [Piece]
    /// Wear and repair are switched off on the server.
    public let repairsAreStopped: Bool
    /// What there is to pay with, while there is something to repair.
    public let kineticsThousandths: Int64?

    /// The line under the gear's heading. Nil when a piece costs more than there
    /// is, for that piece says so itself.
    public var gearLine: String? {
        if repairsAreStopped { return GearWearCopy.repairsStopped }
        guard let kineticsThousandths else { return JourneyCampCopy.nothingWorn }
        return gear.allSatisfy(\.canAfford) ? GearWearCopy.holding(kineticsThousandths) : nil
    }

    /// - Parameters:
    ///   - leg: The campfire's own.
    ///   - carried: Everything in the bag, nil while it has not been read.
    ///   - worn: The bag's own list of what is below 100.
    public init(leg: Int, state: JourneyStatePayload?, region: WorldMapRegion, carried: [ItemStack]?, worn: GearPayload?) {
        title = Self.name(ofLeg: leg, in: region)
        rest = Self.rest(at: leg, state: state, region: region)
        food = carried?.compactMap { stack in
            guard let item = ItemCatalog.item(stack.itemID), item.kind == .food, stack.quantity > 0 else { return nil }
            return Food(id: item.id, name: item.name, quantity: stack.quantity, heals: item.heals)
        }.sorted { ($1.heals, $0.name) < ($0.heals, $1.name) }
        // A piece this app does not know has no name or picture here.
        let held = worn?.kineticsThousandths ?? 0
        repairsAreStopped = worn?.repairsStopped == true
        gear = (repairsAreStopped ? [] : worn?.pieces ?? []).compactMap { piece in
            let price = piece.repairThousandths
            return ItemCatalog.item(piece.itemID).map {
                Piece(id: $0.id, name: $0.name, left: piece.left, thousandths: price,
                      priceShortfall: price > held ? GearWearCopy.paying(price, from: held) : nil)
            }
        }.sorted { ($0.left, $0.name) < ($1.left, $1.name) }
        kineticsThousandths = gear.isEmpty ? nil : worn?.kineticsThousandths
    }

    /// A walk rests at every campfire it passes, and the last of them counts
    /// from the moment it was paid for. So a stop short of that one says so.
    private static func rest(at leg: Int, state: JourneyStatePayload?, region: WorldMapRegion) -> [String] {
        let wakes = max(leg, state?.respawnLeg ?? leg)
        let line = wakes == leg ? JourneyWalkCopy.rested : JourneyCampCopy.wakesFurtherOn(name(ofLeg: wakes, in: region))
        guard let boss = region.nodes.first(where: { $0.kind == .boss }),
              boss.speciesToFight(bossDefeated: state?.bossDefeated) != nil, boss.legIndex > wakes else { return [line] }
        // Counted as it is walked, by the short cuts that are open.
        let back = JourneyRoute(from: wakes, to: boss.legIndex, on: region.shortcuts)
        return [line, JourneyCampCopy.fallAt(
            name(ofLeg: boss.legIndex, in: region), legsBack: back.steps.count,
            movePoints: state?.movePointsPerLeg.map { back.cost(movePointsPerLeg: $0) })]
    }

    private static func name(ofLeg leg: Int, in region: WorldMapRegion) -> String {
        region.node(atLegIndex: leg).map { ParchmentMapProjection(region: region, avatarLegIndex: leg).title(for: $0) } ?? region.name
    }
}

/// Paying for a repair at a campfire: one at a time, and what the last one came
/// to. The price, the route and the reasons are the bag's own.
@MainActor
@Observable
public final class JourneyCampRepairs {
    public struct Said: Sendable, Equatable {
        public let line: String
        public let isRefusal: Bool
    }

    /// The piece whose repair is being answered.
    public private(set) var repairing: ItemID?
    public private(set) var said: Said?

    public init() {}

    public func canPay(for piece: JourneyCamp.Piece) -> Bool { piece.canAfford && repairing == nil }

    /// - Parameters:
    ///   - repair: The bag's repair, for the price shown. Returns the sentence
    ///     to show when it did not happen.
    ///   - isWhole: Whether the bag now says that the piece reads 100. A repair
    ///     the bag let go of says nothing, and neither does this.
    public func pay(
        for piece: JourneyCamp.Piece, repair: @MainActor (ItemID, Int64) async -> String?, isWhole: @MainActor (ItemID) -> Bool
    ) async {
        guard canPay(for: piece) else { return }
        repairing = piece.id
        said = nil
        let refusal = await repair(piece.id, piece.thousandths)
        repairing = nil
        if let refusal {
            said = Said(line: refusal, isRefusal: true)
        } else if isWhole(piece.id) {
            said = Said(line: JourneyCampCopy.repaired(piece), isRefusal: false)
        }
    }
}

/// Every word on the page at a campfire that is not `JourneyWalkCopy`'s.
public enum JourneyCampCopy {
    public static let food = "Food"
    public static let noFood = "You carry no food."
    public static let gear = "Gear"
    public static let nothingWorn = "Nothing to repair."
    public static let bagUnread = "Couldn't read your inventory."
    public static let open = "Rest, food and gear"

    public static let staticCopy = [food, noFood, gear, nothingWorn, bagUnread, open]

    public static func wakesFurtherOn(_ campfire: String) -> String {
        "This walk goes on to \(campfire), so that is where you will wake if you fall."
    }

    public static func fallAt(_ boss: String, legsBack: Int, movePoints: Int?) -> String {
        let cost = movePoints.map { ": \(JourneyWalkCopy.counted($0, "Move Point")) to walk again" }
        return "Fall at \(boss) and you lose \(JourneyWalkCopy.counted(legsBack, "leg"))\(cost ?? "")."
    }

    public static func carried(_ food: [JourneyCamp.Food]) -> String {
        guard !food.isEmpty else { return noFood }
        return "You carry \(CountFormat.whole(food.reduce(0) { $0 + $1.heals * $1.quantity })) hit points of food."
    }

    /// A broken piece came off, and a repair does not put it back on.
    public static func repaired(_ piece: JourneyCamp.Piece) -> String {
        "\(piece.name) reads \(GearWear.full)." + (piece.isBroken ? " It is off until you put it on." : "")
    }

    public static func heals(_ food: JourneyCamp.Food) -> String {
        "Heals \(CountFormat.whole(food.heals))\(food.quantity == 1 ? "" : " each")"
    }
}
