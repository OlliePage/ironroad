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
/// Kinetics (`KineticsPrices.pileValue`), and drops the rest where it fell, worn
/// or carried. Units are the atom: five stews are five units.
public enum DeathResolver {
    public static func resolve(
        bag: [ItemStack],
        protectItem: Bool,
        rules: CombatRules = .default
    ) -> DeathResolution {
        let keepCount = rules.keptItemsOnDeath + (protectItem ? rules.protectItemBonus : 0)
        var budget = Self.mostValuableUnits(in: bag, count: keepCount)
        var kept: [ItemStack] = []
        var dropped: [ItemStack] = []
        for stack in bag {
            let keptQuantity = min(stack.quantity, budget[stack.itemID] ?? 0)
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
    /// is ordered by value, dearest first, and then by item id, so ties are
    /// deterministic.
    static func mostValuableUnits(in bag: [ItemStack], count: Int) -> [ItemID: Int] {
        var units: [(itemID: ItemID, value: KineticsPrices.PileValue)] = []
        for stack in bag {
            let value = KineticsPrices.pileValue(of: stack.itemID)
            for _ in 0..<max(0, stack.quantity) {
                units.append((stack.itemID, value))
            }
        }
        units.sort { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            return lhs.itemID.rawValue < rhs.itemID.rawValue
        }
        var counts: [ItemID: Int] = [:]
        for unit in units.prefix(max(0, count)) {
            counts[unit.itemID, default: 0] += 1
        }
        return counts
    }
}

/// The pile sheds one unit per elapsed interval, the dearest first: every
/// day it lies there costs the best of what is left.
///
/// `pauses` are the days the pause toggle holds, which do not count: pass
/// `SkillDecay.effectiveIntervals`, so rot and decay share one allowance.
public enum PileRot {
    /// When the next unit goes from a pile dropped at `droppedAt`: the first
    /// whole interval still ahead of `now`, if nothing is paused from now on.
    public static func nextLoss(
        droppedAt: Date, now: Date, pauses: [SkillDecay.PauseInterval] = [], rules: CombatRules = .default
    ) -> Date {
        let interval = TimeInterval(rules.pileRotIntervalDays) * 86_400
        let rotted = rotted(droppedAt: droppedAt, now: now, pauses: pauses)
        let past = max(0, (rotted / interval).rounded(.down))
        return now.addingTimeInterval((past + 1) * interval - rotted)
    }

    /// What goes at that moment.
    public static func nextToGo(from items: [ItemStack]) -> ItemID? {
        DeathResolver.mostValuableUnits(in: items, count: 1).keys.first
    }

    /// How long the pile has lain open to the weather. Negative before it fell.
    private static func rotted(droppedAt: Date, now: Date, pauses: [SkillDecay.PauseInterval]) -> TimeInterval {
        let held = pauses.reduce(0) { total, pause in
            total + max(0, min(pause.end ?? now, now).timeIntervalSince(max(pause.start, droppedAt)))
        }
        return now.timeIntervalSince(droppedAt) - held
    }

    public static func remaining(
        dropped: [ItemStack],
        droppedAt: Date,
        now: Date,
        pauses: [SkillDecay.PauseInterval] = [],
        rules: CombatRules = .default
    ) -> [ItemStack] {
        let interval = TimeInterval(rules.pileRotIntervalDays) * 86_400
        let elapsed = rotted(droppedAt: droppedAt, now: now, pauses: pauses)
        guard elapsed >= interval else { return dropped }
        let shed = Int((elapsed / interval).rounded(.down))
        var budget = DeathResolver.mostValuableUnits(in: dropped, count: shed)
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
