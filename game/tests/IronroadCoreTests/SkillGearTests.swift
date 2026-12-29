import Foundation
import Testing

@testable import IronroadCore

/// The approved Armoury catalogue (14 October 2026), read for the numbers that
/// the rules copy from it.
private struct ApprovedArmoury: Decodable {
    struct Boost: Decodable {
        let skills: [String]
        let numerator: Int
        let denominator: Int
        let source: String

        enum CodingKeys: String, CodingKey {
            case skills, source
            case numerator = "multiplier_numerator"
            case denominator = "multiplier_denominator"
        }
        var percent: Int { (numerator - denominator) * 100 / denominator }
    }
    struct Requirement: Decodable { let skill: String, level: Int }
    struct Item: Decodable {
        let id: String
        let name: String
        let slot: String?
        let requirement: Requirement?
        let rarity: String
        let defence: Int?
        let boosts: [Boost]

        enum CodingKeys: String, CodingKey {
            case id = "proposal_id"
            case name, slot, requirement, rarity, defence
            case boosts = "xp_boosts"
        }
    }
    struct Outfit: Decodable {
        let id: String
        let name: String
        let itemIDs: [String]
        let bonus: Boost

        enum CodingKeys: String, CodingKey {
            case id = "set_id"
            case name
            case itemIDs = "item_ids"
            case bonus = "full_set_bonus"
        }
    }
    let sets: [Outfit]
    let items: [Item]

    static func read() throws -> ApprovedArmoury {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let file = root.appendingPathComponent("design/items/approved/armoury-v1/balance-draft/catalogue.json")
        return try JSONDecoder().decode(ApprovedArmoury.self, from: Data(contentsOf: file))
    }
}

private func outfit(_ setID: String) throws -> [WornSlot: ItemID] {
    let outfit = try #require(SkillGearRules.v1.outfits.first { $0.setID == setID })
    return Dictionary(uniqueKeysWithValues: zip(OutfitLadder.slots, outfit.itemIDs))
}

private let everyLevel = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 99) })

private func isNear(_ first: Double?, _ second: Double) -> Bool { first.map { abs($0 - second) < 1e-9 } ?? false }

@Suite("Prayer and Endurance gear")
struct SkillGearTests {
    private let rules = SkillGearRules.v1

    // MARK: The numbers

    @Test("Every piece has the approved skill, percentage, slot and level, and so does its row in the catalogue")
    func approvedPieces() throws {
        let approved = Dictionary(uniqueKeysWithValues: try ApprovedArmoury.read().items.map { ($0.id, $0) })
        #expect(rules.pieces.count == 22 && rules.itemIDs.count == 22)
        for piece in rules.pieces {
            let id = piece.itemID.rawValue
            let source = try #require(approved[id], "\(id)")
            let boost = try #require(source.boosts.first, "\(id)")
            #expect(source.boosts.count == 1 && boost.skills == [piece.skill.rawValue], "\(id)")
            #expect(boost.percent == piece.percent, "\(id)")
            #expect((boost.source == "swimming" ? .swimming : nil) == piece.activity, "\(id)")
            #expect(source.requirement?.skill == piece.requires.rawValue && source.requirement?.level == piece.level, "\(id)")
            #expect(source.slot == piece.slot.rawValue, "\(id)")

            let item = try #require(ItemCatalog.item(piece.itemID), "\(id)")
            #expect(item.name == source.name && item.slot == piece.slot && item.defence == source.defence, "\(id)")
            #expect(item.requirement == EquipRequirement(skill: piece.requires, level: piece.level), "\(id)")
            #expect(item.setID == rules.outfit(of: piece.itemID)?.setID, "\(id)")
            #expect(ItemCatalog.rarity(of: piece.itemID)?.rawValue == source.rarity, "\(id)")
            #expect(!item.soldInShop && !item.ledgerSide, "\(id)")
        }
    }

