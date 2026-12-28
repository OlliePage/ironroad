import Foundation

/// The four grades of lifting outfit, weakest first (EP11).
public enum OutfitGrade: Int, CaseIterable, Sendable {
    case early, mid, late, end

    public var displayName: String {
        switch self {
        case .early: "Leather"
        case .mid: "Ironbound"
        case .late: "Plate"
        case .end: "Blackiron"
        }
    }
}

/// The outfits' numbers. Each workout saves the version its find was rolled
/// under, so new numbers never re-judge old luck.
public struct OutfitRules: Sendable, Equatable {
    public struct GradeRules: Sendable, Equatable {
        /// The best-ever lifting level at which the grade's easiest piece can
        /// be worn, and so when it becomes the grade a player finds most.
        public let opensAtLevel: Int
        /// What all five pieces together multiply lifting XP by.
        public let fullOutfitMultiplier: Double

        /// The five pieces are equally strong and multiply together.
        public var pieceMultiplier: Double { pow(fullOutfitMultiplier, 1 / Double(OutfitLadder.slots.count)) }
    }

    public let id: Int
    public let grades: [OutfitGrade: GradeRules]
    /// Rises evenly from no chance at no XP through each point, then stays flat.
    let odds: [EquipmentDropPoint]
    /// A grade roll below the first is the best grade the level allows, below
    /// the second is a weaker one, and the rest are the grade above.
    let sameGradeBelow: Double
    let lowerGradeBelow: Double
    /// Weaker finds share every grade under the best one evenly. Otherwise they
    /// are all the grade just under it.
    let findsEveryWeakerGrade: Bool

    /// Option B exactly as it was measured (decision 40, EP15).
    public static let v1 = OutfitRules(
        id: 1,
        grades: [
            .early: .init(opensAtLevel: 1, fullOutfitMultiplier: 1.5),
            .mid: .init(opensAtLevel: 20, fullOutfitMultiplier: 2.5),
            .late: .init(opensAtLevel: 50, fullOutfitMultiplier: 4.5),
            .end: .init(opensAtLevel: 75, fullOutfitMultiplier: 7)
        ],
        // The Ironbound Barbell's odds on 22 December 2026, copied so that a
        // later change to the Barbell cannot rewrite outfit finds.
        odds: [
            .init(baseWorkoutXP: 20_000, chance: 0.15),
            .init(baseWorkoutXP: 30_000, chance: 0.175),
            .init(baseWorkoutXP: 40_000, chance: 0.20)
        ],
        sameGradeBelow: 0.80,
        lowerGradeBelow: 0.95,
        findsEveryWeakerGrade: false
    )

    /// Option B, except where its weaker finds land. Under v1 nobody past level
    /// 50 could find a Leather piece, nor past 75 an Ironbound one, though the
    /// Log keeps a place for each.
    public static let v2 = OutfitRules(
        id: 2, grades: v1.grades, odds: v1.odds,
        sameGradeBelow: v1.sameGradeBelow, lowerGradeBelow: v1.lowerGradeBelow, findsEveryWeakerGrade: true
    )

    /// What the game rolls new finds under.
    public static let current = v2

    public static let registry = [v1.id: v1, v2.id: v2]

    public func chance(gearedXP: Double) -> Double {
        EquipmentDropTable.chance(curve: odds, baseWorkoutXP: gearedXP)
    }

    /// There is nothing below early or above end, so those rolls stay put.
    public func grade(bestLiftingLevel: Int, roll: Double) -> OutfitGrade {
        let current = OutfitGrade.allCases.last { (grades[$0]?.opensAtLevel ?? .max) <= bestLiftingLevel } ?? .early
        if findsEveryWeakerGrade, (sameGradeBelow..<lowerGradeBelow).contains(roll) {
            let share = (roll - sameGradeBelow) / (lowerGradeBelow - sameGradeBelow)
            return OutfitGrade(rawValue: Int(share * Double(current.rawValue))) ?? current
        }
        let step = roll < sameGradeBelow ? 0 : roll < lowerGradeBelow ? -1 : 1
        return OutfitGrade(rawValue: current.rawValue + step) ?? current
    }
}

/// What an outfit find is judged on, once its workout has counted.
public struct OutfitFindBasis: Sendable, Equatable {
    /// `WorkoutScoring.Result.gearedXP`.
    public let gearedXP: Double
    public let bestLiftingLevel: Int

    public init(gearedXP: Double, bestLiftingLevel: Int) {
        self.gearedXP = gearedXP
        self.bestLiftingLevel = bestLiftingLevel
    }
}

