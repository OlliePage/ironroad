import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

@Suite("SQLite item log")
struct SQLiteItemLogStoreTests {
    private static let now = Date(timeIntervalSince1970: 1_790_000_000)

    /// A workout row and its required `xp_award` parent, the minimal fixture
    /// every ledger table's `source_workout_id`/`workout_id` foreign key
    /// needs (the same shape `RepeatEquipmentMigrationTests` uses).
    private static func insertWorkout(_ db: Database, id: String, for user: UserID = .owner) throws {
        try db.execute(sql: """
            INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES (?, 'earned', 100, ?)
            """, arguments: [id, user.rawValue])
        try db.execute(sql: """
            INSERT INTO workout_log (workout_id, title, started_at, ended_at, user_id)
            VALUES (?, 'Fixture workout', 0, 100, ?)
            """, arguments: [id, user.rawValue])
    }

    /// `fight_drop`'s only real requirement is a parent `fight` row to
    /// reference; an unsubmitted fight (every optional column left NULL,
    /// the same minimal shape `FightMigrationTests` and `DatabaseTests` use)
    /// satisfies that without guessing at the submitted-fight CHECK clause.
    @discardableResult
    private static func insertFight(_ db: Database, for user: UserID = .owner) throws -> Int64 {
        try db.execute(sql: """
            INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at)
            VALUES (?, 'the_anvil', 'fixtureseed12345', 1, '{}', 0)
            """, arguments: [user.rawValue])
        return db.lastInsertedRowID
    }

    private static func insertFightDrop(
        _ db: Database, fightID: Int64, itemID: String, quantity: Int = 1, for user: UserID = .owner
    ) throws {
        try db.execute(sql: """
            INSERT INTO fight_drop (fight_id, user_id, item_id, quantity) VALUES (?, ?, ?, ?)
            """, arguments: [fightID, user.rawValue, itemID, quantity])
    }

    private static func insertEquipmentDrop(
        _ db: Database, itemID: String, slot: String, workoutID: String, for user: UserID = .owner
    ) throws {
        try db.execute(sql: """
            INSERT INTO equipment_drop (
                user_id, item_id, slot, source_workout_id, base_workout_xp, roll, chance, acquired_at
            ) VALUES (?, ?, ?, ?, 100, 0.01, 0.05, ?)
            """, arguments: [user.rawValue, itemID, slot, workoutID, Self.now.timeIntervalSince1970])
    }

    private static func insertEquipmentDiscovery(
        _ db: Database, id: String, itemID: String, workoutID: String, for user: UserID = .owner
    ) throws {
        try db.execute(sql: """
            INSERT INTO equipment_discovery (
                id, user_id, workout_id, item_id, slot, item_json, rarity, acquired_at, finalized_at
            ) VALUES (?, ?, ?, ?, NULL, '{}', 'common', ?, ?)
            """, arguments: [id, user.rawValue, workoutID, itemID,
                             Self.now.timeIntervalSince1970, Self.now.timeIntervalSince1970])
    }

    private static func insertSessionDrop(
        _ db: Database, itemID: String, quantity: Int, workoutID: String, opened: Bool = true, for user: UserID = .owner
    ) throws {
        try db.execute(sql: """
            INSERT INTO session_drop (
                user_id, workout_id, item_id, quantity, roll, chance, occurred_at, opened_at
            ) VALUES (?, ?, ?, ?, 0.01, 0.05, ?, ?)
            """, arguments: [user.rawValue, workoutID, itemID, quantity, Self.now.timeIntervalSince1970,
                             opened ? Self.now.timeIntervalSince1970 : nil])
    }

    @discardableResult
    private static func insertRandomEvent(_ db: Database, sourceRef: String, for user: UserID = .owner) throws -> Int64 {
        try db.execute(sql: """
            INSERT INTO random_event (user_id, source_ref, arrived_at, payload_json, completed_at, completed_ref)
            VALUES (?, ?, ?, '{}', ?, ?)
            """, arguments: [user.rawValue, sourceRef, Self.now.timeIntervalSince1970,
                             Self.now.timeIntervalSince1970, sourceRef])
        return db.lastInsertedRowID
    }

