import Foundation

/// Constants for the session loot table's read side that are not odds. The
/// odds themselves — `maximumChance` and `baseXPPerUnitChance` per entry —
/// live on `SessionDropEntry` in `SessionDropTable.default`, not here.
public enum SessionDropConstants {
    /// `GET /drops` never reports more workouts than this, newest first. Opened
    /// bundles give way to ones still shut.
    public static let maximumBundlesListed = 100
}

/// One row of the session drop table. `itemID` is nil only for the cosmetic
/// fragment entry, whose item is chosen by a second unit roll over
/// `FragmentSets.all` once this entry itself wins.
public struct SessionDropEntry: Sendable, Equatable {
    public let itemID: ItemID?
    public let kind: ItemKind
    public let maximumChance: Double
    public let baseXPPerUnitChance: Double

    public init(itemID: ItemID?, kind: ItemKind, maximumChance: Double, baseXPPerUnitChance: Double) {
        self.itemID = itemID
        self.kind = kind
        self.maximumChance = maximumChance
        self.baseXPPerUnitChance = baseXPPerUnitChance
    }
}

/// One entry's roll, win or not persisted here — only a winning roll becomes
/// one of these. Audited exactly as `WorkoutEquipmentDrop` and
/// `WorkoutPetDrop` are.
public struct SessionDropRoll: Sendable, Equatable {
    public let itemID: ItemID
    public let quantity: Int
    public let roll: Double
    public let chance: Double

    public init(itemID: ItemID, quantity: Int, roll: Double, chance: Double) {
        self.itemID = itemID
        self.quantity = quantity
        self.roll = roll
        self.chance = chance
    }
}

/// The spec's session loot table (*Drops*: "Every logged session rolls a
/// loot table. The roll's quality scales with session XP"). Rolled from the
/// same unmodified `baseWorkoutXP` the Ironbound Barbell reads, after the
/// Barbell's and every pet's own roll, one unit roll per entry in
/// `entries` order plus one more for the fragment-set pick — spec invariant
/// 31: every entry rolls independently, no pity, no smoothing.
///
/// **Assumption**: every rate below. The spec fixes the rarity words and the
/// shape, not the numbers; they are chosen so every entry reaches its cap at
/// the same 1,250 base XP (the Barbell's own cap point at release, before it
/// moved to its own curve — Task 5b, 2026-09-23), and are for Ollie to tune.
///
/// **Versioned**, because a workout's rolls are stored and its unopened
/// rewards are worked out again on every replay: each is judged by the table
/// it was first rolled on (`session_drop_roll.table_version`), so changing the
/// odds never takes away or adds anything already won. To change a row, write
/// a new table with the next number and make it `default`; never edit one that
/// has shipped, and never add, remove or move a row, because each takes its
/// roll by position.
public struct SessionDropTable: Sendable, Equatable {
    public let version: Int
    public let entries: [SessionDropEntry]

    public init(version: Int, entries: [SessionDropEntry]) {
        self.version = version
        self.entries = entries
    }

    /// The first table, and the one every workout stored without a version was rolled on.
    public static let original = SessionDropTable(version: 1, entries: [
        SessionDropEntry(itemID: nil, kind: .fragment, maximumChance: 0.50, baseXPPerUnitChance: 2_500),
        SessionDropEntry(itemID: "preservation_potion", kind: .potion, maximumChance: 0.10, baseXPPerUnitChance: 12_500),
        SessionDropEntry(itemID: "bonus_xp_potion", kind: .potion, maximumChance: 0.10, baseXPPerUnitChance: 12_500),
        SessionDropEntry(itemID: "lamp_lesser", kind: .lamp, maximumChance: 0.20, baseXPPerUnitChance: 6_250),
        SessionDropEntry(itemID: "lamp_standard", kind: .lamp, maximumChance: 0.08, baseXPPerUnitChance: 15_625),
        SessionDropEntry(itemID: "lamp_greater", kind: .lamp, maximumChance: 0.03, baseXPPerUnitChance: 41_667),
        SessionDropEntry(itemID: "lamp_radiant", kind: .lamp, maximumChance: 0.005, baseXPPerUnitChance: 250_000)
    ])

