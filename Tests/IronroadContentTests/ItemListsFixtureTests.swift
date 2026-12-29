import Foundation
@testable import IronroadCore
import Testing

/// Four lists moved from Swift into the `item` table on 22 December 2026:
/// the skills a weapon hits with, an item's place in the item log, what
/// examining it says, and which drops get the small celebration. This proves
/// the move changed nothing about the items of that day. An item added since
/// needs no line here.
@Suite("Item lists match their frozen copies")
struct ItemListsFixtureTests {
    private struct Frozen: Decodable {
        let damageSkills: [String: [Skill]]
        let itemLog: [String: [String]]
        let hiddenUntilFound: Set<String>
        let descriptions: [String: String]
        let commonDrops: Set<String>

        static func load() throws -> Frozen {
            let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("Fixtures/item-lists-2026-12-22.json")
            return try JSONDecoder().decode(Frozen.self, from: Data(contentsOf: url))
        }
    }

    @Test("Every weapon still hits with the same lifting skills")
    func damageSkills() throws {
        let frozen = try Frozen.load()
        #expect(!frozen.damageSkills.isEmpty)
        for (id, skills) in frozen.damageSkills {
            #expect(DamageSkills.byWeapon[ItemID(rawValue: id)] == skills, "\(id)")
        }
    }

    @Test("Every authored description still reads word for word")
    func descriptions() throws {
        let frozen = try Frozen.load()
        #expect(!frozen.descriptions.isEmpty)
        for (id, text) in frozen.descriptions {
            #expect(ItemExamine.text(for: ItemID(rawValue: id)) == text, "\(id)")
        }
    }

    /// Written in the September Armoury draft, and adopted word for word on
    /// 22 December 2026.
    @Test("The four Armoury weapons read as their approved descriptions, and an item with none keeps the plain line")
    func approvedDescriptions() {
        #expect(ItemExamine.text(for: "stack_pin_dirk")
            == "A long pin that once held a stack of iron weights. Sharpened, it holds a point just as well.")
        #expect(ItemExamine.text(for: "plate_flail")
            == "Two iron plates on a chain. They toll like a cracked bell as they come round.")
        #expect(ItemExamine.text(for: "braemar_hammer")
            == "An iron ball on a willow cane, thrown for distance at the gatherings. The fell folk have always thrown it at other things too.")
        #expect(ItemExamine.text(for: "fellrunners_spear")
            == "Light enough to carry up the fell, sharp enough to meet what waits at the top.")
        #expect(ItemExamine.text(for: "coins") == "Stored in your inventory.")
        #expect(ItemExamine.text(for: "no_such_item") == "Stored in your inventory.")
    }

    @Test("Every item says something of its own, but for coins and the fragments")
    func everyItemHasWords() {
        // Coins left the game. What a fragment is for is still Ollie's to decide.
        let waiting: Set<ItemID> = ["coins", "fragment_iron_frame", "fragment_ash_icons", "fragment_moor_palette"]
        let without = Set(ItemCatalog.all.map(\.id).filter { ItemCatalog.details(of: $0)?.examine == nil })
        #expect(without == waiting)
        #expect(ItemExamine.text(for: "ironbound_barbell") == "A plate-loaded weapon wrapped for one more heavy lift.")
        // No shake holds decay back, so the draft's second sentence stays out.
        #expect(ItemExamine.text(for: "whey_shake") == "Shaken until smooth.")
    }

    @Test("Every rarity recorded by 22 December 2026 is filled in, so a drop that had a small celebration keeps it")
    func rarities() throws {
        let recorded: [ItemID: ItemRarity] = [
            "fragment_iron_frame": .common, "fragment_ash_icons": .common, "fragment_moor_palette": .common,
            "lamp_lesser": .common, "stack_pin_dirk": .common, "whey_shake": .common, "whey_lump": .common,
            "plate_flail": .uncommon, "creatine_shake": .uncommon, "creatine_salts": .uncommon,
            "braemar_hammer": .rare, "fellrunners_spear": .epic
        ]
        for (id, rarity) in recorded {
            #expect(ItemCatalog.rarity(of: id) == rarity, "\(id.rawValue)")
        }
        for id in try Frozen.load().commonDrops {
            #expect(ItemCatalog.rarity(of: ItemID(rawValue: id)) == .common, "\(id)")
        }
        // Common in the approved Armoury catalogue, and recorded on 29 December.
        #expect(ItemCatalog.rarity(of: "leather_palm_guards") == .common)
        #expect(ItemCatalog.rarity(of: "coins") == nil)
        #expect(ItemCatalog.rarity(of: "no_such_item") == nil)
    }

    @Test("The same finds give the same item log, byte for byte")
    func itemLog() throws {
        let frozen = try Frozen.load()
        let items = frozen.itemLog.values.flatMap { $0 }
        let pets = Skill.allCases.map { "pet_\($0.rawValue)" }
        let everything = Dictionary(uniqueKeysWithValues: (items + pets).sorted().enumerated().map { ($0.element, $0.offset + 1) })
        for finds in [[:], everything, ["lamp_lesser": 2, "wood_axe": 1, "pet_chest": 1], ["preservation_potion": 3]] {
            let now = Self.leavingOutAdditions(ItemLogBook.payload(counts: finds), since: Set(items + pets))
            #expect(try APIJSONCoding.encode(now) == APIJSONCoding.encode(Self.log(frozen, finds: finds)), "\(finds)")
        }
    }

    /// The log drawn from the frozen ids alone. Names and pictures come from
    /// the catalogue: renaming an item does not move it in the log.
    private static func log(_ frozen: Frozen, finds: [String: Int]) throws -> ItemLogPayload {
        payload(try ItemLogGroup.allCases.map { group in
            guard group != .pets else {
                return (group, Skill.allCases.map { skill in
                    let found = finds["pet_\(skill.rawValue)"] ?? 0
                    return ItemLogEntryPayload(id: "pet_\(skill.rawValue)", name: "\(skill.displayName) pet",
                                               assetName: "", obtained: found > 0, timesFound: found)
                })
            }
            let ids = try #require(frozen.itemLog[group.rawValue], "\(group.rawValue)")
            return (group, try ids.compactMap { id in
                let found = finds[id] ?? 0
                guard found > 0 || !frozen.hiddenUntilFound.contains(id) else { return nil }
                let item = try #require(ItemCatalog.item(ItemID(rawValue: id)), "\(id)")
                return ItemLogEntryPayload(id: id, name: item.name, assetName: item.assetName,
                                           obtained: found > 0, timesFound: found)
            })
        })
    }

    private static func leavingOutAdditions(_ log: ItemLogPayload, since known: Set<String>) -> ItemLogPayload {
        payload(log.groups.map { group in (group.group, group.entries.filter { known.contains($0.id) }) })
    }

    private static func payload(_ groups: [(ItemLogGroup, [ItemLogEntryPayload])]) -> ItemLogPayload {
        let groups = groups.map { group, entries in
            ItemLogGroupPayload(group: group, name: group.displayName, obtainedCount: entries.count { $0.obtained },
                                totalCount: entries.count, entries: entries)
        }
        return ItemLogPayload(obtainedCount: groups.reduce(0) { $0 + $1.obtainedCount },
                              totalCount: groups.reduce(0) { $0 + $1.totalCount }, groups: groups)
    }
}
