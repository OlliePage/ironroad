import Foundation

/// The gear that raises what Prayer or Endurance earns: the Abbey, Still-Hour,
/// Fellrunner and Tidewalker outfits, the Book of the Dead and the Night-Diver's
/// Goggles. The lifting outfits are `OutfitLadder`'s.
///
/// The numbers are the approved Armoury's (14 October 2026,
/// `design/items/approved/armoury-v1/balance-draft/catalogue.json`). They belong
/// to the scoring version that names them, so new numbers need new rules beside
/// these and a new version, or old sessions would change. That is why the levels
/// are here as well as in the item catalogue, which anybody may edit.
public struct SkillGearRules: Sendable, Equatable {
    public struct Piece: Sendable, Equatable {
        public let itemID: ItemID
        public let slot: WornSlot
        /// The best-ever level it asks for, and in which skill.
        public let requires: Skill
        public let level: Int
        /// The skill it raises. Only a session that earned XP in it can find one.
        public let skill: Skill
        public let percent: Int
        /// The one kind of activity it counts in and is found in. Nil for
        /// everything that trains the skill.
        public let activity: ActivityType?

        var multiplier: Double { 1 + Double(percent) / 100 }
    }

    /// Five pieces that pay a little more when they are all worn.
    public struct Outfit: Sendable, Equatable {
        /// `ItemDefinition.setID` of its pieces.
        public let setID: String
        public let displayName: String
        public let skill: Skill
        /// What wearing all five adds, multiplied into the pieces' own.
        public let percent: Int
        /// In `OutfitLadder.slots` order.
        public let itemIDs: [ItemID]

        var multiplier: Double { 1 + Double(percent) / 100 }
    }

    public let id: Int
    public let outfits: [Outfit]
    public let pieces: [Piece]

    public var itemIDs: Set<ItemID> { Set(pieces.map(\.itemID)) }

    public func piece(_ itemID: ItemID) -> Piece? { pieces.first { $0.itemID == itemID } }

    public func outfit(of itemID: ItemID) -> Outfit? { outfits.first { $0.itemIDs.contains(itemID) } }

    /// What an outfit's five pieces and its own bonus multiply to.
    public func fullMultiplier(_ outfit: Outfit) -> Double {
        outfit.itemIDs.compactMap { piece($0)?.multiplier }.reduce(outfit.multiplier, *)
    }

    public static let v1: SkillGearRules = {
        func outfit(_ setID: String, _ name: String, _ skill: Skill, allFive percent: Int,
                    _ pieces: [(id: ItemID, percent: Int, requires: Skill, level: Int)]) -> (Outfit, [Piece]) {
            (Outfit(setID: setID, displayName: name, skill: skill, percent: percent, itemIDs: pieces.map(\.id)),
             zip(OutfitLadder.slots, pieces).map { slot, piece in
                 Piece(itemID: piece.id, slot: slot, requires: piece.requires, level: piece.level, skill: skill,
                       percent: piece.percent, activity: nil)
             })
        }
        let sets = [
            outfit("abbey", "Abbey", .prayer, allFive: 3, [
                ("abbey_cowl", 3, .prayer, 5), ("abbey_robe", 5, .prayer, 10), ("abbey_robe_skirt", 3, .prayer, 10),
                ("abbey_handwraps", 2, .prayer, 5), ("rope_sandals", 1, .prayer, 1)
            ]),
            outfit("still_hour", "Still-Hour", .prayer, allFive: 5, [
                ("still_hour_cowl", 8, .prayer, 45), ("still_hour_robe", 12, .prayer, 55), ("still_hour_skirt", 10, .prayer, 50),
                ("still_hour_handwraps", 6, .prayer, 45), ("still_hour_slippers", 6, .prayer, 50)
            ]),
            outfit("fellrunner", "Fellrunner", .endurance, allFive: 3, [
                ("fellrunners_cap", 3, .endurance, 15), ("fellrunners_vest", 4, .endurance, 20),
                ("fellrunners_breeches", 3, .flexibility, 15), ("fellrunners_gloves", 2, .flexibility, 10),
                ("fellrunners_studs", 4, .endurance, 25)
            ]),
            outfit("tidewalker", "Tidewalker", .endurance, allFive: 5, [
                ("tidewalker_hood", 8, .endurance, 50), ("tidewalker_coat", 12, .endurance, 60),
                ("tidewalker_breeches", 10, .flexibility, 55), ("tidewalker_gloves", 6, .flexibility, 50),
                ("tidewalker_boots", 8, .endurance, 55)
            ])
        ]
        let others = [
            Piece(itemID: "book_of_the_dead", slot: .shield, requires: .prayer, level: 70, skill: .prayer, percent: 15, activity: nil),
            Piece(itemID: "night_divers_goggles", slot: .head, requires: .endurance, level: 40, skill: .endurance, percent: 10,
                  activity: .swimming)
        ]
        return SkillGearRules(id: 1, outfits: sets.map { $0.0 }, pieces: sets.flatMap { $0.1 } + others)
    }()

