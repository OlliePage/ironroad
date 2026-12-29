import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

private let friend = try! UserID("friend")
private let workoutID = "derived-123e4567-e89b-42d3-a456-426614174001"
private let wonBarbell = "ironbound_barbell@\(workoutID)"

private func hour(_ hours: Double) -> Date {
    Date(timeIntervalSince1970: 1_790_000_000 + hours * 3_600)
}

/// A worn set as item by slot. The Barbell won from a workout reads as its copy.
private func bySlot(_ worn: EquipmentStateSnapshot) -> [String: String] {
    Dictionary(uniqueKeysWithValues: worn.generic.map { ($0.slot, $0.itemID) }
        + worn.legacy.map { ($0.slot, "\($0.itemID)@\($0.sourceWorkoutID)") })
}

/// One row of the record, dated in hours.
private struct Entry: Equatable {
    let hour: Double
    let worn: [String: String]
}

/// One database and the stores that change what is worn in it.
private struct Wardrobe {
    let database: IronroadDatabase
    let drops: SQLiteEquipmentStore
    let bag: SQLiteFightStore
    let finds: SQLiteEquipmentDiscoveryStore

    init(_ database: IronroadDatabase) {
        self.database = database
        drops = SQLiteEquipmentStore(database: database)
        bag = SQLiteFightStore(database: database, equipment: drops)
        finds = SQLiteEquipmentDiscoveryStore(database: database)
    }

    init() throws { self.init(try IronroadDatabase.inMemory()) }

    // MARK: What there is to wear

    func own(_ items: ItemID..., for user: UserID = .owner) async throws {
        try await database.writer.write { db in
            for item in items { try bagAdjust(db, item: item, by: 1, at: hour(0), for: user) }
        }
    }

    /// One workout that wins a Barbell and puts every pilot item in the bag.
    func win() async throws {
        let source = DerivedAwardSources.source(id: "healthkit.workout.endurance")!
        _ = try await SQLiteDerivedAwardStore(database: database, dropRoll: { 0 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0 })
            .record(DerivedAwardRequest(awardID: workoutID, source: source.id, skill: .endurance, xp: 20_000,
                                        occurredAt: hour(0), formulaVersion: 1),
                    source: source, receivedAt: hour(0), for: .owner)
    }

    func find(_ item: ItemID) async throws -> EquipmentDiscoveryPayload {
        let page = try await finds.list(workoutID: workoutID, unseenOnly: false, limit: 100, for: .owner)
        return try #require(page.items.first { $0.item.id == item })
    }

    // MARK: Changes

    @discardableResult
    func wear(_ item: ItemID?, _ slot: WornSlot, at hours: Double, for user: UserID = .owner) async throws -> BagUpdateResult {
        try await bag.wear(itemID: item, slot: slot, levelsBySkill: SQLiteFightStoreTests.uniform(99), at: hour(hours), for: user)
    }

    /// Takes up a Barbell won from a workout, or puts it down.
    @discardableResult
    func hold(_ item: EquipmentItemID?, copy: String? = nil, at hours: Double) async throws -> EquipmentSlotUpdateResult {
        try await drops.update(slot: .weapon, itemID: item, copyID: copy, at: hour(hours), for: .owner)
    }

    func use(_ item: ItemID, at hours: Double) async throws {
        try await database.writer.write { try bagAdjust($0, item: item, by: -1, at: hour(hours), for: .owner) }
    }

    /// Changes the bag as a server from before v83 does: without a row.
    func onOlderServer(_ sql: String...) async throws {
        try await execute(sql.joined(separator: ";"))
    }

    func execute(_ sql: String) async throws {
        try await database.writer.write { try $0.execute(sql: sql) }
    }

    // MARK: What was recorded