/// One workout's outfit find, rolled when the workout first arrives. The piece
/// each grade would give is settled with it, so neither an edit nor a later
/// change to the outfits can turn it into something else.
public struct OutfitDraw: Codable, Sendable, Equatable {
    public let rulesID: Int
    public let findRoll: Double
    public let gradeRoll: Double
    /// One per grade, early to end.
    public let itemIDs: [ItemID]

    public init(rulesID: Int, findRoll: Double, gradeRoll: Double, itemIDs: [ItemID]) {
        self.rulesID = rulesID
        self.findRoll = findRoll
        self.gradeRoll = gradeRoll
        self.itemIDs = itemIDs
    }

    public var isValid: Bool {
        OutfitRules.registry[rulesID] != nil
            && [findRoll, gradeRoll].allSatisfy { $0.isFinite && (0..<1).contains($0) }
            && itemIDs.count == OutfitGrade.allCases.count && itemIDs.allSatisfy { !$0.rawValue.isEmpty }
    }

    /// The piece this workout finds, or nil. A damaged draw finds nothing.
    public func find(on basis: OutfitFindBasis) -> SessionDropRoll? {
        guard isValid, let rules = OutfitRules.registry[rulesID] else { return nil }
        let chance = rules.chance(gearedXP: basis.gearedXP)
        guard findRoll < chance else { return nil }
        let grade = rules.grade(bestLiftingLevel: basis.bestLiftingLevel, roll: gradeRoll)
        return SessionDropRoll(itemID: itemIDs[grade.rawValue], quantity: 1, roll: findRoll, chance: chance)
    }
}

/// A worn piece as it counted when a workout first arrived.
public struct WornOutfitPiece: Codable, Sendable, Equatable {
    public let itemID: ItemID
    /// What it multiplied by that day, as worn as it was.
    public let multiplier: Double
    /// The workouts behind it (`GearWear`). Nil where nothing wore out, and
    /// such a workout is never counted against the piece.
    public let wear: Int?

    public init(itemID: ItemID, multiplier: Double, wear: Int? = nil) {
        self.itemID = itemID
        self.multiplier = multiplier
        self.wear = wear
    }
}

extension Collection<WornOutfitPiece> {
    /// What the pieces multiply lifting XP by together; 1 for none.
    public var liftingXPMultiplier: Double { reduce(1) { $0 * $1.multiplier } }
}

/// A workout's outfit and find, saved with its scoring input. An edit reuses
/// both, so nobody can re-roll or dress up by editing a workout.
public struct OutfitAtIngest: Codable, Sendable, Equatable {
    public let worn: [WornOutfitPiece]
    public let draw: OutfitDraw

    public init(worn: [WornOutfitPiece], draw: OutfitDraw) {
        self.worn = worn
        self.draw = draw
    }

    public var isValid: Bool {
        draw.isValid && Set(worn.map(\.itemID)).count == worn.count
            && worn.allSatisfy { !$0.itemID.rawValue.isEmpty && $0.multiplier.isFinite && $0.multiplier > 0 && ($0.wear ?? 0) >= 0 }
    }

    /// `modifiers` with the worn pieces multiplied into every lifting skill
    /// each exercise trains. Only a gear-led version counts them, so rescoring
    /// to an earlier one takes the outfit off too. Worked out at every scoring
    /// instead of saved, so it still fits an exercise that is credited to other
    /// skills later on.
    public static func modifiers(
        worn: [WornOutfitPiece], exercises: [LiftingXP.Exercise], over modifiers: [String: [Skill: Double]],
        version: ScoringVersion
    ) -> [String: [Skill: Double]] {
        guard version.gearLed != nil, !worn.isEmpty else { return modifiers }
        let outfit = worn.liftingXPMultiplier
        return exercises.reduce(into: modifiers) { result, exercise in
            for skill in exercise.attribution.map(\.skill) where skill.isLifting {
                result[exercise.id, default: [:]][skill] = (modifiers[exercise.id]?[skill] ?? 1) * outfit
            }
        }
    }
}

/// Every lifting outfit piece a player can find: one for each outfit slot in
/// each grade. Making one checks it, so a half-finished ladder cannot go live.
public struct OutfitLadder: Sendable, Equatable {
    public enum Error: Swift.Error, Equatable, Sendable {
        case needsOnePieceForEachSlot(OutfitGrade)
        case needsAnyLiftingLevel(ItemID)
        case wrongEasiestLevel(OutfitGrade)
        case repeatedItem(ItemID)
    }

    public static let slots: [WornSlot] = [.head, .body, .legs, .hands, .feet]

    /// The outfits in the game: Leather, Ironbound, Plate and Blackiron.
    /// Their levels and names are rows in the content file.
    public static let live: OutfitLadder = {
        do {
            return try OutfitLadder(liveFrom: ItemCatalog.all)
        } catch {
            preconditionFailure("OutfitLadder.live: \(error)")
        }
    }()

