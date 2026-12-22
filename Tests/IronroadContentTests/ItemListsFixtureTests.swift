import Foundation
import IronroadCore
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
