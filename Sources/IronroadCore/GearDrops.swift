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

/// The weapons and armour that can drop from a workout, one independent
/// roll each, read from the `gear_drop` rows of the compiled content.
public struct GearDropTable: Sendable, Equatable {
    /// A full-size workout: the cap every workout table shares (item concepts doc, line 81).
    public static let fullSizeBaseXP = 1_250.0

    /// Sorted by item id, so the order of the rolls never depends on row order.
    public let entries: [GearDropEntry]

    public init(entries: [GearDropEntry]) {
        self.entries = entries.sorted { $0.itemID.rawValue < $1.itemID.rawValue }
    }

    /// Decoded once from the compiled content, without `ContentChecker`, the
    /// way `ItemCatalog.all` is (the checker reads the catalogue, so calling
    /// it from here could recurse during static initialisation).
    public static let builtIn: GearDropTable = {
        guard let data = BuiltInContent.json.data(using: .utf8) else {
            preconditionFailure("GearDropTable.builtIn: BuiltInContent.json is not valid UTF-8")
        }
        do {
            let document = try JSONDecoder().decode(ContentDocument.self, from: data)
            return GearDropTable(entries: document.gearDrops.map {
                GearDropEntry(itemID: ItemID(rawValue: $0.itemID), oneIn: $0.oneIn)
            })
        } catch {
            preconditionFailure("GearDropTable.builtIn: BuiltInContent.json failed to decode: \(error)")
        }
    }()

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