    static let liveIDs: [OutfitGrade: [ItemID]] = [
        .early: ["leather_hood", "leather_jerkin", "leather_leggings", "leather_palm_guards", "wayfarer_boots"],
        .mid: ["ironbound_headguard", "strongmans_harness", "quilted_knee_wraps", "knurled_gauntlets", "wooden_heeled_boots"],
        .late: ["plate_helm", "plate_cuirass", "plate_greaves", "plate_gauntlets", "plate_sabatons"],
        .end: ["blackiron_helm", "blackiron_cuirass", "blackiron_greaves", "blackiron_gauntlets", "blackiron_sabatons"]
    ]

    init(liveFrom items: [ItemDefinition]) throws {
        try self.init(itemsByGrade: Self.liveIDs.mapValues { ids in ids.compactMap { id in items.first { $0.id == id } } })
    }

    public let rules: OutfitRules
    private let piecesByGrade: [OutfitGrade: [ItemDefinition]]

    /// A grade's five pieces, in `slots` order.
    public func pieces(in grade: OutfitGrade) -> [ItemDefinition] { piecesByGrade[grade] ?? [] }

    public var itemIDs: Set<ItemID> { Set(piecesByGrade.values.joined().map(\.id)) }

    /// What one piece multiplies lifting XP by while it counts; nil for
    /// anything that is not an outfit piece.
    public func multiplier(for itemID: ItemID) -> Double? {
        grade(of: itemID).flatMap { rules.grades[$0]?.pieceMultiplier }
    }

    /// What mending one costs; nil for anything that is not an outfit piece.
    public func mendThousandths(for itemID: ItemID) -> Int64? {
        grade(of: itemID).flatMap { GearWear.mendThousandths[$0] }
    }

    private func grade(of itemID: ItemID) -> OutfitGrade? {
        OutfitGrade.allCases.first { pieces(in: $0).contains { $0.id == itemID } }
    }

    public init(itemsByGrade: [OutfitGrade: [ItemDefinition]], rules: OutfitRules = .current) throws {
        var ordered: [OutfitGrade: [ItemDefinition]] = [:]
        var seen: Set<ItemID> = []
        for grade in OutfitGrade.allCases {
            let items = itemsByGrade[grade] ?? []
            let inOrder = Self.slots.compactMap { slot in items.first { $0.slot == slot } }
            guard items.count == Self.slots.count, inOrder.count == items.count else {
                throw Error.needsOnePieceForEachSlot(grade)
            }
            let levels = try inOrder.map { item in
                guard let requirement = item.requirement, requirement.skill == nil else {
                    throw Error.needsAnyLiftingLevel(item.id)
                }
                guard seen.insert(item.id).inserted else { throw Error.repeatedItem(item.id) }
                return requirement.level
            }
            guard levels.min() == rules.grades[grade]?.opensAtLevel else { throw Error.wrongEasiestLevel(grade) }
            ordered[grade] = inOrder
        }
        self.rules = rules
        piecesByGrade = ordered
    }

    /// The worn pieces that count: outfit pieces in their own slot that the
    /// player's best-ever levels still allow. A correction can leave a piece
    /// on that is out of reach again; it stays worn and adds nothing (EP5, EP13).
    /// `wear` is the workouts behind each piece, or nil while nothing wears out.
    public func wornPieces(_ worn: [WornSlot: ItemID], levelsBySkill: [Skill: Int], wear: [ItemID: Int]? = nil) -> [WornOutfitPiece] {
        let pieces = piecesByGrade.values.joined()
        return Self.slots.compactMap { slot in
            guard let item = pieces.first(where: { $0.slot == slot && $0.id == worn[slot] }),
                  ItemCatalog.canEquip(item, levelsBySkill: levelsBySkill), let multiplier = multiplier(for: item.id) else { return nil }
            guard let wear else { return WornOutfitPiece(itemID: item.id, multiplier: multiplier) }
            let workouts = wear[item.id] ?? 0
            return WornOutfitPiece(itemID: item.id, multiplier: GearWear.multiplier(multiplier, after: workouts), wear: workouts)
        }
    }

    /// Settles a workout's find from three rolls in `0..<1`.
    public func draw(findRoll: Double, gradeRoll: Double, pickRoll: Double) -> OutfitDraw {
        let slot = min(Self.slots.count - 1, Int(pickRoll * Double(Self.slots.count)))
        return OutfitDraw(rulesID: rules.id, findRoll: findRoll, gradeRoll: gradeRoll,
                          itemIDs: OutfitGrade.allCases.map { pieces(in: $0)[slot].id })
    }
}