    func record(for user: UserID = .owner) async throws -> [Entry] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT worn_json, recorded_at FROM worn_gear_record WHERE user_id = ? ORDER BY id",
                             arguments: [user.rawValue]).map { row in
                Entry(hour: ((row["recorded_at"] as Double) - 1_790_000_000) / 3_600,
                      worn: bySlot(try APIJSONCoding.decode(EquipmentStateSnapshot.self, from: Data((row["worn_json"] as String).utf8))))
            }
        }
    }

    func worn(at date: Date, for user: UserID = .owner) async throws -> [String: String]? {
        try await database.writer.read { try readWornGear(at: date, in: $0, for: user).map(bySlot) }
    }

    func everyTable() async throws -> [String: [SQLiteTestRowSnapshot]] {
        try await database.writer.read { try SQLiteTestRowSnapshot.fetchEveryTable($0) }
    }
}

/// `fi-worn-gear-record`: what the traveller wore on a past date. Worn gear is
/// overwritten in place, so a change that adds no row is lost for good.
@Suite("Worn gear record")
struct SQLiteWornGearRecordTests {

    // MARK: Every way to change what is worn

    @Test("Wearing, changing and taking off each add one row; the same again, or a refusal, adds none")
    func bag() async throws {
        let wardrobe = try Wardrobe()
        try await wardrobe.own("wayfarer_boots", "roadwarden_boots")
        // Nothing is on, so there is nothing to take off.
        try await wardrobe.wear(nil, .feet, at: 1)
        for (hours, item) in [(2, "wayfarer_boots"), (3, "roadwarden_boots"), (4, nil)] as [(Double, ItemID?)] {
            try await wardrobe.wear(item, .feet, at: hours)
            try await wardrobe.wear(item, .feet, at: hours + 0.5)
        }
        #expect(try await wardrobe.wear("iron_maul", .weapon, at: 5) == .notOwned)
        #expect(try await wardrobe.wear("wayfarer_boots", .head, at: 5) == .wrongSlot)
        #expect(try await wardrobe.record() == [
            Entry(hour: 2, worn: ["feet": "wayfarer_boots"]),
            Entry(hour: 3, worn: ["feet": "roadwarden_boots"]),
            Entry(hour: 4, worn: [:]),
        ])
    }

    @Test("A two-handed weapon and a shield take each other off in one change")
    func twoHanded() async throws {
        let wardrobe = try Wardrobe()
        try await wardrobe.own("ironbound_barbell", "wayfarer_shield")
        try await wardrobe.wear("wayfarer_shield", .shield, at: 1)
        try await wardrobe.wear("ironbound_barbell", .weapon, at: 2)
        try await wardrobe.wear("wayfarer_shield", .shield, at: 3)
        #expect(try await wardrobe.record() == [
            Entry(hour: 1, worn: ["shield": "wayfarer_shield"]),
            Entry(hour: 2, worn: ["weapon": "ironbound_barbell"]),
            Entry(hour: 3, worn: ["shield": "wayfarer_shield"]),
        ])
    }

    @Test("A Barbell won from a workout is recorded with the bag: taken up, put down and thrown away")
    func barbellCopy() async throws {
        let wardrobe = try Wardrobe()
        try await wardrobe.win()
        try await wardrobe.wear("wayfarer_boots", .feet, at: 1)
        try await wardrobe.wear("wood_axe", .weapon, at: 2)
        #expect(try await wardrobe.hold(.ironboundBarbell, copy: "ironbound_barbell@another", at: 2.5) == .itemNotOwned)
        // It puts the axe down, and later the shield and it put each other down.
        for hours in [3, 3.5] { try await wardrobe.hold(.ironboundBarbell, at: hours) }
        for hours in [4, 4.5] { try await wardrobe.hold(nil, at: hours) }
        try await wardrobe.hold(.ironboundBarbell, copy: wonBarbell, at: 5)
        try await wardrobe.wear("wayfarer_shield", .shield, at: 6)
        try await wardrobe.hold(.ironboundBarbell, at: 7)
        for hours in [8, 8.5] { _ = try await wardrobe.drops.discard(copyID: wonBarbell, at: hour(hours), for: .owner) }
        #expect(try await wardrobe.record() == [
            Entry(hour: 1, worn: ["feet": "wayfarer_boots"]),
            Entry(hour: 2, worn: ["feet": "wayfarer_boots", "weapon": "wood_axe"]),
            Entry(hour: 3, worn: ["feet": "wayfarer_boots", "weapon": wonBarbell]),
            Entry(hour: 4, worn: ["feet": "wayfarer_boots"]),
            Entry(hour: 5, worn: ["feet": "wayfarer_boots", "weapon": wonBarbell]),
            Entry(hour: 6, worn: ["feet": "wayfarer_boots", "shield": "wayfarer_shield"]),
            Entry(hour: 7, worn: ["feet": "wayfarer_boots", "weapon": wonBarbell]),
            Entry(hour: 8, worn: ["feet": "wayfarer_boots"]),
        ])
    }

    @Test("Equipping a find adds one row, and the same request again adds none")
    func find() async throws {
        let wardrobe = try Wardrobe()
        try await wardrobe.win()
        let boots = try await wardrobe.find("wayfarer_boots")
        let request = EquipmentDiscoveryActionRequest(operationID: UUID().uuidString, choice: .equip,
            expectedSlotItemID: nil, expectedEquipmentStateToken: boots.equipmentStateToken)
        for hours in [1.0, 2] {
            guard case .applied = try await wardrobe.finds.act(id: boots.id, request: request, levelsBySkill: [:],
                                                               at: hour(hours), for: .owner) else {
                Issue.record("expected the boots to go on"); return
            }
        }
        #expect(try await wardrobe.record() == [Entry(hour: 1, worn: ["feet": "wayfarer_boots"])])
    }

    @Test("Using up a worn stack takes it off with the last one, and winning another does not put it back on")
    func lastOfAStack() async throws {
        let wardrobe = try Wardrobe()
        try await wardrobe.own("wayfarer_boots", "wayfarer_boots", "bread")
        try await wardrobe.wear("wayfarer_boots", .feet, at: 1)
        try await wardrobe.use("wayfarer_boots", at: 2)
        try await wardrobe.use("bread", at: 3)
        try await wardrobe.use("wayfarer_boots", at: 4)
        try await wardrobe.own("wayfarer_boots")
        #expect(try await wardrobe.record() == [
            Entry(hour: 1, worn: ["feet": "wayfarer_boots"]),
            Entry(hour: 4, worn: [:]),
        ])
    }

    @Test("A knock-out that drops worn kit records what stays on")
    func knockOut() async throws {
        let store = try SQLiteFightStoreTests.makeStore()
        let fight = try await SQLiteFightStoreTests.playFight(to: .knockedOut, in: store)
        let wardrobe = Wardrobe(store.database)
        // The three dearest things stay: two weapons in the bag, and the cuirass.
        try await wardrobe.own("reeve_hammer", "abbot_blade", "plate_cuirass", "wayfarer_boots", "wayfarer_shield")
        try await wardrobe.wear("plate_cuirass", .body, at: 1)
        try await wardrobe.wear("wayfarer_boots", .feet, at: 2)
        try await wardrobe.wear("wayfarer_shield", .shield, at: 3)
        guard case .accepted(let result) = try await SQLiteFightStoreTests.submit(fight, to: store, at: hour(4)) else {
            Issue.record("expected the knock-out to be accepted"); return
        }
        #expect(Set(result.dropped.map(\.itemID)) == ["bread", "wayfarer_boots", "wayfarer_shield"])
        // The pieces fall one after another at one instant; the loaves are no change.
        #expect(try await wardrobe.record() == [
            Entry(hour: 1, worn: ["body": "plate_cuirass"]),
            Entry(hour: 2, worn: ["body": "plate_cuirass", "feet": "wayfarer_boots"]),
            Entry(hour: 3, worn: ["body": "plate_cuirass", "feet": "wayfarer_boots", "shield": "wayfarer_shield"]),
            Entry(hour: 4, worn: ["body": "plate_cuirass", "shield": "wayfarer_shield"]),
            Entry(hour: 4, worn: ["body": "plate_cuirass"]),
        ])
        #expect(try await wardrobe.worn(at: hour(4)) == ["body": "plate_cuirass"])
    }

    // MARK: One transaction

    @Test("A change whose row cannot be written does not happen")
    func rowRefused() async throws {
        let wardrobe = try Wardrobe()
        try await wardrobe.win()
        func refused(_ name: String, _ change: () async throws -> Void) async throws {
            try await wardrobe.execute("""
                CREATE TRIGGER refuse BEFORE INSERT ON worn_gear_record BEGIN SELECT RAISE(ABORT, 'refused'); END
                """)
            let before = try await wardrobe.everyTable()
            await #expect(throws: DatabaseError.self, "\(name)") { try await change() }
            #expect(try await wardrobe.everyTable() == before, "\(name)")
            try await wardrobe.execute("DROP TRIGGER refuse")
        }
        try await wardrobe.wear("wayfarer_boots", .feet, at: 1)
        try await refused("wear") { try await wardrobe.wear("leather_hood", .head, at: 2) }
        try await refused("take off") { try await wardrobe.wear(nil, .feet, at: 2) }
        try await refused("use up") { try await wardrobe.use("wayfarer_boots", at: 2) }
        try await refused("take up the Barbell") { try await wardrobe.hold(.ironboundBarbell, at: 2) }
        try await wardrobe.hold(.ironboundBarbell, at: 3)
        try await refused("put the Barbell down") { try await wardrobe.hold(nil, at: 4) }
        try await refused("throw the Barbell away") {
            _ = try await wardrobe.drops.discard(copyID: wonBarbell, at: hour(4), for: .owner)
        }
    }

    @Test("A change that fails after its row leaves neither")
    func changeFailsAfterItsRow() async throws {
        let wardrobe = try Wardrobe()
        try await wardrobe.win()
        let boots = try await wardrobe.find("wayfarer_boots")
        func equip() async throws {
            _ = try await wardrobe.finds.act(id: boots.id, request: EquipmentDiscoveryActionRequest(
                operationID: UUID().uuidString, choice: .equip, expectedSlotItemID: nil,
                expectedEquipmentStateToken: boots.equipmentStateToken), levelsBySkill: [:], at: hour(1), for: .owner)
        }
        // The store wears the boots first and writes down the choice last.
        try await wardrobe.execute("""
            CREATE TRIGGER refuse BEFORE INSERT ON equipment_discovery_action BEGIN SELECT RAISE(ABORT, 'refused'); END
            """)
        let before = try await wardrobe.everyTable()
        await #expect(throws: DatabaseError.self) { try await equip() }
        #expect(try await wardrobe.everyTable() == before)

        try await wardrobe.execute("DROP TRIGGER refuse")
        try await equip()
        #expect(try await wardrobe.record() == [Entry(hour: 1, worn: ["feet": "wayfarer_boots"])])
    }

    @Test("A row is never rewritten")
    func appendOnly() async throws {
        let wardrobe = try Wardrobe()
        try await wardrobe.own("wayfarer_boots")
        try await wardrobe.wear("wayfarer_boots", .feet, at: 1)
        let before = try await wardrobe.everyTable()
        await #expect(throws: DatabaseError.self) { try await wardrobe.execute("UPDATE worn_gear_record SET recorded_at = 0") }
        #expect(try await wardrobe.everyTable() == before)
    }

    // MARK: Reading

    @Test("What was worn at a date is the last set recorded by then, and unknown before the first")
    func reading() async throws {
        let wardrobe = try Wardrobe()
        try await wardrobe.own("wayfarer_boots", "leather_hood")
        try await wardrobe.wear("wayfarer_boots", .feet, at: 1)
        try await wardrobe.wear("leather_hood", .head, at: 2)
        // Two changes at one instant.
        try await wardrobe.wear(nil, .head, at: 3)
        try await wardrobe.wear(nil, .feet, at: 3)
        let expected: [(Double, [String: String]?)] = [
            (0, nil), (0.99, nil),
            (1, ["feet": "wayfarer_boots"]), (1.99, ["feet": "wayfarer_boots"]),
            (2, ["feet": "wayfarer_boots", "head": "leather_hood"]), (2.99, ["feet": "wayfarer_boots", "head": "leather_hood"]),
            // Wearing nothing is a set like any other, not an unknown one, and
            // still the last one 90 days on.
            (3, [:]), (3 + 2_160, [:]),
        ]
        for (hours, worn) in expected { #expect(try await wardrobe.worn(at: hour(hours)) == worn, "hour \(hours)") }
    }

    @Test("After the clock goes back, the last change made still counts")
    func clockGoesBack() async throws {
        let wardrobe = try Wardrobe()
        try await wardrobe.own("wayfarer_boots")
        try await wardrobe.wear("wayfarer_boots", .feet, at: 5)
        try await wardrobe.wear(nil, .feet, at: 4)
        #expect(try await wardrobe.worn(at: hour(6)) == [:])
        try await wardrobe.wear("wayfarer_boots", .feet, at: 4)
        #expect(try await wardrobe.worn(at: hour(6)) == ["feet": "wayfarer_boots"])
    }

    @Test("Each account has a record of its own")
    func twoAccounts() async throws {
        let wardrobe = try Wardrobe()
        // Both wear the same boots, so another account's last row would hide a change.
        for user in [UserID.owner, friend] { try await wardrobe.own("wayfarer_boots", for: user) }
        try await wardrobe.wear("wayfarer_boots", .feet, at: 1)
        try await wardrobe.wear("wayfarer_boots", .feet, at: 2, for: friend)
        try await wardrobe.wear(nil, .feet, at: 3)
        #expect(try await wardrobe.record() == [
            Entry(hour: 1, worn: ["feet": "wayfarer_boots"]), Entry(hour: 3, worn: [:]),
        ])
        #expect(try await wardrobe.record(for: friend) == [Entry(hour: 2, worn: ["feet": "wayfarer_boots"])])
        #expect(try await wardrobe.worn(at: hour(1), for: friend) == nil)
        #expect(try await wardrobe.worn(at: hour(3), for: friend) == ["feet": "wayfarer_boots"])
    }

    // MARK: The upgrade

    /// Upgrades a file as the server before v83 left it, holding `rows`, and
    /// hands over the database with the moments the upgrade ran between.
    private func upgrade(_ rows: String, _ body: (Wardrobe, ClosedRange<Date>, String) async throws -> Void) async throws {
        try await AccountDataFixture.inFolder { folder in
            let path = folder.appendingPathComponent("server.sqlite").path
            let older = try DatabaseQueue(path: path)
            try IronroadDatabase.migrator.migrate(older, upTo: "v82-comeback-source")
            try await older.write { try $0.execute(sql: rows) }
            try older.close()
            let start = Date()
            let database = try IronroadDatabase(path: path)
            try await body(Wardrobe(database), start...Date(), path)
        }
    }

    @Test("The record starts with what each account wears at the upgrade, once")
    func upgradeWithWornKit() async throws {
        // The owner wears a won Barbell with two things from the bag, and has
        // thrown an older Barbell away. A friend wears an axe. A third account
        // owns a hood, and wears nothing.
        try await upgrade("""
            INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at) VALUES
                ('owner', 'leather_hood', 1, 'head', 100), ('owner', 'wayfarer_boots', 2, 'feet', 100),
                ('owner', 'bread', 3, NULL, 100), ('friend', 'wood_axe', 1, 'weapon', 100),
                ('friend', 'bread', 0, NULL, 100), ('third', 'leather_hood', 1, NULL, 100);
            INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES ('older', 'earned', 50, 'owner'), ('old', 'earned', 60, 'owner');
            INSERT INTO workout_log (workout_id, title, started_at, ended_at, user_id)
                VALUES ('older', 'Older', 40, 50, 'owner'), ('old', 'Old', 50, 60, 'owner');
            INSERT INTO equipment_drop
                (user_id, item_id, slot, source_workout_id, base_workout_xp, roll, chance, acquired_at, equipped_at, discarded_at)
                VALUES ('owner', 'ironbound_barbell', 'weapon', 'older', 1250, 0.01, 0.25, 50, NULL, 70),
                       ('owner', 'ironbound_barbell', 'weapon', 'old', 1250, 0.01, 0.25, 60, 80, NULL);
            """) { wardrobe, moments, path in
            let rows = try await wardrobe.database.writer.read {
                try SQLiteTestRowSnapshot.fetchAll($0, sql: "SELECT * FROM worn_gear_record ORDER BY user_id")
            }
            #expect(rows.map { $0["user_id"] as String } == ["friend", "owner"])
            #expect(rows.map { $0["worn_json"] as String } == [
                #"{"generic":[{"itemID":"wood_axe","slot":"weapon"}],"legacy":[]}"#,
                #"{"generic":[{"itemID":"wayfarer_boots","slot":"feet"},{"itemID":"leather_hood","slot":"head"}],"#
                    + #""legacy":[{"itemID":"ironbound_barbell","slot":"weapon","sourceWorkoutID":"old"}]}"#,
            ])
            #expect(rows.allSatisfy { moments.contains(Date(timeIntervalSince1970: $0["recorded_at"])) })

            // Starting the server again adds nothing, and nor does putting on what is already on.
            let again = Wardrobe(try IronroadDatabase(path: path)), third = try UserID("third")
            try await again.wear("wayfarer_boots", .feet, at: 0)
            try await again.wear("wood_axe", .weapon, at: 0, for: friend)
            try await again.wear(nil, .head, at: 0, for: third)
            #expect(try await again.database.writer.read {
                try SQLiteTestRowSnapshot.fetchAll($0, sql: "SELECT * FROM worn_gear_record ORDER BY user_id")
            } == rows)

            let later = moments.upperBound.addingTimeInterval(60)
            _ = try await again.bag.wear(itemID: nil, slot: .head, levelsBySkill: [:], at: later, for: .owner)
            #expect(try await again.record().count == 2)
            #expect(try await again.worn(at: later) == ["feet": "wayfarer_boots", "weapon": "ironbound_barbell@old"])
            #expect(try await again.worn(at: later.addingTimeInterval(-1))
                == ["feet": "wayfarer_boots", "head": "leather_hood", "weapon": "ironbound_barbell@old"])
        }
    }

    @Test("Where nothing is worn, the record starts empty and takes the first change")
    func upgradeWithNothingWorn() async throws {
        try await upgrade("""
            INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at) VALUES ('owner', 'leather_hood', 1, NULL, 100)
            """) { wardrobe, _, _ in
            #expect(try await wardrobe.record() == [])
            try await wardrobe.wear("leather_hood", .head, at: 1)
            #expect(try await wardrobe.record() == [Entry(hour: 1, worn: ["head": "leather_hood"])])
        }
    }

    /// Going back to the server before v83 and forward again.
    @Test("What an older server changed is not made up afterwards, and the next change adds a correct row")
    func olderServerInBetween() async throws {
        let wardrobe = try Wardrobe()
        try await wardrobe.own("bread")
        for user in [UserID.owner, friend] {
            try await wardrobe.own("wayfarer_boots", for: user)
            try await wardrobe.own("leather_hood", for: user)
        }
        try await wardrobe.wear("wayfarer_boots", .feet, at: 1)
        try await wardrobe.onOlderServer("UPDATE bag_item SET worn_slot = NULL",
                                         "UPDATE bag_item SET worn_slot = 'head' WHERE item_id = 'leather_hood'")
        #expect(try await wardrobe.record() == [Entry(hour: 1, worn: ["feet": "wayfarer_boots"])])
        // The owner's last row is wrong by now, and a friend's first change
        // takes off what was put on with no row.
        try await wardrobe.wear("wayfarer_boots", .feet, at: 3)
        try await wardrobe.wear(nil, .head, at: 3, for: friend)
        #expect(try await wardrobe.record() == [
            Entry(hour: 1, worn: ["feet": "wayfarer_boots"]),
            Entry(hour: 3, worn: ["feet": "wayfarer_boots", "head": "leather_hood"]),
        ])
        #expect(try await wardrobe.record(for: friend) == [Entry(hour: 3, worn: [:])])
        // A change back to what the last row says needs no row to read right.
        try await wardrobe.onOlderServer("UPDATE bag_item SET worn_slot = NULL WHERE item_id = 'leather_hood'")
        try await wardrobe.wear("leather_hood", .head, at: 5)
        #expect(try await wardrobe.record().count == 2)
        #expect(try await wardrobe.worn(at: hour(5)) == ["feet": "wayfarer_boots", "head": "leather_hood"])
        // Anything used from the bag is enough to notice.
        try await wardrobe.onOlderServer("UPDATE bag_item SET worn_slot = NULL WHERE item_id = 'leather_hood'")
        try await wardrobe.use("bread", at: 6)
        #expect(try await wardrobe.record().last == Entry(hour: 6, worn: ["feet": "wayfarer_boots"]))
    }

    /// The same, for an account that wore nothing at the upgrade. With no row to
    /// compare with, kit that is already on must not pass for no change.
    @Test("Kit an older server put on where there was no row is recorded by the next thing used, or by choosing it again")
    func olderServerBeforeTheFirstRow() async throws {
        func recorded(_ name: String, _ older: String, _ worn: [String: String],
                      by next: (Wardrobe) async throws -> Void) async throws {
            let wardrobe = try Wardrobe()
            try await wardrobe.win()
            try await wardrobe.own("bread", "bread", "bread")
            // While nothing is worn, using something needs no row.
            try await wardrobe.use("bread", at: 1)
            #expect(try await wardrobe.record() == [], "\(name)")
            try await wardrobe.onOlderServer(older)
            for _ in 1...2 { try await next(wardrobe) }
            let record = try await wardrobe.record()
            #expect(record == [Entry(hour: 2, worn: worn)], "\(name)")
        }
        let boots = "UPDATE bag_item SET worn_slot = 'feet' WHERE item_id = 'wayfarer_boots'"
        try await recorded("bread used", boots, ["feet": "wayfarer_boots"]) { try await $0.use("bread", at: 2) }
        try await recorded("boots chosen again", boots, ["feet": "wayfarer_boots"]) {
            try await $0.wear("wayfarer_boots", .feet, at: 2)
        }
        try await recorded("Barbell chosen again", "UPDATE equipment_drop SET equipped_at = 1", ["weapon": wonBarbell]) {
            try await $0.hold(.ironboundBarbell, at: 2)
        }
    }

    // MARK: The words

    @Test("The token a phone sends back keeps its exact text, and the record keeps the same words")
    func tokenText() async throws {
        let wardrobe = try Wardrobe()
        try await wardrobe.win()
        #expect(try await wardrobe.find("road_amulet").equipmentStateToken == #"v1:{"generic":[],"legacy":[]}"#)

        try await wardrobe.wear("leather_hood", .head, at: 1)
        try await wardrobe.wear("wayfarer_boots", .feet, at: 2)
        try await wardrobe.hold(.ironboundBarbell, at: 3)
        let worn = #"{"generic":[{"itemID":"wayfarer_boots","slot":"feet"},{"itemID":"leather_hood","slot":"head"}],"#
            + #""legacy":[{"itemID":"ironbound_barbell","slot":"weapon","sourceWorkoutID":"\#(workoutID)"}]}"#
        #expect(try await wardrobe.find("road_amulet").equipmentStateToken == "v1:" + worn)
        #expect(try await wardrobe.database.writer.read {
            try String.fetchOne($0, sql: "SELECT worn_json FROM worn_gear_record ORDER BY id DESC LIMIT 1")
        } == worn)
    }

    // MARK: No other writer

    /// The four files whose writers add to the record. `wearGear` takes what
    /// broke off the body and records it: `SkillGearPersistenceTests` breaks an
    /// outfit, and a replay pays the sitting that broke it and not the next.
    /// Deleting a workout takes a Barbell it won, and records that beside it.
    private static let recorders: Set<String> = [
        "SQLiteFightStore.swift", "SQLiteEquipmentStore.swift", "SQLiteGearWear.swift", "SQLiteWorkoutDeletion.swift",
    ]

    /// A statement that adds to, changes or deletes from either table that says
    /// what is worn, whichever columns it names, or one that sets either column
    /// of a table it does not name. Erasing an account takes its tables' names
    /// from a list, so it is not seen, and it takes the record as well.
    private static let write = try! NSRegularExpression(pattern: #"""
        \b(?:INTO|UPDATE(?:\s+OR\s+\w+)?|DELETE\s+FROM)\s+(?:bag_item|equipment_drop)\b\#
        |\bSET\b(?:(?!\bWHERE\b)[^;"])*?\b(?:worn_slot|equipped_at)\s*=
        """#, options: [.caseInsensitive])

    /// The writes in `source`, as "line: statement". Lines that are comments
    /// are left out: they describe such statements without running one.
    static func wornGearWrites(in source: String) -> [String] {
        let code = source.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.drop { $0 == " " }.hasPrefix("//") ? "" : $0 }.joined(separator: "\n")
        return write.matches(in: code, range: NSRange(code.startIndex..., in: code)).map { match in
            let range = Range(match.range, in: code)!
            let line = code[..<range.lowerBound].filter(\.isNewline).count + 1
            return "\(line): \(code[range].split(whereSeparator: \.isWhitespace).joined(separator: " "))"
        }
    }

    @Test("No other file writes what is worn")
    func noOtherWriter() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("game/sources")
        let files = (FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .filter { $0.pathExtension == "swift" }
        var offences: [String] = [], found: Set<String> = []
        for file in files {
            var source = try String(contentsOf: file, encoding: .utf8)
            if file.lastPathComponent == "Database.swift" {
                // A migration from before v83 had no record to add to.
                let record = try #require(source.range(of: #"registerMigration("v83-worn-gear-record")"#))
                source = source[..<record.lowerBound].filter(\.isNewline) + source[record.lowerBound...]
            }
            let writes = Self.wornGearWrites(in: source)
            if Self.recorders.contains(file.lastPathComponent) {
                if !writes.isEmpty { found.insert(file.lastPathComponent) }
            } else {
                offences += writes.map { "\(file.lastPathComponent) line \($0)" }
            }
        }
        // Without this, a renamed table or a moved file would find nothing and pass.
        #expect(found == Self.recorders)
        #expect(offences.isEmpty, """
            What is worn may only change where the change is recorded too. Go through bagWear, bagAdjust or \
            SQLiteEquipmentStore, or call recordWornGear in the same transaction and name the file here. \
            Offending: \(offences.joined(separator: "; "))
            """)
    }

    @Test("The scan knows a write from a read")
    func scanMatches() {
        for write in ["UPDATE bag_item SET worn_slot = NULL WHERE user_id = ?", "DELETE FROM\n    bag_item WHERE quantity = 0",
                      "UPDATE bag_item SET quantity = 0", "INSERT OR REPLACE INTO bag_item VALUES (?, ?)",
                      "INSERT INTO equipment_drop (user_id, equipped_at) VALUES (?, ?)",
                      #"UPDATE \(table) SET updated_at = ?, worn_slot = NULL"#] {
            #expect(!Self.wornGearWrites(in: "db.execute(sql: \"\"\"\n    \(write)\n    \"\"\")").isEmpty, "\(write)")
        }
        for read in ["SELECT item_id FROM bag_item WHERE worn_slot = 'weapon'", "INSERT INTO pile_item SELECT * FROM bag_item",
                     "UPDATE fight SET outcome = ? WHERE id IN (SELECT 1 FROM bag_item WHERE worn_slot = 'weapon')",
                     "// UPDATE bag_item SET worn_slot = NULL"] {
            #expect(Self.wornGearWrites(in: "db.execute(sql: \"\"\"\n    \(read)\n    \"\"\")").isEmpty, "\(read)")
        }
    }
}