    private static func insertRandomEventReward(
        _ db: Database, eventID: Int64, itemID: String, quantity: Int = 1, for user: UserID = .owner
    ) throws {
        try db.execute(sql: """
            INSERT INTO random_event_reward (event_id, user_id, proof_award_id, item_id, quantity, granted_at)
            VALUES (?, ?, ?, ?, ?, ?)
            """, arguments: [eventID, user.rawValue, "proof-\(itemID)", itemID, quantity,
                             Self.now.timeIntervalSince1970])
    }

    private static func insertDiaryClaim(
        _ db: Database, diary: String, tier: String, items: [(id: String, name: String, quantity: Int)],
        for user: UserID = .owner
    ) throws {
        let payload = items.map { DiaryRewardItemPayload(itemID: $0.id, name: $0.name, quantity: $0.quantity) }
        let json = String(decoding: try APIJSONCoding.encode(payload), as: UTF8.self)
        try db.execute(sql: """
            INSERT INTO diary_reward_claim (user_id, diary_id, tier, claimed_at, items_json)
            VALUES (?, ?, ?, ?, ?)
            """, arguments: [user.rawValue, diary, tier, Self.now.timeIntervalSince1970, json])
    }

    private static func insertSkillPet(_ db: Database, skill: Skill, workoutID: String, for user: UserID = .owner) throws {
        try db.execute(sql: """
            INSERT INTO skill_pet (
                user_id, skill, source_workout_id, peak_earned_xp_before, peak_earned_xp_after,
                roll, chance, acquired_at
            ) VALUES (?, ?, ?, 0, 100, 0.001, 0.01, ?)
            """, arguments: [user.rawValue, skill.rawValue, workoutID, Self.now.timeIntervalSince1970])
    }

    // MARK: - Tests