    @Test("Each outfit is the approved five with the approved bonus")
    func approvedOutfits() throws {
        let approved = Dictionary(uniqueKeysWithValues: try ApprovedArmoury.read().sets.map { ($0.id, $0) })
        #expect(rules.outfits.map(\.setID) == ["abbey", "still_hour", "fellrunner", "tidewalker"])
        for outfit in rules.outfits {
            let source = try #require(approved[outfit.setID])
            #expect(outfit.displayName == source.name && outfit.itemIDs.map(\.rawValue) == source.itemIDs, "\(outfit.setID)")
            #expect(source.bonus.skills == [outfit.skill.rawValue] && source.bonus.percent == outfit.percent, "\(outfit.setID)")
        }
        for (setID, total) in [("abbey", 1.182), ("still_hour", 1.570), ("fellrunner", 1.206), ("tidewalker", 1.599)] {
            let outfit = try #require(rules.outfits.first { $0.setID == setID })
            #expect(abs(rules.fullMultiplier(outfit) - total) < 0.0005, "\(setID)")
        }
    }

    // MARK: What counts

    @Test("Pieces multiply together, and only all five of an outfit bring its bonus")
    func fiveAndFour() throws {
        var worn = try outfit("abbey")
        let five = rules.boosts(worn: worn, levelsBySkill: everyLevel)
        #expect(five.map(\.skill) == ["prayer"] && five.first?.activity == nil)
        #expect(isNear(five.first?.multiplier, 1.03 * 1.05 * 1.03 * 1.02 * 1.01 * 1.03))
        worn[.feet] = nil
        let four = rules.boosts(worn: worn, levelsBySkill: everyLevel)
        #expect(isNear(four.first?.multiplier, 1.03 * 1.05 * 1.03 * 1.02))
        // Another outfit's piece in the gap counts for itself and finishes nothing.
        worn[.feet] = "still_hour_slippers"
        #expect(isNear(rules.boosts(worn: worn, levelsBySkill: everyLevel).first?.multiplier, 1.03 * 1.05 * 1.03 * 1.02 * 1.06))
    }

    @Test("A piece counts from the level it asks for, and a missing skill is level 1")
    func levels() {
        func robe(_ level: Int?) -> [SkillGearBoost] {
            rules.boosts(worn: [.body: "abbey_robe"], levelsBySkill: level.map { [.prayer: $0] } ?? [:])
        }
        #expect(robe(nil).isEmpty && robe(9).isEmpty)
        #expect(isNear(robe(10).first?.multiplier, 1.05))
        #expect(isNear(rules.boosts(worn: [.feet: "rope_sandals"], levelsBySkill: [:]).first?.multiplier, 1.01))
        // The breeches ask for Flexibility and raise Endurance.
        #expect(rules.boosts(worn: [.legs: "fellrunners_breeches"], levelsBySkill: [.endurance: 99]).isEmpty)
        #expect(rules.boosts(worn: [.legs: "fellrunners_breeches"], levelsBySkill: [.flexibility: 15]).map(\.skill) == ["endurance"])
    }

    @Test("An outfit one of whose pieces is out of reach pays for the other four alone")
    func outOfReach() throws {
        // The Fellrunner's Studs ask for Endurance 25.
        let boosts = rules.boosts(worn: try outfit("fellrunner"), levelsBySkill: [.endurance: 24, .flexibility: 15])
        #expect(isNear(boosts.first?.multiplier, 1.03 * 1.04 * 1.03 * 1.02))
    }

    @Test("Other kit, an empty slot and a piece in the wrong one add nothing")
    func nothingElseCounts() {
        #expect(rules.boosts(worn: [:], levelsBySkill: everyLevel).isEmpty)
        #expect(rules.boosts(worn: [.head: "ironbound_headguard", .weapon: "iron_maul"], levelsBySkill: everyLevel).isEmpty)
        #expect(rules.boosts(worn: [.head: "abbey_robe"], levelsBySkill: everyLevel).isEmpty)
    }

