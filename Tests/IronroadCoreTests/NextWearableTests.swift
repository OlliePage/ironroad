import Foundation
import Testing

@testable import IronroadCore

@Suite("Next wearable")
struct NextWearableTests {
    private static func hood(_ id: ItemID, _ skill: Skill, _ level: Int) -> ItemDefinition {
        ItemDefinition(id: id, name: id.rawValue, kind: .armour, slot: .head,
                       requirement: EquipRequirement(skill: skill, level: level), defence: 1,
                       sellPrice: 1, assetName: "Item_\(id.rawValue)")
    }

    /// Two hoods share level 20, and no source that pays today names the
    /// sealed one. The last asks for no level at all.
    private static let catalogue: [ItemDefinition] = [
        hood("plain_hood", .chest, 1), hood("master_hood", .chest, 99), hood("sealed_hood", .chest, 10),
        hood("twin_hood_b", .chest, 20), hood("twin_hood_a", .chest, 20), hood("back_hood", .back, 15),
        ItemDefinition(id: "free_hood", name: "free_hood", kind: .cosmetic, slot: .head, sellPrice: 1,
                       assetName: "Item_free_hood")
    ]

    private static func next(_ skill: Skill, _ peakLevel: Int) -> NextWearable? {
        NextWearable.lookup(skill: skill, peakLevel: peakLevel, catalogue: catalogue,
                            obtainable: Set(catalogue.map(\.id)).subtracting(["sealed_hood"]))
    }

    // MARK: - The rule

    @Test("A requirement is next until the best-ever level reaches it, and then the one above is")
    func belowAtAndAbove() {
        for peak in [1, 2, 19] { #expect(Self.next(.chest, peak)?.level == 20, "best \(peak)") }
        for peak in [20, 21, 98] { #expect(Self.next(.chest, peak)?.level == 99, "best \(peak)") }
        #expect(Self.next(.chest, 99) == nil)
    }

    @Test("Every piece at that level is named, in catalogue order")
    func severalAtOneLevel() {
        #expect(Self.next(.chest, 1)?.items.map(\.id) == ["twin_hood_b", "twin_hood_a"])
        #expect(Self.next(.chest, 20)?.items.map(\.id) == ["master_hood"])
    }

    @Test("Gear nobody can come by is passed over, even when it is all that is left")
    func unobtainableGear() {
        #expect(Self.next(.chest, 9)?.items.map(\.id) == ["twin_hood_b", "twin_hood_a"])
        #expect(NextWearable.lookup(skill: .chest, peakLevel: 1, catalogue: Self.catalogue,
                                    obtainable: ["plain_hood"]) == nil)
    }

