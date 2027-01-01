import Foundation
import Testing

@testable import IronroadCore

@Suite("Item log: grouping, counts and new-entry detection")
struct ItemLogTests {

    // MARK: - Catalogue shape

    @Test("Every catalogue slot resolves to a real item or a real skill pet, and coins is absent")
    func catalogueShape() {
        for slot in ItemLogCatalogue.all {
            if let itemID = slot.itemID {
                #expect(ItemCatalog.item(itemID) != nil, "\(slot.id) has no catalogue item")
                #expect(slot.petSkill == nil)
            } else {
                #expect(slot.petSkill != nil, "\(slot.id) has neither an item nor a pet")
            }
        }
        // `coins` is rolled by every fight but never actually delivered
        // (`DropRoll`, 24 Sep decision) — an unobtainable, retired catalogue
        // row the log must not show as a phantom item nobody can ever tick.
        #expect(!ItemLogCatalogue.all.contains { $0.itemID == ItemCatalog.coins })
    }

    @Test("Every skill has exactly one pet slot, and no id is duplicated")
    func petSlotsCoverEverySkill() {
        let petSkills = ItemLogCatalogue.all.compactMap(\.petSkill)
        #expect(Set(petSkills).count == Skill.allCases.count)
        #expect(petSkills.count == Skill.allCases.count)

        let ids = ItemLogCatalogue.all.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    // MARK: - Payload: grouping and totals

    @Test("A rival keepsake appears in Visitors on its first win and cannot be worn, staked or sold",
          arguments: RookKeepsake.allCases)
    func rivalKeepsake(_ keepsake: RookKeepsake) throws {
        let item = try #require(ItemCatalog.item(keepsake.itemID))
        #expect(item.kind == .cosmetic && item.slot == nil)
        #expect(!item.soldInShop && KineticsPrices.sell(item.id) == nil)
        #expect(ShopStock.sale(of: item.id, from: .init(held: 1)) == .failure(.keepsake))
        let without = ItemLogBook.payload(counts: [:])
        #expect(!without.groups.flatMap(\.entries).contains { $0.id == keepsake.rawValue })
        let with = ItemLogBook.payload(counts: [keepsake.rawValue: 1])
        let visitors = try #require(with.groups.first { $0.group == .visitors })
        let found = try #require(visitors.entries.first { $0.id == keepsake.rawValue })
        #expect(found.obtained && found.assetName == item.assetName && found.name == item.name)
        #expect(with.obtainedCount == 1 && with.totalCount == without.totalCount + 1)
    }

    @Test("An item obtained zero times is not obtained; any positive count is obtained once toward the total")
    func obtainedIsBooleanRegardlessOfCount() {
        let payload = ItemLogBook.payload(counts: ["moor_cudgel": 3, "rusted_dirk": 0])
        let group = payload.groups.first { $0.group == .monsters }!
        let cudgel = group.entries.first { $0.id == "moor_cudgel" }!
        let dirk = group.entries.first { $0.id == "rusted_dirk" }!

        #expect(cudgel.obtained)
        #expect(cudgel.timesFound == 3)
        #expect(!dirk.obtained)
        #expect(dirk.timesFound == 0)
    }

    @Test("An item obtained twice still counts once toward the group and overall obtained totals")
    func repeatDropCountsOnceTowardTotals() {
        let payload = ItemLogBook.payload(counts: ["moor_cudgel": 2])
        let group = payload.groups.first { $0.group == .monsters }!
        let cudgelEntry = group.entries.first { $0.id == "moor_cudgel" }!

        #expect(cudgelEntry.timesFound == 2)
        // Obtained count must not double-count a repeat drop.
        let otherMonsterItems = group.entries.filter { $0.id != "moor_cudgel" }
        #expect(otherMonsterItems.allSatisfy { !$0.obtained })
        #expect(group.obtainedCount == 1)
        #expect(payload.obtainedCount == 1)
    }

    @Test("Group totals equal the catalogue's own per-group count of the slots that can still be filled")
    func groupTotalsMatchCatalogue() {
        let payload = ItemLogBook.payload(counts: [:])
        let obtainable = ItemLogCatalogue.all.filter { !$0.hiddenUntilFound }
        for group in payload.groups {
            let expectedTotal = obtainable.filter { $0.group == group.group }.count
            #expect(group.totalCount == expectedTotal)
            #expect(group.entries.count == expectedTotal)
            #expect(group.obtainedCount == 0)
        }
        #expect(payload.totalCount == obtainable.count)
        #expect(payload.obtainedCount == 0)
    }

    /// Nothing drops the Preservation Potion any more, and the ingredients
    /// drop, and mix, only while mixing is switched on.
    @Test("A Preservation Potion, or anything of mixing's while it is off, is listed only for a player who has had one",
          arguments: ["preservation_potion", "whey_shake", "whey_lump", "creatine_salts",
                      "creatine_shake", "fortified_whey_shake", "fortified_creatine_shake"])
    func hiddenItemIsListedOnlyOnceFound(_ id: String) throws {
        let without = ItemLogBook.payload(counts: [id: 0])
        #expect(!without.groups.flatMap(\.entries).contains { $0.id == id })

        let with = ItemLogBook.payload(counts: [id: 2])
        let workouts = try #require(with.groups.first { $0.group == .workouts })
        let found = try #require(workouts.entries.first { $0.id == id })
        #expect(found.obtained)
        #expect(found.timesFound == 2)
        #expect(workouts.obtainedCount == 1)
        // The rest of the log is the same either way.
        #expect(with.totalCount == without.totalCount + 1)
        #expect(workouts.entries.filter { $0.id != id }
            == without.groups.first { $0.group == .workouts }?.entries)
    }