    @Test("A fight-dropped item obtained twice reports its true lifetime count, grouped under Monsters")
    func fightDropRepeatCount() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            let fight = try Self.insertFight(db)
            try Self.insertFightDrop(db, fightID: fight, itemID: "moor_cudgel")
            try Self.insertFightDrop(db, fightID: fight, itemID: "moor_cudgel")
        }
        let payload = try await SQLiteItemLogStore(database: database).itemLog(for: .owner)
        let monsters = payload.groups.first { $0.group == .monsters }!
        let cudgel = monsters.entries.first { $0.id == "moor_cudgel" }!
        #expect(cudgel.obtained)
        #expect(cudgel.timesFound == 2)
        #expect(monsters.obtainedCount == 1)
    }

    @Test("A workout-side lamp and fragment grant count under Workouts and Clues respectively")
    func sessionDropCounts() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try Self.insertWorkout(db, id: "w1")
            try Self.insertSessionDrop(db, itemID: "lamp_lesser", quantity: 1, workoutID: "w1")
            try Self.insertSessionDrop(db, itemID: "fragment_iron_frame", quantity: 3, workoutID: "w1")
        }
        let payload = try await SQLiteItemLogStore(database: database).itemLog(for: .owner)
        let lamp = payload.groups.first { $0.group == .workouts }!.entries.first { $0.id == "lamp_lesser" }!
        let fragment = payload.groups.first { $0.group == .clues }!.entries.first { $0.id == "fragment_iron_frame" }!
        #expect(lamp.obtained && lamp.timesFound == 1)
        #expect(fragment.obtained && fragment.timesFound == 3)
    }

    @Test("A fragment claimed via a clue scroll and again via a workout roll sums to one lifetime count")
    func fragmentSumsAcrossBothSources() async throws {
        // Both a clue-scroll payout and an ordinary session-drop roll write
        // into `session_drop` (`SQLiteClueScrollStore` inserts there too),
        // so two rows for the same fragment on two different workouts must
        // add together rather than each independently reading "obtained".
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try Self.insertWorkout(db, id: "w1")
            try Self.insertWorkout(db, id: "w2")
            try Self.insertSessionDrop(db, itemID: "fragment_ash_icons", quantity: 2, workoutID: "w1")
            try Self.insertSessionDrop(db, itemID: "fragment_ash_icons", quantity: 1, workoutID: "w2")
        }
        let payload = try await SQLiteItemLogStore(database: database).itemLog(for: .owner)
        let fragment = payload.groups.first { $0.group == .clues }!.entries.first { $0.id == "fragment_ash_icons" }!
        #expect(fragment.timesFound == 3)
    }

    @Test("An Equipment Pilot win on a dual-sourced item adds to its ordinary fight-drop count")
    func dualSourcedItemSumsFightAndPilotCounts() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            let fight = try Self.insertFight(db)
            try Self.insertFightDrop(db, fightID: fight, itemID: "wood_axe")
            try Self.insertWorkout(db, id: "w1")
            try Self.insertEquipmentDiscovery(db, id: "disc1", itemID: "wood_axe", workoutID: "w1")
        }
        let payload = try await SQLiteItemLogStore(database: database).itemLog(for: .owner)
        let axe = payload.groups.first { $0.group == .monsters }!.entries.first { $0.id == "wood_axe" }!
        #expect(axe.timesFound == 2)
    }

    @Test("An Equipment-Pilot-only item (never in any fight table) still counts, grouped under Workouts")
    func pilotOnlyItemCounts() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try Self.insertWorkout(db, id: "w1")
            try Self.insertEquipmentDiscovery(db, id: "disc1", itemID: "wayfarer_boots", workoutID: "w1")
        }
        let payload = try await SQLiteItemLogStore(database: database).itemLog(for: .owner)
        let boots = payload.groups.first { $0.group == .workouts }!.entries.first { $0.id == "wayfarer_boots" }!
        #expect(boots.obtained && boots.timesFound == 1)
    }

    @Test("A visitor cosmetic's lifetime count comes from random_event_reward, grouped under Visitors")
    func visitorCosmeticCount() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            let event = try Self.insertRandomEvent(db, sourceRef: "w1")
            try Self.insertRandomEventReward(db, eventID: event, itemID: "willow_wreath")
        }
        let payload = try await SQLiteItemLogStore(database: database).itemLog(for: .owner)
        let wreath = payload.groups.first { $0.group == .visitors }!.entries.first { $0.id == "willow_wreath" }!
        #expect(wreath.obtained && wreath.timesFound == 1)
    }

    @Test("A diary's Elite cosmetic and lamp rewards both count, read straight from the claim's own record")
    func diaryClaimCounts() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try Self.insertDiaryClaim(db, diary: "barbell", tier: "elite", items: [
                (id: "knurled_tabard", name: "Knurled Tabard", quantity: 1),
                (id: "lamp_radiant", name: "Radiant Lamp", quantity: 1)
            ])
        }
        let payload = try await SQLiteItemLogStore(database: database).itemLog(for: .owner)
        let cosmetic = payload.groups.first { $0.group == .workouts }!.entries.first { $0.id == "knurled_tabard" }!
        let lamp = payload.groups.first { $0.group == .workouts }!.entries.first { $0.id == "lamp_radiant" }!
        #expect(cosmetic.obtained && cosmetic.timesFound == 1)
        // Claimed before the reward was renamed: the stored row keeps the old
        // name, and the log shows today's.
        #expect(cosmetic.name == "Barbell Vest")
        #expect(lamp.obtained && lamp.timesFound == 1)
    }

    @Test("A skill pet is obtained the same way as any other item, once its source workout is terminal")
    func petObtained() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try Self.insertWorkout(db, id: "w1")
            try Self.insertSkillPet(db, skill: .chest, workoutID: "w1")
        }
        let payload = try await SQLiteItemLogStore(database: database).itemLog(for: .owner)
        let pets = payload.groups.first { $0.group == .pets }!
        let chestPet = pets.entries.first { $0.petSkillRawValue == "chest" } ?? pets.entries.first { $0.id == "pet_chest" }
        #expect(chestPet?.obtained == true)
        #expect(pets.obtainedCount == 1)
        #expect(pets.totalCount == Skill.allCases.count)
    }

    @Test("A pending workout's equipment-pilot win and pet are not yet counted as obtained")
    func pendingWorkoutIsExcluded() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try Self.insertWorkout(db, id: "w1")
            // A pending Energy outcome for this workout: the same
            // `COALESCE(outcome.status, 'terminal') <> 'pending'` guard
            // `SQLiteEquipmentStore`/`readSkillPets` apply elsewhere. The
            // exact column set a genuinely pending row needs, copied from
            // `SQLiteDecayDigestStoreTests.legacyForeignEnergy`'s own fixture.
            try db.execute(sql: """
                INSERT INTO recovery_energy_workout_debit
                    (workout_id, user_id, started_at, occurred_at, title, cost, formula_version)
                VALUES (?, ?, ?, ?, 'Fixture workout', 10, 1)
                """, arguments: ["w1", UserID.owner.rawValue, Self.now.timeIntervalSince1970,
                                 Self.now.timeIntervalSince1970])
            try db.execute(sql: """
                INSERT INTO recovery_energy_xp_outcome (
                    workout_id, user_id, challenge, status, deadline_at,
                    multiplier_numerator, multiplier_denominator, formula_version,
                    evidence_version, issued_energy_rules_version
                ) VALUES (?, ?, 'item-log-pending', 'pending', ?, 1, 1, 1, 1, 1)
                """, arguments: ["w1", UserID.owner.rawValue, Self.now.timeIntervalSince1970 + 3_600])
            try Self.insertEquipmentDrop(db, itemID: "ironbound_barbell", slot: "weapon", workoutID: "w1")
            try Self.insertSkillPet(db, skill: .back, workoutID: "w1")
            try Self.insertSessionDrop(db, itemID: "lamp_lesser", quantity: 1, workoutID: "w1", opened: false)
        }
        let payload = try await SQLiteItemLogStore(database: database).itemLog(for: .owner)
        let barbell = payload.groups.first { $0.group == .workouts }!.entries.first { $0.id == "ironbound_barbell" }!
        let backPet = payload.groups.first { $0.group == .pets }!.entries.first { $0.id == "pet_back" }!
        #expect(!barbell.obtained)
        #expect(!backPet.obtained)
        #expect(payload.obtainedCount == 0)
    }


    @Test("Sealed rewards count only after opening, and their lifetime count survives spending")
    func sealedThenOpenedThenSpent() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try Self.insertWorkout(db, id: "sealed")
            try Self.insertSessionDrop(db, itemID: "lamp_lesser", quantity: 2, workoutID: "sealed", opened: false)
        }
        let store = SQLiteItemLogStore(database: database)
        #expect(try await store.itemLog(for: .owner).obtainedCount == 0)
        _ = try await SQLiteSessionDropStore(database: database).open(workoutID: "sealed", at: Self.now, for: .owner)
        let opened = try await store.itemLog(for: .owner)
        #expect(opened.groups.flatMap(\.entries).first { $0.id == "lamp_lesser" }?.timesFound == 2)
        try await database.writer.write { db in
            try bagAdjust(db, item: "lamp_lesser", by: -2, at: Self.now, for: .owner)
        }
        #expect(try await store.itemLog(for: .owner) == opened)
    }

    @Test("A replay that removes a sealed roll never removes an obtained entry")
    func replayRemovesOnlyUnobtainedRolls() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try Self.insertWorkout(db, id: "replayed")
            try Self.insertSessionDrop(db, itemID: "lamp_lesser", quantity: 1, workoutID: "replayed", opened: false)
        }
        let store = SQLiteItemLogStore(database: database)
        let before = try await store.itemLog(for: .owner)
        try await database.writer.write { db in
            try reconcileUnopenedSessionDrops(workoutID: "replayed", baseWorkoutXP: 0,
                                               occurredAt: Self.now, in: db, for: .owner)
        }
        #expect(try await store.itemLog(for: .owner) == before)
        #expect(before.obtainedCount == 0)
    }

    @Test("Journey treasure, event and gather grants add lifetime counts only for their owner")
    func journeySourcesAndIsolation() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("another-player")
        try await database.writer.write { db in
            for user in [UserID.owner, other] {
                for (leg, kind, item) in [(1, "treasure", "lamp_lesser"), (2, "event", "lamp_lesser")] {
                    try db.execute(sql: """
                        INSERT INTO journey_node_event
                            (user_id, region_id, leg, kind, spend_ordinal, item_id, quantity, occurred_at)
                        VALUES (?, 'moor', ?, ?, 1, ?, 2, 100)
                        """, arguments: [user.rawValue, leg, kind, item])
                }
                let items = [JourneyArrivalItemPayload(itemID: "bread", quantity: 3)]
                let json = String(decoding: try APIJSONCoding.encode(items), as: UTF8.self)
                try db.execute(sql: """
                    INSERT INTO journey_gather
                        (user_id, region_id, leg, table_id, spend_ordinal, items_json, occurred_at)
                    VALUES (?, 'moor', 3, 'fixture', 1, ?, 100)
                    """, arguments: [user.rawValue, json])
            }
            try Self.insertWorkout(db, id: "owner-workout")
            try Self.insertSessionDrop(db, itemID: "lamp_lesser", quantity: 1, workoutID: "owner-workout")
        }
        let store = SQLiteItemLogStore(database: database)
        let owner = try await store.itemLog(for: .owner).groups.flatMap(\.entries)
        let foreign = try await store.itemLog(for: other).groups.flatMap(\.entries)
        #expect(owner.first { $0.id == "lamp_lesser" }?.timesFound == 5)
        #expect(foreign.first { $0.id == "lamp_lesser" }?.timesFound == 4)
        #expect(owner.first { $0.id == "bread" }?.timesFound == 3)
    }

    @Test("A mixed shake counts once for each mix, and stays counted once it is drunk")
    func mixedShakesCount() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            for item: ItemID in ["creatine_salts", "whey_shake", "whey_lump"] {
                try bagAdjust(db, item: item, by: 5, at: Self.now, for: .owner)
            }
        }
        let mixer = SQLiteItemMixStore(database: database)
        func mix(_ first: ItemID, _ second: ItemID, id: String = UUID().uuidString) async throws {
            _ = try await mixer.mix(.init(requestID: id, firstItemID: first, secondItemID: second), at: Self.now, for: .owner)
        }
        let twice = UUID().uuidString
        try await mix("creatine_salts", "whey_shake", id: twice)
        // The same request again, a pair that makes nothing, and a shake this bag hasn't got.
        try await mix("creatine_salts", "whey_shake", id: twice)
        try await mix("creatine_salts", "whey_lump")
        try await mix("creatine_salts", "fortified_whey_shake")
        try await mix("creatine_salts", "whey_shake")
        try await mix("creatine_shake", "whey_lump")
        try await database.writer.write { db in
            try bagAdjust(db, item: "creatine_shake", by: -1, at: Self.now, for: .owner)
        }
        let entries = try await SQLiteItemLogStore(database: database).itemLog(for: .owner).groups.flatMap(\.entries)
        #expect(entries.filter(\.obtained).map { "\($0.id) \($0.timesFound)" }
            == ["creatine_shake 2", "fortified_creatine_shake 1"])
        let another = try await SQLiteItemLogStore(database: database).itemLog(for: UserID("another-player"))
        #expect(another.obtainedCount == 0)
    }

    @Test("The log opens mixing's places only while the server has mixing on", arguments: [true, false])
    func mixingSwitchOpensItsPlaces(_ on: Bool) async throws {
        let stores = SQLiteStoreSet(database: try .inMemory(), user: .owner, energyXPDeadlinePolicy: .default,
                                    mixingEnabled: on, refreshExerciseTemplates: { [] })
        let listed = try await stores.itemLog.itemLog(for: .owner).groups.flatMap(\.entries).map(\.id)
        #expect(listed.contains("creatine_shake") == on)
        #expect(listed.contains("whey_lump") == on)
        #expect(!listed.contains("preservation_potion"))
    }

    @Test("Each lifetime ledger is isolated from another player's grants")
    func allSourcesAreUserScoped() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("another-player")
        try await database.writer.write { db in
            try Self.insertWorkout(db, id: "foreign", for: other)
            let fight = try Self.insertFight(db, for: other)
            try Self.insertFightDrop(db, fightID: fight, itemID: "moor_cudgel", for: other)
            try Self.insertEquipmentDrop(db, itemID: "ironbound_barbell", slot: "weapon", workoutID: "foreign", for: other)
            try Self.insertEquipmentDiscovery(db, id: "foreign-discovery", itemID: "wood_axe", workoutID: "foreign", for: other)
            try Self.insertSessionDrop(db, itemID: "lamp_lesser", quantity: 2, workoutID: "foreign", for: other)
            let event = try Self.insertRandomEvent(db, sourceRef: "foreign", for: other)
            try Self.insertRandomEventReward(db, eventID: event, itemID: "willow_wreath", for: other)
            try Self.insertDiaryClaim(db, diary: "barbell", tier: "elite", items: [
                (id: "knurled_tabard", name: "Knurled Tabard", quantity: 1)
            ], for: other)
            try Self.insertSkillPet(db, skill: .chest, workoutID: "foreign", for: other)
        }
        let store = SQLiteItemLogStore(database: database)
        #expect(try await store.itemLog(for: .owner).obtainedCount == 0)
        #expect(try await store.itemLog(for: other).obtainedCount == 7)
    }

    @Test("Concurrent grants identify exactly one first find; foreign ownership and retries cannot change it")
    func concurrentFirstFindIsTransactional() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("another-player")
        try await database.writer.write { db in
            try Self.insertWorkout(db, id: "foreign-first", for: other)
            try Self.insertSessionDrop(db, itemID: "lamp_lesser", quantity: 1, workoutID: "foreign-first", for: other)
            for workout in ["first", "second"] {
                try Self.insertWorkout(db, id: workout)
                try Self.insertSessionDrop(db, itemID: "lamp_lesser", quantity: 1, workoutID: workout, opened: false)
            }
        }
        let store = SQLiteSessionDropStore(database: database)
        async let first = store.open(workoutID: "first", at: Self.now, for: .owner)
        async let second = store.open(workoutID: "second", at: Self.now, for: .owner)
        let results = try await (first, second)
        guard case .opened(let firstResponse) = results.0,
              case .opened(let secondResponse) = results.1 else {
            Issue.record("Both owned bundles must open")
            return
        }
        let responses = [firstResponse, secondResponse]
        #expect(responses.filter { $0.newItemIDs == ["lamp_lesser"] }.count == 1)
        #expect(responses.filter { $0.newItemIDs == [] }.count == 1)
        guard case .opened(let duplicate) = try await store.open(workoutID: "first", at: Self.now, for: .owner) else {
            Issue.record("Retry must return the existing open result")
            return
        }
        #expect(duplicate.duplicate)
        #expect(duplicate.newItemIDs == [])
    }

    @Test("A previous journey grant suppresses NEW even when that item is no longer in the bag")
    func firstFindReadsOtherLifetimeSources() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO journey_node_event
                    (user_id, region_id, leg, kind, spend_ordinal, item_id, quantity, occurred_at)
                VALUES (?, 'moor', 1, 'event', 1, 'lamp_standard', 1, 100)
                """, arguments: [UserID.owner.rawValue])
            try Self.insertWorkout(db, id: "mixed")
            try Self.insertSessionDrop(db, itemID: "lamp_lesser", quantity: 1, workoutID: "mixed", opened: false)
            try Self.insertSessionDrop(db, itemID: "lamp_standard", quantity: 1, workoutID: "mixed", opened: false)
        }
        guard case .opened(let response) = try await SQLiteSessionDropStore(database: database)
            .open(workoutID: "mixed", at: Self.now, for: .owner) else {
            Issue.record("Owned bundle must open")
            return
        }
        #expect(response.newItemIDs == ["lamp_lesser"])
    }

    @Test("A first hidden item opens as new although the log hid it until then; a second does not, nor does an item with no place in the log")
    func firstFindOfAHiddenSlotIsNew() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("another-player")
        try await database.writer.write { db in
            // Someone else's potion is not the owner's first find.
            try Self.insertWorkout(db, id: "foreign", for: other)
            try Self.insertSessionDrop(db, itemID: "preservation_potion", quantity: 1, workoutID: "foreign", for: other)
            // Bags won while the potion still dropped, opened now that it does not.
            for (workout, items) in [("first", ["lamp_lesser", "preservation_potion"]), ("second", ["preservation_potion"]),
                                     ("ingredient", ["whey_shake"]), ("unlogged", ["coins"])] {
                try Self.insertWorkout(db, id: workout)
                for item in items { try Self.insertSessionDrop(db, itemID: item, quantity: 1, workoutID: workout, opened: false) }
            }
        }
        let store = SQLiteSessionDropStore(database: database)
        for (workout, items, new) in [("first", ["lamp_lesser", "preservation_potion"], ["lamp_lesser", "preservation_potion"]),
                                      ("second", ["preservation_potion"], []), ("ingredient", ["whey_shake"], ["whey_shake"]),
                                      ("unlogged", ["coins"], [])] {
            guard case .opened(let reply) = try await store.open(workoutID: workout, at: Self.now, for: .owner) else {
                Issue.record("Owned bundle must open")
                return
            }
            #expect(reply.items.map(\.itemID) == items)
            #expect(reply.newItemIDs == new, "\(workout)")
        }
        let log = try await SQLiteItemLogStore(database: database).itemLog(for: .owner)
        #expect(log.groups.flatMap(\.entries).first { $0.id == "preservation_potion" }?.timesFound == 2)
        #expect(log.groups.flatMap(\.entries).first { $0.id == "whey_shake" }?.timesFound == 1)
    }

    @Test("Corrupt unrelated lifetime evidence omits first-find metadata without blocking the grant")
    func unknownFirstFindStillGrants() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try Self.insertWorkout(db, id: "valid-grant")
            try Self.insertSessionDrop(db, itemID: "lamp_lesser", quantity: 1, workoutID: "valid-grant", opened: false)
            try Self.insertDiaryClaim(db, diary: "barbell", tier: "easy", items: [])
            try db.execute(sql: "UPDATE diary_reward_claim SET items_json = 'invalid-json' WHERE user_id = ?",
                           arguments: [UserID.owner.rawValue])
        }
        guard case .opened(let response) = try await SQLiteSessionDropStore(database: database)
            .open(workoutID: "valid-grant", at: Self.now, for: .owner) else {
            Issue.record("Unrelated invalid JSON must not block a valid grant")
            return
        }
        #expect(response.newItemIDs == nil)
        let quantity = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = 'lamp_lesser'",
                             arguments: [UserID.owner.rawValue])
        }
        #expect(quantity == 1)
    }

    @Test("Nothing obtained yet reports zero throughout, every group still present")
    func emptyLedgerReadsAllZero() async throws {
        let database = try IronroadDatabase.inMemory()
        let payload = try await SQLiteItemLogStore(database: database).itemLog(for: .owner)
        #expect(payload.obtainedCount == 0)
        // Every slot but the ones that stay hidden until found.
        #expect(payload.totalCount == ItemLogCatalogue.all.filter { !$0.hiddenUntilFound }.count)
        #expect(payload.totalCount < ItemLogCatalogue.all.count)
        #expect(payload.groups.allSatisfy { $0.obtainedCount == 0 })
    }
}

private extension ItemLogEntryPayload {
    /// Test-only convenience: the payload only carries `id`, not the
    /// catalogue's own `petSkill`, so a pet row is looked up back through
    /// the catalogue when a test wants to assert by skill rather than by id.
    var petSkillRawValue: String? {
        ItemLogCatalogue.slot(withID: id)?.petSkill?.rawValue
    }
}