    @Test("A skill no gear asks for has nothing next, at any level")
    func skillWithNoGear() {
        for peak in [1, 50, 99] { #expect(Self.next(.core, peak) == nil, "best \(peak)") }
    }

    // MARK: - The catalogue as it ships

    /// The items of 22 December 2026, from the frozen copies: a row added
    /// since needs no line here, because `shippedRequirements` judges it.
    private static func shippedItems() throws -> [ItemDefinition] {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("IronroadContentTests/Fixtures")
        let ids = try Set(["item-catalog-2026-10-14.json", "item-catalog-2026-12-22.json"].flatMap { name in
            try JSONDecoder().decode([ItemDefinition].self, from: Data(contentsOf: fixtures.appendingPathComponent(name)))
        }.map(\.id))
        return ItemCatalog.all.filter { ids.contains($0.id) }
    }

    /// The Pitch Torch (Triceps 5), the Chain Hauberk (Endurance 25) and the
    /// Ash King's Brand (Calves 60) come sooner, and so does everything above
    /// level one that asks for Chest, Back, Biceps, Quads, Hamstrings, Glutes
    /// or Flexibility. Only monsters and the shop have them, and both are shut.
    @Test("From level one, each skill names only what a workout can drop today")
    func shippedCatalogue() throws {
        let shipped = try Self.shippedItems()
        let expected: [Skill: (level: Int, item: ItemID)] = [
            .shoulders: (5, "wood_axe"), .triceps: (30, "braemar_hammer"), .forearms: (5, "stack_pin_dirk"),
            .calves: (70, "fellrunners_spear"), .endurance: (55, "plate_cuirass")
        ]
        for skill in Skill.allCases {
            let next = NextWearable.lookup(skill: skill, peakLevel: 1, catalogue: shipped,
                                           obtainable: NextWearable.obtainable)
            #expect(next?.level == expected[skill]?.level, "\(skill.rawValue)")
            #expect(next?.items.map(\.id) == expected[skill].map { [$0.item] }, "\(skill.rawValue)")
        }
        #expect(NextWearable.lookup(skill: .forearms, peakLevel: 5, catalogue: shipped,
                                    obtainable: NextWearable.obtainable)?.items.map(\.id) == ["plate_flail"])
    }

    @Test("Each real requirement is next just below its level, and never at it or above it")
    func shippedRequirements() throws {
        let gated = ItemCatalog.all.filter {
            NextWearable.obtainable.contains($0.id) && ($0.requirement?.level ?? LevelCurve.minimumLevel) > LevelCurve.minimumLevel
        }
        #expect(!gated.isEmpty)
        for item in gated {
            let requirement = try #require(item.requirement)
            let below = NextWearable.lookup(skill: requirement.skill, peakLevel: requirement.level - 1)
            #expect(below?.level == requirement.level && below?.items.contains(item) == true, "\(item.id.rawValue)")
            for reached in [requirement.level, requirement.level + 1] {
                let next = NextWearable.lookup(skill: requirement.skill, peakLevel: reached)
                #expect(next?.items.contains(item) != true, "\(item.id.rawValue) at best \(reached)")
            }
        }
    }

    @Test("At level 99 nothing is left in any skill")
    func maximumLevel() {
        for skill in Skill.allCases {
            #expect(NextWearable.lookup(skill: skill, peakLevel: LevelCurve.maximumLevel) == nil, "\(skill.rawValue)")
        }
    }

    /// `ItemLogCatalogue` files every item by where it comes from, so it is
    /// the check that this list misses no source and lets no monster's gear in.
    @Test("The sources that pay today agree with where the item log files each piece")
    func sourcesAgreeWithTheItemLog() {
        let monsters = Set(ItemLogCatalogue.all.filter { $0.group == .monsters }.compactMap(\.itemID))
        // The three pilot pieces a monster also carries; the log files a
        // piece with two sources once, under Monsters.
        #expect(NextWearable.obtainable.intersection(monsters) == ["wood_axe", "leather_hood", "plate_cuirass"])
        // Everything filed elsewhere, visitors' and diaries' awards included,
        // is either listed or asks for no level. What the log hides until it
        // is found is left out: a retired piece keeps its level, and no
        // source pays it any more.
        let elsewhere = ItemLogCatalogue.all.filter { $0.group != .monsters && !$0.hiddenUntilFound }.compactMap(\.itemID)
        let missed = elsewhere.filter { ItemCatalog.item($0)?.requirement != nil && !NextWearable.obtainable.contains($0) }
        #expect(missed.isEmpty, "\(missed.map(\.rawValue)) asks for a level but is not listed as obtainable")
    }

    @Test("After decay the best-ever level decides, so gear already earned is not put back ahead")
    func decay() {
        // The best level is exactly the twin hoods'; decay has since taken seven.
        let best = Double(LevelCurve.xp(forLevel: 20)), today = Double(LevelCurve.xp(forLevel: 13))
        let totals = SkillTotals(skill: .chest, earned: best, granted: 0, decayed: best - today)
        #expect(totals.level == 13 && totals.peakLevel == 20)
        #expect(Self.next(.chest, totals.peakLevel)?.items.map(\.id) == ["master_hood"])
        // Judged on today's level, the hoods would be offered all over again.
        #expect(Self.next(.chest, totals.level)?.items.map(\.id) == ["twin_hood_b", "twin_hood_a"])
    }
}
