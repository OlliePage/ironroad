import Foundation
import Testing

@testable import IronroadCore

@Suite("What worn gear adds in a fight besides defence")
struct WornFightBonusesTests {
    private static func levels(_ level: Int, _ others: [Skill: Int] = [:]) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) }).merging(others) { $1 }
    }
    private static func bare(_ levels: [Skill: Int]) -> CombatStatistics {
        CombatStatistics.project(levelsBySkill: levels, weapon: "iron_maul")
    }
    private static func dressed(_ levels: [Skill: Int], _ worn: [ItemID]) -> CombatStatistics {
        WornFightBonuses.applied(to: bare(levels), worn: worn, levelsBySkill: levels)
    }

    @Test("Every piece named is one that can be worn, and the capes are all here")
    func realPieces() throws {
        for id in WornFightBonuses.table.keys {
            let item = try #require(ItemCatalog.item(id), "\(id.rawValue)")
            #expect(item.slot != nil && item.slot != .weapon, "\(id.rawValue)")
            #expect(WornFightBonuses.fact(id) != nil, "\(id.rawValue)")
        }
        #expect(SkillCapes.itemIDs.isSubset(of: Set(WornFightBonuses.table.keys)))
        #expect(WornFightBonuses.fact("leather_hood") == nil)
    }

    @Test("Chi and Stamina add up over what is worn, a piece worn twice counts once, and nothing else moves")
    func addsUp() {
        let levels = Self.levels(50), bare = Self.bare(levels)
        let robed = Self.dressed(levels, ["still_hour_cowl", "still_hour_robe", "still_hour_robe", "tidewalker_coat", "leather_hood"])
        #expect(robed.chi == bare.chi + 5 && robed.stamina == bare.stamina + 1)
        #expect(robed.maxHit == bare.maxHit && robed.maxHitByAttack == bare.maxHitByAttack && robed.escape == bare.escape)
        #expect(robed.defence == bare.defence && robed.hitPoints == bare.hitPoints && robed.prayer == bare.prayer)
        #expect(Self.dressed(levels, []) == bare && Self.dressed(levels, ["leather_hood"]) == bare)
    }

    @Test("A cape counts while its skill stands at 99 today, and is only a cape once the skill has faded")
    func capes() throws {
        let standing = Self.levels(60, [.chest: 99]), faded = Self.levels(60, [.chest: 98])
        let bare = Self.bare(standing), caped = Self.dressed(standing, ["cape_of_the_iron_bar"])
        #expect(caped.maxHit == bare.maxHit + 3)
        let before = try #require(bare.maxHitByAttack), after = try #require(caped.maxHitByAttack)
        #expect(after == before.map { $0 + 3 })
        #expect(caped.highestLifting == bare.highestLifting, "a cape opens no prayer")
        #expect(Self.dressed(faded, ["cape_of_the_iron_bar"]) == Self.bare(faded))
        #expect(Self.dressed(Self.levels(99), Array(SkillCapes.itemIDs)).stamina == Self.bare(Self.levels(99)).stamina + 2)
    }

    /// The level that opens Flee is asked of the legs alone.
    @Test("Boots raise the chance to flee, and never teach anybody to")
    func escape() {
        let rules = CombatRules.default
        let studs: [ItemID] = ["fellrunners_studs"]
        let able = Self.levels(1, [.endurance: rules.fleeUnlockEnduranceLevel])
        let unable = Self.levels(1, [.endurance: rules.fleeUnlockEnduranceLevel - 1])
        #expect(Self.dressed(able, studs).escape > Self.bare(able).escape)
        #expect(Self.dressed(unable, studs) == Self.bare(unable))
    }

    @Test("Each line passes the copy rules, and a cape's says when it counts")
    func copy() {
        #expect(WornFightBonuses.fact("abbey_robe") == "+2 Chi")
        #expect(WornFightBonuses.fact("fellrunners_studs") == "+5% chance to flee")
        #expect(WornFightBonuses.fact("cape_of_the_iron_bar") == "You hit as if 3 levels stronger while Chest stands at level 99")
        #expect(WornFightBonuses.fact("cape_of_the_long_road") == "+2 Stamina while Endurance stands at level 99")
        for line in WornFightBonuses.table.keys.compactMap(WornFightBonuses.fact) {
            #expect(DisplayCopyPolicy.violations(in: line, tier: .instruction) == [], "\(line)")
            #expect(FightSurfaceStyle.violations(lockLabel: line) == [], "\(line)")
        }
    }
}
