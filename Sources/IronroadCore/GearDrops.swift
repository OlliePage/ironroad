import Foundation

public struct GearDropEntry: Sendable, Equatable {
    public let itemID: ItemID
    /// 1 in N per full-size workout.
    public let oneIn: Double

    public init(itemID: ItemID, oneIn: Double) {
        self.itemID = itemID
        self.oneIn = oneIn
    }
}

/// One entry's roll for one workout. Kept whether it won or not, so a replay
/// can rebuild the same decision from the stored number.
public struct GearDropRoll: Sendable, Equatable {
    public let itemID: ItemID
    public let roll: Double
    public let oneIn: Double
    public let chance: Double
    public var won: Bool { roll < chance }

    public init(itemID: ItemID, roll: Double, oneIn: Double, chance: Double) {
        self.itemID = itemID
        self.roll = roll
        self.oneIn = oneIn
        self.chance = chance
    }
}

/// The weapons and armour that can drop from a workout, and the ingredients
/// for mixing, one independent roll each, read from the `gear_drop` rows of
/// the compiled content.
public struct GearDropTable: Sendable, Equatable {
    /// A full-size workout: the cap every workout table shares (item concepts doc, line 81).
    public static let fullSizeBaseXP = 1_250.0

    /// Sorted by item id, so the order of the rolls never depends on row order.
    public let entries: [GearDropEntry]

    public init(entries: [GearDropEntry]) {
        self.entries = entries.sorted { $0.itemID.rawValue < $1.itemID.rawValue }
    }

    /// The weapons and armour that every workout rolls for.
    public static let builtIn = builtInTables.gear

    /// The Prayer and Endurance gear (`SkillGearRules`). A session rolls only
    /// for the pieces that `found(inSessionEarning:activity:)` leaves it.
    public static let builtInSkillGear = builtInTables.skillGear

    /// The weapons and armour with the mixing ingredients beside them, rolled
    /// for only while mixing is switched on. A workout keeps the rolls it was
    /// given, so moving that switch changes no stored workout.
    public static let builtInWithIngredients = builtInTables.withIngredients

    /// Decoded once from the compiled content, without `ContentChecker`, the
    /// way `ItemCatalog.all` is (the checker reads the catalogue, so calling
    /// it from here could recurse during static initialisation).
    private static let builtInTables: (gear: GearDropTable, skillGear: GearDropTable, withIngredients: GearDropTable) = {
        guard let data = BuiltInContent.json.data(using: .utf8) else {
            preconditionFailure("GearDropTable.builtIn: BuiltInContent.json is not valid UTF-8")
        }
        do {
            let document = try JSONDecoder().decode(ContentDocument.self, from: data)
            let gearKinds: Set<String> = [ItemKind.weapon.rawValue, ItemKind.armour.rawValue]
            let gearIDs = Set(document.items.filter { gearKinds.contains($0.kind) }.map(\.id))
            let skillGearIDs = Set(SkillGearRules.live.itemIDs.map(\.rawValue))
            let everyWorkout = document.gearDrops.filter { !skillGearIDs.contains($0.itemID) }
            func table(_ rows: [GearDropRow]) -> GearDropTable {
                GearDropTable(entries: rows.map { GearDropEntry(itemID: ItemID(rawValue: $0.itemID), oneIn: $0.oneIn) })
            }
            return (table(everyWorkout.filter { gearIDs.contains($0.itemID) }),
                    table(document.gearDrops.filter { skillGearIDs.contains($0.itemID) }), table(everyWorkout))
        } catch {
            preconditionFailure("GearDropTable.builtIn: BuiltInContent.json failed to decode: \(error)")
        }
    }()

    /// This table with only the skill gear that a session can find
    /// (`SkillGearRules.isFound`), and everything else in it.
    public func found(inSessionEarning baseXPBySkill: [Skill: Double], activity: ActivityType?) -> GearDropTable {
        GearDropTable(entries: entries.filter { entry in
            guard let piece = SkillGearRules.live.piece(entry.itemID) else { return true }
            return SkillGearRules.live.isFound(piece, inSessionEarning: baseXPBySkill, activity: activity)
        })
    }

    /// Smaller workouts scale the chance down in proportion; bigger ones are
    /// capped at the full-size chance.
    public static func chance(oneIn: Double, baseWorkoutXP: Double) -> Double {
        guard baseWorkoutXP.isFinite, baseWorkoutXP > 0 else { return 0 }
        return min(1, baseWorkoutXP / fullSizeBaseXP) / oneIn
    }

    public func roll(baseWorkoutXP: Double, unitRolls: [Double]) -> [GearDropRoll] {
        guard unitRolls.count == entries.count else { return [] }
        return zip(entries, unitRolls).map { entry, unitRoll in
            GearDropRoll(
                itemID: entry.itemID, roll: unitRoll, oneIn: entry.oneIn,
                chance: Self.chance(oneIn: entry.oneIn, baseWorkoutXP: baseWorkoutXP)
            )
        }
    }
}