    /// The gear in the game today: what can be found, and what the app describes.
    public static let live = v1

    // MARK: What is worn

    /// What the worn gear raises: one entry for each skill, and one more for
    /// each kind of activity that some of it is only for. A piece counts in its
    /// own slot, while the player's best-ever levels allow it (EP5, EP13).
    /// Pieces multiply together, with no cap, and all five of an outfit bring
    /// its own bonus. Four bring none of it.
    public func boosts(worn: [WornSlot: ItemID], levelsBySkill: [Skill: Int]) -> [SkillGearBoost] {
        let counted = counted(worn: worn, levelsBySkill: levelsBySkill)
        guard !counted.isEmpty else { return [] }
        let ids = Set(counted.map(\.itemID))
        let full = outfits.filter { ids.isSuperset(of: $0.itemIDs) }
        var boosts: [SkillGearBoost] = []
        for skill in Skill.allCases {
            let own = counted.filter { $0.skill == skill }
            let always = own.filter { $0.activity == nil }.map(\.multiplier) + full.filter { $0.skill == skill }.map(\.multiplier)
            if !always.isEmpty { boosts.append(.init(skill: skill, activity: nil, multiplier: always.reduce(1, *))) }
            for activity in ActivityType.allCases {
                let only = own.filter { $0.activity == activity }.map(\.multiplier)
                if !only.isEmpty { boosts.append(.init(skill: skill, activity: activity, multiplier: only.reduce(1, *))) }
            }
        }
        return boosts
    }

    private func counted(worn: [WornSlot: ItemID], levelsBySkill: [Skill: Int]) -> [Piece] {
        pieces.filter {
            worn[$0.slot] == $0.itemID && (levelsBySkill[$0.requires] ?? LevelCurve.minimumLevel) >= $0.level
        }
    }

    /// The worn pieces that raised what one session earned, which is what wears
    /// them (`GearWear`).
    public func used(worn: [WornSlot: ItemID], levelsBySkill: [Skill: Int], inSessionEarning baseXPBySkill: [Skill: Double],
                     activity: ActivityType?) -> [ItemID] {
        counted(worn: worn, levelsBySkill: levelsBySkill)
            .filter { isFound($0, inSessionEarning: baseXPBySkill, activity: activity) }.map(\.itemID)
    }

    // MARK: What is found

    /// Whether a session can find this piece: it earned XP in the piece's skill,
    /// and was the right activity where the piece is only for one
    /// (24 September 2026: "only from that skill's own kind of workout").
    func isFound(_ piece: Piece, inSessionEarning baseXPBySkill: [Skill: Double], activity: ActivityType?) -> Bool {
        guard (baseXPBySkill[piece.skill] ?? 0) > 0 else { return false }
        return piece.activity == nil || piece.activity == activity
    }
}

/// What worn gear multiplies one skill's XP by. The server sends it and the app
/// repeats it, so the two cannot disagree about what is paid.
public struct SkillGearBoost: Codable, Sendable, Equatable {
    /// `Skill.rawValue`, so that a skill this app does not know cannot stop the
    /// reply decoding.
    public let skill: String
    /// `ActivityType.rawValue` of the one activity it counts in. Nil for all.
    public let activity: String?
    public let multiplier: Double

    public init(skill: Skill, activity: ActivityType?, multiplier: Double) {
        self.skill = skill.rawValue
        self.activity = activity?.rawValue
        self.multiplier = multiplier
    }
}

extension Collection<SkillGearBoost> {
    /// What each skill's base XP is multiplied by in one session. A skill that
    /// nothing raises is left out.
    public func multipliers(in activity: ActivityType?) -> [Skill: Double] {
        reduce(into: [:]) { result, boost in
            guard let skill = Skill(rawValue: boost.skill), boost.activity == nil || boost.activity == activity?.rawValue else { return }
            result[skill, default: 1] *= boost.multiplier
        }
    }
}

extension ScoringVersion {
    /// What gear worn as a session arrived multiplies its base XP by. Nothing
    /// under a version with no skill gear, so scoring to one takes it off.
    public func gearMultipliers(
        worn: [WornSlot: ItemID], activity: ActivityType?, totalsBefore: [Skill: SkillTotals]
    ) -> [Skill: Double] {
        guard let skillGear, !worn.isEmpty else { return [:] }
        return skillGear.boosts(worn: worn, levelsBySkill: totalsBefore.mapValues(\.peakLevel)).multipliers(in: activity)
    }
}
