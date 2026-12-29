import Foundation

/// What a won fight may leave beside the creature's own drops: one piece of a
/// lifting outfit (Ollie, 24 September 2026, *"monsters & bosses as well as
/// workouts"*). `docs/superpowers/specs/2026-12-28-fight-gear-design.md` has
/// the reasons and a worked example.
///
/// Prayer and Endurance gear is not here. It is found only by its own kind of
/// workout, which Ollie ruled the same day.
public struct FightGearOdds: Sendable, Equatable {
    /// One kind of creature.
    public struct Row: Sendable, Equatable {
        public let isBoss: Bool
        public let tier: Int
        /// Wins in a thousand that leave a piece of each grade. Every piece of
        /// a grade is equally likely.
        public let perMille: [OutfitGrade: Int]

        public init(isBoss: Bool, tier: Int, perMille: [OutfitGrade: Int]) {
            self.isBoss = isBoss
            self.tier = tier
            self.perMille = perMille
        }
    }

    public let rows: [Row]

    public init(rows: [Row]) { self.rows = rows }

    /// **A proposal, waiting for Ollie.** Nobody has decided these numbers, and
    /// this table is the only place they stand: change it and the finds, the
    /// Bestiary and its words all follow.
    public static let proposed = FightGearOdds(rows: [
        Row(isBoss: false, tier: 1, perMille: [.early: 10]),
        Row(isBoss: false, tier: 2, perMille: [.mid: 10]),
        Row(isBoss: false, tier: 3, perMille: [.late: 10]),
        Row(isBoss: true, tier: 1, perMille: [.early: 40, .mid: 10]),
        Row(isBoss: true, tier: 2, perMille: [.mid: 40, .late: 10]),
        Row(isBoss: true, tier: 3, perMille: [.late: 40, .end: 10])
    ])

    /// The grades `species` can leave, weakest first.
    public func grades(for species: Species) -> [(grade: OutfitGrade, perMille: Int)] {
        let row = rows.first { $0.isBoss == species.isBoss && $0.tier == species.tier }
        return OutfitGrade.allCases.compactMap { grade in
            row?.perMille[grade].map { (grade: grade, perMille: $0) }
        }
    }

    /// The piece a win leaves, or nil. Both rolls are in `0..<1`: the first
    /// decides whether there is a piece and its grade, the second which piece.
    public func find(from species: Species, in outfits: OutfitLadder, findRoll: Double, pickRoll: Double) -> ItemID? {
        var below = 0
        for (grade, perMille) in grades(for: species) {
            below += perMille
            guard findRoll * 1_000 < Double(below) else { continue }
            let pieces = outfits.pieces(in: grade)
            return pieces[min(pieces.count - 1, Int(pickRoll * Double(pieces.count)))].id
        }
        return nil
    }
}

/// One grade a creature can leave, for its card in the Bestiary.
public struct GearChancePayload: Codable, Sendable, Equatable {
    /// "Leather".
    public let grade: String
    /// The grade's pieces, any of which it may be.
    public let itemIDs: [ItemID]
    public let perMille: Int

    public init(grade: String, itemIDs: [ItemID], perMille: Int) {
        self.grade = grade
        self.itemIDs = itemIDs
        self.perMille = perMille
    }
}

extension Journey {
    /// Whether the road itself put `species` on this leg of the walk `ordinal`
    /// names: the creature that stepped out there, one that lives at the den,
    /// or the region's boss. A phone may ask to fight anything at all, and only
    /// what the road holds can leave armour (`FightGearOdds`).
    ///
    /// Nobody tells the server which creature a den holds, so any that lives in
    /// that country will do. A region with no `Wilds` has no such creatures.
    public static func roadHolds(
        _ species: Species, regionID: String, leg: Int, ordinal: Int64, constants: Constants = .default
    ) -> Bool {
        switch constants.nodeKind(regionID: regionID, leg: leg) {
        case nil:
            return false
        case .boss:
            return constants.regionBoss(for: regionID) == species.id
        case .den:
            guard let wilds = constants.regionWilds[regionID] else { return false }
            return SpeciesRegistry.eligible(biome: wilds.biome, maximumTier: wilds.tier).contains(species)
        default:
            return wildEncounter(regionID: regionID, leg: leg, ordinal: ordinal, constants: constants) == species.id
        }
    }
}