    @Test("While mixing is on, everything it takes or makes has an open place, and nothing else changes")
    func mixingOpensItsPlaces() throws {
        func workouts(_ on: Bool, _ counts: [String: Int] = [:]) throws -> ItemLogGroupPayload {
            try #require(ItemLogBook.payload(counts: counts, mixingAvailable: on).groups.first { $0.group == .workouts })
        }
        let off = try workouts(false), on = try workouts(true)
        let opened = on.entries.filter { !off.entries.contains($0) }
        #expect(Set(opened.map(\.id)) == ["whey_shake", "whey_lump", "creatine_salts",
                                          "creatine_shake", "fortified_whey_shake", "fortified_creatine_shake"])
        #expect(opened.allSatisfy { !$0.obtained })
        #expect(on.totalCount == off.totalCount + 6)
        #expect(on.entries.filter { !opened.contains($0) } == off.entries)
        #expect(ItemLogBook.payload(counts: [:], mixingAvailable: true).totalCount
            == ItemLogBook.payload(counts: [:]).totalCount + 6)
        // One made shake fills its own place and no other.
        #expect(try workouts(true, ["creatine_shake": 1]).entries.filter(\.obtained).map(\.id) == ["creatine_shake"])
    }

    @Test("Everything a workout, a fight or a gathering leaves, and each cape, has a place in the log")
    func everyDropHasASlot() {
        var drops: [ItemID] = GearDropTable.builtInWithIngredients.entries.map(\.itemID)
        drops += GearDropTable.builtInSkillGear.entries.map(\.itemID)
        drops += SessionDropTable.default.entries.compactMap(\.itemID)
        drops += SpeciesRegistry.all.flatMap(\.drops.entries).map(\.itemID)
        drops += GatherTables.all.values.flatMap(\.entries).map(\.itemID)
        drops += Array(WildFinds.itemIDs)
        drops += Array(SkillCapes.itemIDs)
        for id in drops {
            #expect(ItemLogCatalogue.slot(withID: id.rawValue) != nil, "\(id.rawValue)")
        }
    }

    @Test("Every one of the five OSRS-style groups is present, even fully empty")
    func everyGroupIsPresent() {
        let payload = ItemLogBook.payload(counts: [:])
        #expect(Set(payload.groups.map(\.group)) == Set(ItemLogGroup.allCases))
    }

    @Test("A pet is obtained from a positive count exactly like an item, keyed by its synthetic slot id")
    func petsUseTheSameCountingRule() {
        let petID = ItemLogCatalogue.all.first { $0.petSkill == .chest }!.id
        let payload = ItemLogBook.payload(counts: [petID: 1])
        let petsGroup = payload.groups.first { $0.group == .pets }!
        let chestPet = petsGroup.entries.first { $0.id == petID }!
        #expect(chestPet.obtained)
        #expect(petsGroup.obtainedCount == 1)
        #expect(petsGroup.totalCount == Skill.allCases.count)
    }

    @Test("An id the catalogue does not recognise is ignored rather than crashing the count")
    func unknownIDIsIgnored() {
        let payload = ItemLogBook.payload(counts: ["not_a_real_item": 5])
        #expect(payload.obtainedCount == 0)
    }

    @Test("Encodes and decodes through the API's JSON coding unchanged")
    func payloadRoundTrips() throws {
        let payload = ItemLogBook.payload(counts: ["moor_cudgel": 4, "lamp_lesser": 1])
        let decoded = try APIJSONCoding.decode(ItemLogPayload.self, from: APIJSONCoding.encode(payload))
        #expect(decoded == payload)
    }

    // MARK: - New-entry detection

    @Test("An item is a new entry only when it was never found before this grant")
    func newEntryDetection() {
        #expect(ItemLogBook.isNewEntry("moor_cudgel", before: [:]))
        #expect(ItemLogBook.isNewEntry("moor_cudgel", before: ["moor_cudgel": 0]))
        #expect(!ItemLogBook.isNewEntry("moor_cudgel", before: ["moor_cudgel": 1]))
        #expect(!ItemLogBook.isNewEntry("moor_cudgel", before: ["moor_cudgel": 5]))
    }

    @Test("Newly-entered items from a workout's drop are exactly those never found before, in drop order")
    func newEntriesFromAGrant() {
        let granted = [
            ItemStack(itemID: "moor_cudgel", quantity: 1),
            ItemStack(itemID: "lamp_lesser", quantity: 1),
            ItemStack(itemID: "bread", quantity: 2)
        ]
        let before: [String: Int] = ["moor_cudgel": 3, "bread": 0]
        let newEntries = ItemLogBook.newEntries(in: granted, before: before)
        #expect(newEntries == ["lamp_lesser", "bread"])
    }

    @Test("A grant of only already-owned items produces no new entries")
    func noNewEntriesWhenAllAlreadyOwned() {
        let granted = [ItemStack(itemID: "moor_cudgel", quantity: 1)]
        #expect(ItemLogBook.newEntries(in: granted, before: ["moor_cudgel": 9]).isEmpty)
    }
    @Test("Open responses retain authoritative first-find IDs while legacy responses mean unknown")
    func firstFindWireCompatibility() throws {
        let legacy = Data(#"{"workoutID":"w1","items":[],"opened":true,"duplicate":false}"#.utf8)
        #expect(try APIJSONCoding.decode(OpenDropsResponse.self, from: legacy).newItemIDs == nil)
        let response = OpenDropsResponse(workoutID: "w1", items: [.init(itemID: "lamp_lesser", quantity: 1)],
                                         opened: true, duplicate: false, newItemIDs: ["lamp_lesser"])
        let roundTrip = try APIJSONCoding.decode(OpenDropsResponse.self, from: APIJSONCoding.encode(response))
        #expect(roundTrip == response)
    }

}
