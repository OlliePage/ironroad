import Foundation
import GRDB
import Testing

@testable import IronroadContent
@testable import IronroadCore

/// What `it-self-serve-catalogue` is for: a new weapon is rows typed in
/// DataGrip and a picture, with no Swift to remember. These rows go into a
/// scratch copy of the committed file, so they are judged beside every
/// shipped item.
@Suite("A weapon added only as rows")
struct RowsOnlyWeaponTests {
    private static let contentFile = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadContentTests
        .deletingLastPathComponent()   // tests
        .deletingLastPathComponent()   // game
        .deletingLastPathComponent()   // repository root
        .appendingPathComponent(ContentFile.defaultPath)

    private static let weapon = """
        INSERT INTO item (id, position, name, kind, slot, requirement_skill, requirement_level, sell_price,
                          sold_in_shop, asset_name, damage_skills, log_group, examine, rarity)
            SELECT 'test_sickle', MAX(position) + 10, 'Test Sickle', 'weapon', 'weapon', 'triceps', 10, 100,
                   0, 'Item_test_sickle', 'forearms|triceps', 'workouts', 'Made for one test.', 'rare' FROM item;
        INSERT INTO item_move (item_id, position, name, power, damage_type, stamina_cost)
            VALUES ('test_sickle', 1, 'Hook', 12, 'slash', 1), ('test_sickle', 2, 'Reap', 20, 'slash', 2);
        INSERT INTO gear_drop (item_id, one_in) VALUES ('test_sickle', 400);
        """

    private func document(adding sql: String) throws -> ContentDocument {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("rows-only-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: copy) }
        try FileManager.default.copyItem(at: Self.contentFile, to: copy)
        try DatabaseQueue(path: copy.path).write { try $0.execute(sql: sql) }
        let result = try ContentFile.read(at: copy)
        #expect(result.problems.isEmpty, "\(result.problems)")
        return result.document
    }

    @Test("It passes the check, is compiled in, can drop, shows in the log and can fight, and moves nothing else")
    func weaponAddedAsRows() throws {
        let typed = try document(adding: Self.weapon)
        #expect(ContentChecker.problems(in: typed).map(\.description) == [])
        let document = try BuiltInContentExport.document(fromSwiftSource: BuiltInContentExport.swiftSource(for: typed))
        #expect(document == typed)

        let details = ItemCatalog.details(items: document.items, moves: document.itemMoves)
        let sickle = try #require(details.last)
        #expect(sickle.item.name == "Test Sickle")
        #expect(sickle.examine == "Made for one test.")
        #expect(sickle.rarity == .rare)

        // One in 400 for a full-size workout.
        let table = GearDropTable(entries: document.gearDrops.map { GearDropEntry(itemID: ItemID(rawValue: $0.itemID), oneIn: $0.oneIn) })
        let rolls = table.roll(baseWorkoutXP: GearDropTable.fullSizeBaseXP, unitRolls: table.entries.map { _ in 1 / 401 })
        #expect(rolls.first { $0.itemID == sickle.item.id }?.won == true)

        let slots = ItemLogCatalogue.itemSlots(from: details)
        let slot = try #require(slots.last)
        #expect(slot.id == "test_sickle" && slot.name == "Test Sickle" && slot.assetName == "Item_test_sickle")
        #expect(slot.group == .workouts && !slot.hiddenUntilFound)

        // A fight opens on two things: the skills each attack reads, and the
        // two attacks. `SQLiteFightStoreTests.everyWeaponFights` plays it.
        let skills = DamageSkills.table(from: details)
        #expect(skills[sickle.item.id] == [.forearms, .triceps])
        #expect(sickle.item.moves.map(\.name) == ["Hook", "Reap"])

        #expect(Array(details.dropLast()) == ItemCatalog.allDetails)
        #expect(Array(slots.dropLast()) == ItemLogCatalogue.all.filter { $0.itemID != nil })
        #expect(skills.filter { $0.key != sickle.item.id } == DamageSkills.byWeapon)
    }

    private func problems(_ change: String) throws -> [String] {
        ContentChecker.problems(in: try document(adding: Self.weapon + change)).map(\.description)
    }

    @Test("Each cell that used to be a line of Swift is asked for when it is left out")
    func forgottenCells() throws {
        #expect(try problems("UPDATE item SET damage_skills = NULL WHERE id = 'test_sickle'")
            == ["item test_sickle: damage_skills is blank; a weapon needs one or more lifting skills, such as back|shoulders"])
        #expect(try problems("UPDATE item SET log_group = '' WHERE id = 'test_sickle'")
            == ["item test_sickle: log_group is blank; an item with a gear_drop or diary_reward row must have one"])
        // The column starts at 1, so a row that leaves it out is on sale.
        #expect(try problems("UPDATE item SET sold_in_shop = 1 WHERE id = 'test_sickle'")
            == ["item test_sickle: sold_in_shop is 1; gear with a gear_drop row is found, not bought, so it must be 0"])
        // Neither of these is needed: the bag has a plain line for the first,
        // and a blank rarity means that nobody has recorded one.
        #expect(try problems("UPDATE item SET examine = NULL, rarity = NULL WHERE id = 'test_sickle'") == [])
    }

    @Test("Armour that workouts drop and a cosmetic that a diary gives take only rows too")
    func armourAndCosmetic() throws {
        let typed = try document(adding: """
            INSERT INTO item (id, position, name, kind, slot, requirement_skill, requirement_level, defence,
                              sell_price, sold_in_shop, asset_name, log_group)
                SELECT 'test_helm', MAX(position) + 10, 'Test Helm', 'armour', 'head', 'flexibility', 2, 9,
                       100, 0, 'Item_test_helm', 'workouts' FROM item;
            INSERT INTO gear_drop (item_id, one_in) VALUES ('test_helm', 300);
            INSERT INTO item (id, position, name, kind, slot, sell_price, sold_in_shop, asset_name, log_group)
                SELECT 'test_scarf', MAX(position) + 10, 'Test Scarf', 'cosmetic', 'neck', 0, 0, 'Item_test_scarf', 'workouts' FROM item;
            INSERT INTO diary_reward (diary_id, tier, item_id, quantity) VALUES ('barbell', 'hard', 'test_scarf', 1);
            """)
        #expect(ContentChecker.problems(in: typed).map(\.description) == [])
    }

    /// The steps in `docs/operations/content.md`, "Retiring an item".
    @Test("Retiring it takes the drop row away and hides it, and the check asks for both")
    func retiredWeapon() throws {
        let undropped = "DELETE FROM gear_drop WHERE item_id = 'test_sickle';"
        #expect(try problems(undropped) == [
            "item test_sickle: requirement_skill is filled but the item has no gear_drop row; add one, "
                + "or set log_when_found to 1 if nobody can win it any more"
        ])
        let retired = undropped + "UPDATE item SET log_when_found = 1 WHERE id = 'test_sickle';"
        #expect(try problems(retired) == [])
        let slots = ItemLogCatalogue.itemSlots(from: ItemCatalog.details(
            items: try document(adding: Self.weapon + retired).items, moves: []))
        #expect(slots.last?.id == "test_sickle" && slots.last?.hiddenUntilFound == true)
    }
}