    @Test("The goggles count in a swim and in nothing else")
    func goggles() {
        let worn: [WornSlot: ItemID] = [.head: "night_divers_goggles", .body: "tidewalker_coat", .shield: "book_of_the_dead"]
        let boosts = rules.boosts(worn: worn, levelsBySkill: everyLevel)
        #expect(isNear(boosts.multipliers(in: .swimming)[.endurance], 1.12 * 1.10))
        for activity in [ActivityType.running, .cycling, nil] {
            #expect(isNear(boosts.multipliers(in: activity)[.endurance], 1.12))
            #expect(isNear(boosts.multipliers(in: activity)[.prayer], 1.15))
        }
        let alone = rules.boosts(worn: [.head: "night_divers_goggles"], levelsBySkill: everyLevel)
        #expect(alone.multipliers(in: .running).isEmpty, "a run must not list a skill that nothing raises")
    }

    @Test("A boost for a skill or an activity this app does not know is passed over")
    func unknownBoost() throws {
        let json = #"[{"skill":"alchemy","multiplier":2},{"skill":"endurance","activity":"skydiving","multiplier":2},{"skill":"endurance","multiplier":1.5}]"#
        let boosts = try JSONDecoder().decode([SkillGearBoost].self, from: Data(json.utf8))
        #expect(boosts.multipliers(in: .running) == [.endurance: 1.5])
        #expect(boosts.compactMap(SkillGearCopy.worn) == ["Endurance gear +50% XP"])
    }

    // MARK: What it does to XP

    private func totals(_ levels: [Skill: Int]) -> [Skill: SkillTotals] {
        levels.reduce(into: [:]) {
            $0[$1.key] = SkillTotals(skill: $1.key, earned: Double(LevelCurve.xp(forLevel: $1.value)), granted: 0)
        }
    }

    @Test("Only versions 9 and on count it, so no session scored before it can change")
    func versions() throws {
        let worn = try outfit("abbey")
        let before = totals([.prayer: 40])
        #expect(ScoringVersion.v9.skillGear == .v1)
        #expect(!ScoringVersion.v9.gearMultipliers(worn: worn, activity: nil, totalsBefore: before).isEmpty)
        for version in ScoringVersion.registry.values where version.id < 9 {
            #expect(version.skillGear == nil, "v\(version.id) must stay frozen")
            #expect(version.gearMultipliers(worn: worn, activity: nil, totalsBefore: before).isEmpty, "v\(version.id)")
        }
    }

