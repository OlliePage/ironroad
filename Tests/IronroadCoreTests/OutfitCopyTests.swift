import Foundation
import Testing
@testable import IronroadCore

@Suite("What the app says about lifting outfits")
struct OutfitCopyTests {
    @Test("Each grade's piece shows its own share of the boost", arguments: [
        ("leather_hood", "+8% XP from every lift"), ("strongmans_harness", "+20% XP from every lift"),
        ("plate_greaves", "+35% XP from every lift"), ("blackiron_sabatons", "+48% XP from every lift")
    ])
    func piece(id: String, text: String) throws {
        let multiplier = try #require(OutfitLadder.live.multiplier(for: ItemID(rawValue: id)))
        #expect(OutfitCopy.piece(multiplier) == text)
    }

    @Test("Other kit is not an outfit piece")
    func otherKit() {
        #expect(OutfitLadder.live.multiplier(for: "iron_maul") == nil)
        #expect(OutfitLadder.live.multiplier(for: "wayfarer_shield") == nil)
    }

    @Test("Worn pieces multiply together, so a full outfit shows more than its pieces added up", arguments: [
        (OutfitGrade.early, "Lifting outfit +50% XP on every lift"), (.end, "Lifting outfit +600% XP on every lift")
    ])
    func worn(grade: OutfitGrade, text: String) throws {
        let ladder = OutfitLadder.live
        let on = Dictionary(uniqueKeysWithValues: zip(OutfitLadder.slots, ladder.pieces(in: grade).map(\.id)))
        #expect(OutfitCopy.worn(ladder.wornPieces(on, levelsBySkill: [.back: 99]).liftingXPMultiplier) == text)
        #expect(ladder.wornPieces([:], levelsBySkill: [.back: 99]).liftingXPMultiplier == 1)
    }

    @Test("A piece's facts are its boost, defence, level, how long it lasts and its slot")
    func facts() throws {
        let greaves = try #require(ItemCatalog.item("plate_greaves"))
        #expect(EquipmentBoostSummary.facts(greaves, liftingXPMultiplier: OutfitLadder.live.multiplier(for: greaves.id)) == [
            "+35% XP from every lift", "+\(greaves.defence) defence", "Requires any lifting skill at level 60 to equip",
            "Breaks after 20 sessions that it adds XP to", "Legs slot"
        ])
        // Everybody is level 1, so saying so helps nobody.
        let hood = try #require(ItemCatalog.item("leather_hood"))
        #expect(EquipmentBoostSummary.facts(hood, liftingXPMultiplier: nil) == ["+\(hood.defence) defence", "Head slot"])
    }

    @Test("A weapon's facts list its moves and the skill it asks for")
    func weaponFacts() throws {
        let axe = try #require(ItemCatalog.item("wood_axe"))
        let facts = EquipmentBoostSummary.facts(axe, liftingXPMultiplier: OutfitLadder.live.multiplier(for: axe.id))
        #expect(facts.contains("Chop: 9 power"))
        #expect(facts.contains("Cleave: 11 power"))
        #expect(facts.contains("Breaks after 40 fights"))
        #expect(facts.last == "Weapon slot")
        #expect(!facts.contains { $0.contains("XP") })
        let maul = try #require(ItemCatalog.all.first { $0.requirement?.skill != nil && ($0.requirement?.level ?? 1) > 1 })
        let requirement = try #require(maul.requirement)
        #expect(EquipmentBoostSummary.facts(maul, liftingXPMultiplier: nil)
            .contains("Requires \(try #require(requirement.skill).displayName) level \(requirement.level) to equip"))
    }

    @Test("The guide gives every outfit's level and boost as the rules set them")
    func guide() {
        let text = OutfitCopy.guide().joined(separator: "\n")
        for line in ["Leather · from level 1: +8% a piece, +50% for all five", "Ironbound · from level 20: +20% a piece, +150% for all five",
                     "Plate · from level 50: +35% a piece, +350% for all five", "Blackiron · from level 75: +48% a piece, +600% for all five"] {
            #expect(text.contains(line))
        }
        // Lifting without one pays far less than it did; the guide must say so.
        #expect(text.contains("without an outfit"))
        // Fights are closed, and a lost one does take outfits: no promise about either.
        #expect(!text.localizedCaseInsensitiveContains("fight"))
    }

    @Test("The iPad's table of outfits says what the guide's own lines say")
    func guideRows() {
        let rows = OutfitCopy.guideRows()
        #expect(rows.map(\.grade) == OutfitGrade.allCases)
        #expect(rows.first?.opensAt == "from level 1")
        #expect(rows.first?.piece == "+8% a piece")
        #expect(rows.first?.allFive == "+50% for all five")
        let text = OutfitCopy.guide().joined(separator: "\n")
        for row in rows {
            #expect(text.contains("\(row.grade.displayName) · \(row.opensAt): \(row.piece), \(row.allFive)"))
        }
    }

    @Test("The copy checks read every outfit line")
    func registered() {
        let shown = Set(DisplayCopyRegistry.allDisplayStrings().map(\.text))
        for line in OutfitCopy.guide() + ["+8% XP from every lift", "Lifting outfit +50% XP on every lift", "+50% Chest XP from every lift"] {
            #expect(shown.contains(line), "\(line)")
        }
    }
}
