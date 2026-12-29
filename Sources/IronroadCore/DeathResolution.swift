import Foundation

public struct DeathResolution: Sendable, Equatable {
    public let kept: [ItemStack]
    public let dropped: [ItemStack]

    public init(kept: [ItemStack], dropped: [ItemStack]) {
        self.kept = kept
        self.dropped = dropped
    }
}

/// On a knock-out the character keeps its most valuable units, valued in
/// Kinetics (`KineticsPrices.pileValue`), and drops the rest where it fell.
/// Units are the atom: five stews are five units. Items in
/// `alwaysKept` stay whatever their number, on top of those units.
public enum DeathResolver {
    public static func resolve(
        bag: [ItemStack],
        protectItem: Bool,
        alwaysKept: Set<ItemID> = [],
        rules: CombatRules = .default
    ) -> DeathResolution {
        let keepCount = rules.keptItemsOnDeath + (protectItem ? rules.protectItemBonus : 0)
        var budget = Self.keptUnits(bag: bag.filter { !alwaysKept.contains($0.itemID) }, count: keepCount, mostValuableFirst: true)
        var kept: [ItemStack] = []
        var dropped: [ItemStack] = []
        for stack in bag {
            let keptQuantity = alwaysKept.contains(stack.itemID) ? stack.quantity : min(stack.quantity, budget[stack.itemID] ?? 0)
            budget[stack.itemID] = (budget[stack.itemID] ?? 0) - keptQuantity
            if keptQuantity > 0 {
                kept.append(ItemStack(itemID: stack.itemID, quantity: keptQuantity))
            }
            if stack.quantity - keptQuantity > 0 {
                dropped.append(ItemStack(itemID: stack.itemID, quantity: stack.quantity - keptQuantity))
            }
        }
        return DeathResolution(kept: kept, dropped: dropped)
    }

    /// How many units of each item fall in the first `count` when every unit
    /// is ordered by value (descending when `mostValuableFirst`, else
    /// ascending) and then by item id, so ties are deterministic.
    static func keptUnits(bag: [ItemStack], count: Int, mostValuableFirst: Bool) -> [ItemID: Int] {
        var units: [(itemID: ItemID, value: KineticsPrices.PileValue)] = []
        for stack in bag {
            let value = KineticsPrices.pileValue(of: stack.itemID)
            for _ in 0..<max(0, stack.quantity) {
                units.append((stack.itemID, value))
            }
        }
        units.sort { lhs, rhs in
            if lhs.value != rhs.value {
                return mostValuableFirst ? lhs.value > rhs.value : lhs.value < rhs.value
            }
            return lhs.itemID.rawValue < rhs.itemID.rawValue
        }
        var counts: [ItemID: Int] = [:]
        for unit in units.prefix(max(0, count)) {
            counts[unit.itemID, default: 0] += 1
        }
        return counts
    }
}

/// The pile sheds one unit per elapsed interval, lowest value first, so the
/// stakes rise toward the item the player actually cares about.
public enum PileRot {
    /// When the next unit goes from a pile dropped at `droppedAt`: the first
    /// whole interval still ahead of `now`.
    public static func nextLoss(droppedAt: Date, now: Date, rules: CombatRules = .default) -> Date {
        let interval = TimeInterval(rules.pileRotIntervalDays) * 86_400
        let past = max(0, (now.timeIntervalSince(droppedAt) / interval).rounded(.down))
        return droppedAt.addingTimeInterval((past + 1) * interval)
    }

    public static func remaining(
        dropped: [ItemStack],
        droppedAt: Date,
        now: Date,
        rules: CombatRules = .default
    ) -> [ItemStack] {
        let interval = TimeInterval(rules.pileRotIntervalDays) * 86_400
        let elapsed = now.timeIntervalSince(droppedAt)
        guard elapsed >= interval else { return dropped }
        let shed = Int((elapsed / interval).rounded(.down))
        let shedByItem = DeathResolver.keptUnits(bag: dropped, count: shed, mostValuableFirst: false)
        var budget = shedByItem
        var remaining: [ItemStack] = []
        for stack in dropped {
            let shedQuantity = min(stack.quantity, budget[stack.itemID] ?? 0)
            budget[stack.itemID] = (budget[stack.itemID] ?? 0) - shedQuantity
            let left = stack.quantity - shedQuantity
            if left > 0 {
                remaining.append(ItemStack(itemID: stack.itemID, quantity: left))
            }
        }
        return remaining
    }
}
