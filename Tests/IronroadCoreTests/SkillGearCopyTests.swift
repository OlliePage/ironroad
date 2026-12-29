import Foundation
import Testing

@testable import IronroadCore

@Suite("What the app says about Prayer and Endurance gear")
struct SkillGearCopyTests {
    @Test("A piece's facts are its boost, what its outfit comes to, defence, what else it adds in a fight, level and slot")
    func facts() throws {
        let robe = try #require(ItemCatalog.item("abbey_robe"))
        #expect(EquipmentBoostSummary.facts(robe, liftingXPMultiplier: nil, skillGear: .live) == [
            "+5% Prayer XP", "+18% with all five Abbey pieces on", "+\(robe.defence) defence", "+2 Chi",
            "Requires Prayer level 10 to equip", "Breaks after 20 sessions that it adds XP to", "Body slot"
        ])
        let goggles = try #require(ItemCatalog.item("night_divers_goggles"))
        #expect(EquipmentBoostSummary.facts(goggles, liftingXPMultiplier: nil, skillGear: .live).first == "+10% Endurance XP from swimming")
        // A server that does not count it sells no false promise.
        #expect(!EquipmentBoostSummary.facts(robe, liftingXPMultiplier: nil).contains { $0.contains("XP") })
        let hood = try #require(ItemCatalog.item("leather_hood"))
        #expect(!EquipmentBoostSummary.facts(hood, liftingXPMultiplier: nil, skillGear: .live).contains { $0.contains("XP") })
    }

    @Test("An opened chest says what a piece adds and asks for")
    func chestLine() {
        #expect(EquipmentBoostSummary.chestLine("tidewalker_coat")
            == "Tidewalker Coat: +12% Endurance XP. Requires Endurance level 60 to equip.")
        #expect(EquipmentBoostSummary.chestLine("rope_sandals") == "Rope Sandals: +1% Prayer XP.")
        #expect(EquipmentBoostSummary.chestLine("night_divers_goggles")
            == "Night-Diver's Goggles: +10% Endurance XP from swimming. Requires Endurance level 40 to equip.")
    }

    @Test("What is worn has a row for each skill it raises, after the lifting outfit's")
    func rows() {
        let boosts: [SkillGearBoost] = [.init(skill: .prayer, activity: nil, multiplier: 1.182),
                                        .init(skill: .endurance, activity: .swimming, multiplier: 1.1)]
        let rows = EquipmentBoostSummary.rows(equippedItems: [], liftingXPMultiplier: 1.5, skillGear: boosts)
        #expect(rows.map(\.text) == ["Lifting outfit +50% XP on every lift", "Prayer gear +18% XP", "Endurance gear +10% XP from swimming"])
        #expect(rows.map(\.skill) == [nil, .prayer, .endurance])
        #expect(EquipmentBoostSummary.rows(equippedItems: [], skillGear: []).isEmpty)
    }

    @Test("A skill's own page shows its own gear and no other skill's")
    func activeEffects() {
        let boosts: [SkillGearBoost] = [.init(skill: .prayer, activity: nil, multiplier: 1.182),
                                        .init(skill: .endurance, activity: nil, multiplier: 1.12),
                                        .init(skill: .endurance, activity: .swimming, multiplier: 1.1)]
        func effects(_ skill: Skill) -> [SkillActiveEffectPayload] {
            EquipmentCatalog.activeEffects(for: skill, equippedItemIDs: [], liftingXPMultiplier: 1.5, skillGear: boosts)
        }
        #expect(effects(.prayer).map(\.detail) == ["+18% Prayer XP"] && effects(.prayer).map(\.title) == ["Prayer gear"])
        #expect(effects(.endurance).map(\.detail) == ["+12% Endurance XP", "+10% Endurance XP from swimming"])
        #expect(Set(effects(.endurance).map(\.id)).count == 2)
        #expect(effects(.chest).map(\.title) == ["Lifting outfit"])
        #expect(effects(.flexibility).isEmpty)
    }

    @Test("The guide gives every outfit's level and boost as the rules set them")
    func guide() {
        let text = SkillGearCopy.guide().joined(separator: "\n")
        for line in ["Abbey · Prayer · from level 1: +18% with all five Abbey pieces on",
                     "Still-Hour · Prayer · from level 45: +57% with all five Still-Hour pieces on",
                     "Fellrunner · Endurance · from level 10: +21% with all five Fellrunner pieces on",
                     "Tidewalker · Endurance · from level 50: +60% with all five Tidewalker pieces on",
                     "Book of the Dead: +15% Prayer XP", "Night-Diver's Goggles: +10% Endurance XP from swimming"] {
            #expect(text.contains(line), "\(line)")
        }
        #expect(!text.localizedCaseInsensitiveContains("fight"), "a lost one takes this gear too, and fights are closed")
    }
}