    @Test("Gear multiplies its own skill's XP and leaves every other skill's alone")
    func grading() throws {
        let base: [Skill: Double] = [.endurance: 900, .quads: 300]
        let before = totals([.endurance: 30, .flexibility: 20])
        let gear = ScoringVersion.v9.gearMultipliers(worn: try outfit("fellrunner"), activity: .running, totalsBefore: before)
        let bare = try WorkoutScoring.grade(baseXPBySkill: base, version: .v9, totalsBefore: before)
        let geared = try WorkoutScoring.grade(baseXPBySkill: base, version: .v9, totalsBefore: before, gear: gear)
        let full = 1.03 * 1.04 * 1.03 * 1.02 * 1.04 * 1.03
        #expect(isNear(geared.progressionBeforeEnergy[.endurance], (bare.progressionBeforeEnergy[.endurance] ?? 0) * full))
        #expect(geared.progressionBeforeEnergy[.quads] == bare.progressionBeforeEnergy[.quads])
        #expect(isNear(geared.levels[.endurance]?.gear, full))
        #expect(geared.levels[.endurance]?.multiplier == bare.levels[.endurance]?.multiplier)
        #expect(geared.levels[.quads]?.gear == nil && bare.levels[.endurance]?.gear == nil)
        #expect(throws: WorkoutScoring.Error.invalidModifier) {
            try WorkoutScoring.grade(baseXPBySkill: base, version: .v9, totalsBefore: before, gear: [.endurance: 0])
        }
    }

    @Test("A graded level without gear is written as it always was")
    func gradedLevelJSON() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(decoding: try encoder.encode(GradedLevel(level: 21, multiplier: 1.5)), as: UTF8.self) == #"{"level":21,"multiplier":1.5}"#)
        let old = try JSONDecoder().decode(GradedLevel.self, from: Data(#"{"level":21,"multiplier":1.5}"#.utf8))
        #expect(old == GradedLevel(level: 21, multiplier: 1.5))
    }

    /// The Abbey Robe asks for Prayer 10. The first sitting reaches it.
    @Test("In a replay each sitting is judged by the level held when it began")
    func replayedLevels() throws {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        func sitting(_ id: String, _ hours: Double, xp: Double, worn: [WornSlot: ItemID]) -> ProjectionEntry {
            .derivedAward(DerivedAwardEntry(id: id, occurredAt: start.addingTimeInterval(hours * 3_600), scoringVersion: 9,
                                            xpBySkill: [.prayer: xp], source: "health", worn: worn))
        }
        func prayer(_ worn: [WornSlot: ItemID], _ sittings: Int) throws -> Double {
            let stream = [sitting("a", 0, xp: 1_500, worn: worn), sitting("b", 1, xp: 100, worn: worn)]
            return try Projection.replay(stream: Array(stream.prefix(sittings)), versions: ScoringVersion.registry,
                                         evaluateDecayThrough: start.addingTimeInterval(7_200)).totals[.prayer]?.earned ?? 0
        }
        let robe: [WornSlot: ItemID] = [.body: "abbey_robe"]
        #expect(LevelCurve.level(forXP: 1_500) >= 10)
        #expect(try prayer(robe, 1) == prayer([:], 1), "level 1 cannot count the robe")
        let bare = try prayer([:], 2) - prayer([:], 1), robed = try prayer(robe, 2) - prayer(robe, 1)
        #expect(isNear(robed, bare * 1.05))
    }

    // MARK: What is found

    @Test("Every piece has odds that follow its rarity, and none of them is on every workout's table")
    func odds() {
        let oneIn: [ItemRarity: Double] = [.common: 150, .uncommon: 400, .rare: 1_000, .epic: 4_000]
        #expect(Set(GearDropTable.builtInSkillGear.entries.map(\.itemID)) == rules.itemIDs)
        for entry in GearDropTable.builtInSkillGear.entries {
            #expect(entry.oneIn == ItemCatalog.rarity(of: entry.itemID).flatMap { oneIn[$0] }, "\(entry.itemID.rawValue)")
        }
        for table in [GearDropTable.builtIn, .builtInWithIngredients] {
            #expect(rules.itemIDs.isDisjoint(with: table.entries.map(\.itemID)))
        }
    }

    @Test("A session finds only the gear of a skill it earned XP in, and only a swim finds the goggles")
    func foundIn() {
        func found(_ base: [Skill: Double], _ activity: ActivityType?) -> Set<ItemID> {
            Set(GearDropTable.builtInSkillGear.found(inSessionEarning: base, activity: activity).entries.map(\.itemID))
        }
        let prayer = Set(rules.pieces.filter { $0.skill == .prayer }.map(\.itemID))
        let endurance = Set(rules.pieces.filter { $0.skill == .endurance }.map(\.itemID))
        #expect(prayer.count == 11 && endurance.count == 11)
        #expect(found([.prayer: 60], nil) == prayer)
        #expect(found([.endurance: 900, .quads: 300], .running) == endurance.subtracting(["night_divers_goggles"]))
        #expect(found([.endurance: 900], .swimming) == endurance)
        #expect(found([.chest: 1_250], nil).isEmpty)
        #expect(found([.prayer: 0], nil).isEmpty)
        #expect(found([.conditioning: 400], .running).isEmpty && found([.flexibility: 400], .yoga).isEmpty)
    }
}