    /// The table new workouts roll on. "The Preservation Potion stops
    /// dropping" (Ollie, 22 December 2026): its row stays, with no chance, so
    /// that every other row keeps its own roll.
    public static let `default` = SessionDropTable(version: 2, entries: [
        SessionDropEntry(itemID: nil, kind: .fragment, maximumChance: 0.50, baseXPPerUnitChance: 2_500),
        SessionDropEntry(itemID: "preservation_potion", kind: .potion, maximumChance: 0, baseXPPerUnitChance: 12_500),
        SessionDropEntry(itemID: "bonus_xp_potion", kind: .potion, maximumChance: 0.10, baseXPPerUnitChance: 12_500),
        SessionDropEntry(itemID: "lamp_lesser", kind: .lamp, maximumChance: 0.20, baseXPPerUnitChance: 6_250),
        SessionDropEntry(itemID: "lamp_standard", kind: .lamp, maximumChance: 0.08, baseXPPerUnitChance: 15_625),
        SessionDropEntry(itemID: "lamp_greater", kind: .lamp, maximumChance: 0.03, baseXPPerUnitChance: 41_667),
        SessionDropEntry(itemID: "lamp_radiant", kind: .lamp, maximumChance: 0.005, baseXPPerUnitChance: 250_000)
    ])

    /// The table a stored workout was rolled on; nil for a number this build does not know.
    public static func supported(version: Int) -> SessionDropTable? {
        [original, `default`].first { $0.version == version }
    }

    /// `min(maximumChance, baseWorkoutXP / baseXPPerUnitChance)`. The Barbell
    /// (`EquipmentDropTable.chance(for:baseWorkoutXP:)`) followed this same
    /// single-cap shape at release, but now follows its own curve (Task 5b,
    /// 2026-09-23); this session loot table's rows are unchanged.
    public static func chance(entry: SessionDropEntry, baseWorkoutXP: Double) -> Double {
        guard baseWorkoutXP.isFinite, baseWorkoutXP > 0 else { return 0 }
        return min(entry.maximumChance, baseWorkoutXP / entry.baseXPPerUnitChance)
    }

    /// Rolls every entry of `self` independently against `baseWorkoutXP`.
    ///
    /// `unitRolls` must carry exactly `entries.count + 1` values, each a
    /// finite `[0, 1)` unit roll — the caller's contract, the same one
    /// `dropRoll()` promises the Barbell and every pet roll. A malformed
    /// array (wrong length, or any element non-finite or outside `[0, 1)`)
    /// rolls nothing rather than trapping, the same recovery
    /// `EquipmentDropTable.roll` gives a malformed roll array; the persistence
    /// layer re-validates independently before anything is written; see
    /// `validate(sessionDrops:)`.
    public func roll(baseWorkoutXP: Double, unitRolls: [Double]) -> [SessionDropRoll] {
        guard unitRolls.count == entries.count + 1,
              unitRolls.allSatisfy({ $0.isFinite && (0..<1).contains($0) })
        else { return [] }

        var drops: [SessionDropRoll] = []
        for (index, entry) in entries.enumerated() {
            let roll = unitRolls[index]
            let chance = Self.chance(entry: entry, baseWorkoutXP: baseWorkoutXP)
            guard chance > 0, roll < chance else { continue }

            let itemID: ItemID
            if let entryItemID = entry.itemID {
                itemID = entryItemID
            } else {
                let sets = FragmentSets.all
                let setPickRoll = unitRolls[entries.count]
                let pickedIndex = min(sets.count - 1, Int(setPickRoll * Double(sets.count)))
                itemID = sets[pickedIndex].itemID
            }
            drops.append(SessionDropRoll(itemID: itemID, quantity: 1, roll: roll, chance: chance))
        }
        return drops
    }
}
