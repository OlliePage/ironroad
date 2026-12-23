import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// `it-potions`: a creatine shake or a Bonus XP Potion leaves one boost
/// waiting, and the next newly scored workout with any lifting XP spends it.
@Suite("Drinking a creatine shake or a potion")
struct SQLiteItemDrinkStoreTests {
    /// The activity fixtures' own start, so that a Health record falls between the workouts.
    private let date = t0
    private var now: Date { date.addingTimeInterval(3 * 86_400) }
    private let other = try! UserID("drink-other")
    private let shake: ItemID = "creatine_shake"

    // MARK: - Drinking

    @Test("A drink takes one from the bag and leaves one boost waiting",
          arguments: ["creatine_shake", "fortified_creatine_shake", "bonus_xp_potion"] as [ItemID])
    func drinkTakesOne(item: ItemID) async throws {
        let database = try IronroadDatabase.inMemory()
        try await give(database, [item: 2, "whey_shake": 1])
        guard case .drunk(let reply) = try await drink(database, item) else { Issue.record("Drink refused"); return }
        #expect(reply == ItemDrinkResponse(bag: try await bag(database), itemID: item,
                                           message: try #require(ItemDrinking.message(for: item)), duplicate: false))
        #expect(Set(reply.bag.stacks) == [ItemStack(itemID: item, quantity: 1), ItemStack(itemID: "whey_shake", quantity: 1)])
        #expect(reply.bag.waitingDrinks == [item])
        #expect(try await waiting(database) == 1)
    }

    @Test("Each player's bag names their own waiting drink, from the drink until the workout that uses it")
    func bagNamesWhatWaits() async throws {
        let database = try IronroadDatabase.inMemory()
        for user in [UserID.owner, other] { try await give(database, [shake: 1, "fortified_creatine_shake": 1], user: user) }
        #expect(try await bag(database).waitingDrinks.isEmpty)
        _ = try await drink(database)
        #expect(try await bag(database).waitingDrinks == [shake])
        #expect(try await bag(database, user: other).waitingDrinks.isEmpty)
        _ = try await drink(database, "fortified_creatine_shake", user: other)

        try await score(database, bench("w1"))
        #expect(try await bag(database).waitingDrinks.isEmpty)
        #expect(try await bag(database, user: other).waitingDrinks == ["fortified_creatine_shake"])
        try await score(database, bench("w2"), user: other)
        #expect(try await bag(database, user: other).waitingDrinks.isEmpty)
    }

    @Test("Answers saved while a boost waits, the drink's own included, keep the fields they always had")
    func savedAnswersDoNotChange() async throws {
        let database = try IronroadDatabase.inMemory()
        try await give(database, [shake: 1, "whey_shake": 1])
        _ = try await drink(database)
        let drunk = try await saved(database, "SELECT response_json FROM item_drink_operation")
        #expect(drunk == #"{"bag":{"coins":0,"stacks":[{"itemID":"whey_shake","quantity":1}],"worn":[]},"duplicate":false,"itemID":"creatine_shake","#
            + #""message":"You drink the creatine shake. Your next lifting XP is 10% higher."}"#)

        // The mix and the fight answer with a bag that knows, and still save one that does not say.
        try await give(database, ["creatine_salts": 1])
        let mix = ItemMixRequest(requestID: UUID().uuidString, firstItemID: "creatine_salts", secondItemID: "whey_shake")
        guard case .mixed(let mixed) = try await SQLiteItemMixStore(database: database).mix(mix, at: date, for: .owner) else {
            Issue.record("Mix refused"); return
        }
        let fights = SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database))
        let fight = try await SQLiteFightStoreTests.playFight(to: .won, in: fights)
        guard case .accepted(let result) = try await SQLiteFightStoreTests.submit(fight, to: fights) else {
            Issue.record("Fight refused"); return
        }
        for (bag, sql) in [(mixed.bag, "SELECT response_json FROM item_mix_operation"), (result.bag, "SELECT result_json FROM fight")] {
            #expect(bag.waitingDrinks == [shake])
            let json = try await saved(database, sql)
            let answer = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
            #expect(Set(try #require(answer["bag"] as? [String: Any]).keys) == ["stacks", "worn", "coins"])
        }
    }

    @Test("While a boost is waiting nothing else can be drunk, and none is used up", arguments: ["creatine_shake", "bonus_xp_potion"] as [ItemID])
    func oneBoostWaitsAtATime(first: ItemID) async throws {
        let database = try IronroadDatabase.inMemory()
        try await give(database, [shake: 2, "fortified_creatine_shake": 1, "bonus_xp_potion": 2])
        _ = try await drink(database, first)
        let before = try await rows(database, "bag_item", "item_drink_operation")
        for item in [shake, "fortified_creatine_shake", "bonus_xp_potion"] {
            #expect(try await drink(database, item) == .alreadyWaiting(first))
        }
        #expect(try await rows(database, "bag_item", "item_drink_operation") == before)
    }

    @Test("A retry repeats the stored answer with today's bag, and never leaves a second boost, even once the first is spent")
    func retry() async throws {
        let database = try IronroadDatabase.inMemory()
        try await give(database, [shake: 3])
        let id = UUID().uuidString
        guard case .drunk(let first) = try await drink(database, id: id) else { Issue.record("Drink refused"); return }
        try await give(database, ["whey_lump": 1])
        // Upper or lower case, it is the same request.
        guard case .drunk(let again) = try await drink(database, id: id.lowercased()) else { Issue.record("Retry refused"); return }
        #expect(again == ItemDrinkResponse(bag: try await bag(database), itemID: shake, message: first.message, duplicate: true))
        #expect(try await drink(database, "fortified_creatine_shake", id: id) == .requestConflict)
        #expect(try await held(database, shake) == 2)

        try await score(database, bench("w1"))
        guard case .drunk(let late) = try await drink(database, id: id) else { Issue.record("Late retry refused"); return }
        #expect(late.duplicate)
        #expect(try await held(database, shake) == 2)
        #expect(try await waiting(database) == 0)
    }

    @Test("Anything with no effect on record is refused and kept, the plain Whey Shake included",
          arguments: ["whey_shake", "fortified_whey_shake", "whey_lump", "creatine_salts", "preservation_potion", "no_such_item"] as [ItemID])
    func noEffectIsRefused(item: ItemID) async throws {
        let database = try IronroadDatabase.inMemory()
        try await give(database, [item: 1])
        let before = try await rows(database, "bag_item")
        #expect(try await drink(database, item) == .noEffect)
        #expect(try await rows(database, "bag_item") == before)
        #expect(try await rows(database, "item_drink_operation").isEmpty)
    }

    @Test("A shake that is not in the bag cannot be drunk, whether or not a boost is waiting")
    func noneHeld() async throws {
        let database = try IronroadDatabase.inMemory()
        #expect(try await drink(database) == .notHeld)
        #expect(try await rows(database, "item_drink_operation").isEmpty)
        try await give(database, [shake: 1])
        _ = try await drink(database)
        #expect(try await drink(database) == .notHeld)
        #expect(try await rows(database, "item_drink_operation").count == 1)
    }

    @Test("A request without a proper id is thrown out")
    func malformedRequest() async throws {
        let database = try IronroadDatabase.inMemory()
        try await give(database, [shake: 1])
        await #expect(throws: SQLiteItemDrinkStoreError.self) { try await drink(database, id: "not-a-uuid") }
        #expect(try await held(database, shake) == 1)
    }

    @Test("Two taps at once use one shake, whether they are one request or two", arguments: [true, false])
    func concurrentDrinks(sameRequest: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        try await give(database, [shake: 5])
        let ids = sameRequest ? Array(repeating: UUID().uuidString, count: 2) : (0..<2).map { _ in UUID().uuidString }
        async let first = drink(database, id: ids[0])
        async let second = drink(database, id: ids[1])
        let results = try await [first, second]
        let replies = results.compactMap { if case .drunk(let reply) = $0 { reply } else { nil } }
        #expect(replies.filter { !$0.duplicate }.count == 1)
        #expect(sameRequest ? replies.filter(\.duplicate).count == 1 : results.contains(.alreadyWaiting(shake)))
        #expect(try await held(database, shake) == 4)
        #expect(try await waiting(database) == 1)
    }

    @Test("If the drink cannot be saved, the shake stays in the bag")
    func rollback() async throws {
        let database = try IronroadDatabase.inMemory()
        try await give(database, [shake: 1])
        try await database.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER refuse_drink BEFORE INSERT ON item_drink_operation BEGIN SELECT RAISE(ABORT, 'fixture'); END")
        }
        let id = UUID().uuidString
        await #expect(throws: (any Error).self) { try await drink(database, id: id) }
        #expect(try await held(database, shake) == 1)
        try await database.writer.write { db in try db.execute(sql: "DROP TRIGGER refuse_drink") }
        guard case .drunk(let reply) = try await drink(database, id: id) else { Issue.record("Second try refused"); return }
        #expect(!reply.duplicate)
    }

    @Test("Drinking touches the bag and its own receipt only: no XP, loot, Kinetics or decay")
    func noSideEffects() async throws {
        let database = try IronroadDatabase.inMemory()
        try await give(database, [shake: 1])
        try await score(database, bench("w1"))
        let tables = try await database.writer.read { db in
            try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master WHERE type = 'table'
                  AND name NOT IN ('bag_item', 'item_drink_operation', 'sqlite_sequence') ORDER BY name
                """)
        }
        let before = try await snapshot(database, tables)
        guard case .drunk = try await drink(database) else { Issue.record("Drink refused"); return }
        #expect(try await snapshot(database, tables) == before)
    }

    // MARK: - The award that spends it

    @Test("The next workout earns a tenth more and the one after earns its usual XP")
    func nextAwardOnly() async throws {
        let (database, plain) = (try IronroadDatabase.inMemory(), try IronroadDatabase.inMemory())
        try await give(database, [shake: 2])
        _ = try await drink(database)
        for database in [database, plain] {
            try await score(database, bench("w1"))
            try await score(database, bench("w2", after: 1))
        }
        let expected = try await xp(plain, "w1")
        #expect(Set(expected.keys) == ["chest", "triceps"])
        try await expectXP(database, "w1", expected.mapValues { $0 * 1.1 })
        try await expectXP(database, "w2", try await xp(plain, "w2"))
        // The boost is gone, so the next shake can be drunk.
        guard case .drunk(let next) = try await drink(database) else { Issue.record("Next drink refused"); return }
        #expect(!next.duplicate && next.bag.stacks.isEmpty)
    }

    @Test("No workout is doubled twice: the first one back uses a shake, and leaves a potion waiting for the next", arguments: [
        ("creatine_shake", 2.2, 0, 1), ("bonus_xp_potion", 2, 1, 2)
    ] as [(ItemID, Double, Int, Double)])
    func aPotionWaitsOutAComeback(item: ItemID, back: Double, left: Int, next: Double) async throws {
        let (database, plain) = (try IronroadDatabase.inMemory(), try IronroadDatabase.inMemory())
        try await SQLiteComebackStore(database: database).configure(enabled: true, at: date.addingTimeInterval(-60 * 86_400))
        for database in [database, plain] { try await score(database, bench("before", after: -8)) }
        try await give(database, [item: 1])
        _ = try await drink(database, item)
        for database in [database, plain] { try await score(database, bench("w1")) }
        #expect(try await waiting(database) == left)
        for database in [database, plain] { try await score(database, bench("w2", after: 1)) }
        #expect(try await waiting(database) == 0)
        try await expectXP(database, "w1", try await xp(plain, "w1").mapValues { $0 * back })
        try await expectXP(database, "w2", try await xp(plain, "w2").mapValues { $0 * next })
    }

    @Test("History, sets, the receipt and every later replay agree on the boosted award, and its rowing is not boosted")
    func boostedAwardIsTheSameEverywhere() async throws {
        let (database, plain) = (try IronroadDatabase.inMemory(), try IronroadDatabase.inMemory())
        try await give(database, [shake: 1])
        _ = try await drink(database)
        let workout = hevy("w1", [benchPress(), rowing])
        for database in [database, plain] { try await score(database, workout, version: .current) }

        let (boosted, ordinary) = (try await xp(database, "w1"), try await xp(plain, "w1"))
        try await expectXP(database, "w1", ordinary.mapValues { $0 * 1.1 })
        let row = "activity-hevy-w1-1"
        #expect(try await xp(plain, row).isEmpty == false)
        #expect(try await xp(database, row) == xp(plain, row))
        let shown = try #require(try await SQLiteWorkoutHistoryStore(database: database).workout(id: "w1", for: .owner))
        #expect(abs(shown.totalXP - boosted.values.reduce(0, +)) < 1e-8)
        let sets = try await database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM workout_set_xp WHERE workout_id = 'w1'") ?? 0
        }
        #expect(abs(sets - boosted.values.reduce(0, +)) < 1e-8)
        // The receipt names the boost, and says nothing where there was none.
        #expect(try await receiptDrinkMultiplier(database) == 1.1)
        #expect(try await receiptDrinkMultiplier(plain) == nil)

        try await replay(database)
        #expect(try await xp(database, "w1") == boosted)
        #expect(try await xp(database, row) == xp(plain, row))
    }

    enum NotAnAward: CaseIterable { case healthActivity, legacyHealthAward, lamp, edit, rescore, rowingOnly, nothingScored, switchedOff, otherPlayer }

    @Test("Nothing but a new workout with lifting XP uses the boost, and none of the others is paid it", arguments: NotAnAward.allCases)
    func whatCannotSpendIt(source: NotAnAward) async throws {
        let (database, plain) = (try IronroadDatabase.inMemory(), try IronroadDatabase.inMemory())
        try await give(database, [shake: 1])
        for database in [database, plain] { try await score(database, bench("old", after: -7)) }
        _ = try await drink(database)
        for database in [database, plain] {
            switch source {
            case .healthActivity:
                try arrive(healthRow(), database, mixingEnabled: true)
            case .legacyHealthAward:
                let source = HealthSessionTestSupport.endurance
                let request = DerivedAwardRequest(awardID: "derived", source: source.id, skill: .endurance, xp: 500, occurredAt: date, formulaVersion: 1)
                _ = try await SQLiteDerivedAwardStore(database: database, mixingEnabled: true, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 },
                                                      pilotDropRoll: { 0.999 }).record(request, source: source, receivedAt: date, for: .owner)
            case .lamp:
                try await give(database, ["lamp_standard": 1])
                let request = LampSpendRequest(requestID: "lamp-11111111-1111-4111-8111-111111111111", itemID: "lamp_standard", skill: .chest, quantity: 1)
                guard case .recorded = try await SQLiteLampStore(database: database).spend(request, at: date, for: .owner) else {
                    Issue.record("Lamp refused"); return
                }
            case .edit:
                #expect(try await processor(database, bench("old", after: -7, reps: 9))
                    .reingest(workoutID: "old", causeKey: "edit", at: now) != nil)
            case .rescore:
                try await replay(database)
            case .rowingOnly:
                try await score(database, hevy("rows", [rowing]), version: .current)
            case .nothingScored:
                try await score(database, blank("blank"))
                // Corrected later, it earns XP, but it is not a new workout.
                _ = try await processor(database, bench("blank")).reingest(workoutID: "blank", causeKey: "edit", at: now)
            case .switchedOff:
                try await score(database, bench("w0"), mixingEnabled: false)
            case .otherPlayer:
                try await score(database, bench("w0"), user: other)
            }
        }
        #expect(try await waiting(database) == 1)
        #expect(try await snapshot(database, ["xp_event"]) == snapshot(plain, ["xp_event"]))

        for database in [database, plain] { try await score(database, bench("w1", after: 1)) }
        #expect(try await waiting(database) == 0)
        try await expectXP(database, "w1", try await xp(plain, "w1").mapValues { $0 * 1.1 })
    }

    @Test("A row recorded after the drink pays its muscles their usual XP, so the line promises a tenth on lifting XP and nothing wider")
    func lineAfterADrinkIsTrueOfARow() async throws {
        let (database, plain) = (try IronroadDatabase.inMemory(), try IronroadDatabase.inMemory())
        try await give(database, [shake: 1])
        guard case .drunk(let reply) = try await drink(database) else { Issue.record("Drink refused"); return }
        for database in [database, plain] { try arrive(healthRow(), database, mixingEnabled: true) }
        let usual = try await xp(plain, "activity-health-a")
        #expect(Set(usual.keys).isSuperset(of: ["back", "core", "hamstrings"]))
        #expect(try await xp(database, "activity-health-a") == usual)
        #expect(try await waiting(database) == 1)
        #expect(reply.message == "You drink the creatine shake. Your next lifting XP is 10% higher.")
    }

    @Test("A workout that fails halfway leaves the boost waiting, and its retry is paid it once",
          arguments: [SQLiteInitialScoreFailpoint.afterEventShell, .afterEnergyHistory])
    func failedAwardKeepsTheBoost(failpoint: SQLiteInitialScoreFailpoint) async throws {
        let (database, plain) = (try IronroadDatabase.inMemory(), try IronroadDatabase.inMemory())
        try await give(database, [shake: 1])
        _ = try await drink(database)
        let failing = SQLiteWorkoutScoreStore(
            database: database, bodyMassResolver: { _, _, _ in 80 }, now: { now }, user: .owner,
            eventIDGenerator: { "evt_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" }, initialScoreFailpoint: failpoint,
            mixingEnabled: true, pilotDropRoll: { 0.999 })
        await #expect(throws: SQLiteInitialScoreInjectedFailure.self) {
            try await processor(database, bench("w1"), store: failing).process(workoutID: "w1")
        }
        #expect(try await waiting(database) == 1)
        #expect(try await rows(database, "item_drink_source").isEmpty)

        for database in [database, plain] { try await score(database, bench("w1")) }
        // Hevy delivers the same workout again.
        await #expect(throws: DuplicateXPAppend.self) { try await score(database, bench("w1")) }
        #expect(try await rows(database, "item_drink_source").count == 1)
        try await expectXP(database, "w1", try await xp(plain, "w1").mapValues { $0 * 1.1 })
    }

    @Test("A restart between the drink and the workout loses nothing and pays once")
    func restartBetweenDrinkAndAward() async throws {
        let path = NSTemporaryDirectory() + "drink-\(UUID().uuidString).sqlite"
        defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) } }
        let id = UUID().uuidString
        let before = try IronroadDatabase(path: path)
        try await give(before, [shake: 1])
        _ = try await drink(before, id: id)
        try before.writer.close()

        let (after, plain) = (try IronroadDatabase(path: path), try IronroadDatabase.inMemory())
        #expect(try await waiting(after) == 1)
        guard case .drunk(let again) = try await drink(after, id: id) else { Issue.record("Retry refused"); return }
        #expect(again.duplicate)
        for database in [after, plain] {
            try await score(database, bench("w1"))
            try await score(database, bench("w2", after: 1))
        }
        try await expectXP(after, "w1", try await xp(plain, "w1").mapValues { $0 * 1.1 })
        try await expectXP(after, "w2", try await xp(plain, "w2"))
    }

    @Test("Two workouts arriving together: exactly one is paid the boost")
    func twoWorkoutsTogether() async throws {
        let (database, plain) = (try IronroadDatabase.inMemory(), try IronroadDatabase.inMemory())
        try await give(database, [shake: 1])
        _ = try await drink(database)
        async let first: Void = score(database, bench("w1"))
        async let second: Void = score(database, bench("w2", after: 1))
        _ = try await (first, second)
        for (id, after) in [("w1", 0.0), ("w2", 1)] { try await score(plain, bench(id, after: after)) }

        let paid = try await rows(database, "item_drink_source").map { $0["workout_id"] as String }
        #expect(paid.count == 1)
        for id in ["w1", "w2"] {
            try await expectXP(database, id, try await xp(plain, id).mapValues { $0 * (paid.contains(id) ? 1.1 : 1) })
        }
    }

    @Test("Each player's boost is their own")
    func scopedByUser() async throws {
        let (database, plain) = (try IronroadDatabase.inMemory(), try IronroadDatabase.inMemory())
        for user in [UserID.owner, other] { try await give(database, [shake: 1], user: user) }
        // The same request id from two players is two drinks.
        let id = UUID().uuidString
        for user in [UserID.owner, other] {
            guard case .drunk(let reply) = try await drink(database, id: id, user: user) else { Issue.record("Drink refused"); return }
            #expect(!reply.duplicate)
        }
        for database in [database, plain] { for user in [other, .owner] { try await score(database, bench("w-\(user.rawValue)"), user: user) } }
        #expect(try await rows(database, "item_drink_source").map { $0["user_id"] as String }.sorted() == ["drink-other", "owner"])
        for user in [UserID.owner, other] {
            let id = "w-\(user.rawValue)"
            try await expectXP(database, id, try await xp(plain, id, user: user).mapValues { $0 * 1.1 }, user: user)
        }
    }

    @Test("Correcting the workout that used the boost keeps it; removing the workout does not hand it back")
    func correctionsAndDeletion() async throws {
        let (database, plain) = (try IronroadDatabase.inMemory(), try IronroadDatabase.inMemory())
        try await give(database, [shake: 2])
        _ = try await drink(database)
        for database in [database, plain] { try await score(database, bench("w1")) }

        // Down to nothing that scores, then back up: still the same award.
        for (step, edit) in [blank("w1"), bench("w1", reps: 9)].enumerated() {
            for database in [database, plain] {
                _ = try await processor(database, edit).reingest(workoutID: "w1", causeKey: "edit-\(step)", at: now)
            }
            try await expectXP(database, "w1", try await xp(plain, "w1").mapValues { $0 * 1.1 })
            #expect(try await waiting(database) == 0)
        }

        for database in [database, plain] {
            #expect(try await processor(database, bench("w1")).markDeleted(workoutID: "w1", causeKey: "delete", at: now) != nil)
        }
        #expect(try await xp(database, "w1").isEmpty)
        #expect(try await waiting(database) == 0)
        #expect(try await held(database, shake) == 1)
        for database in [database, plain] { try await score(database, bench("w2", after: 1)) }
        try await expectXP(database, "w2", try await xp(plain, "w2"))
    }

    @Test("The Log names the drink a workout used and what it was paid, and nothing on any other workout")
    func logNamesTheDrink() async throws {
        let (database, plain) = (try IronroadDatabase.inMemory(), try IronroadDatabase.inMemory())
        try await give(database, [shake: 3])
        _ = try await drink(database)
        for database in [database, plain] {
            try await score(database, bench("w1"))
            try await score(database, bench("w2", after: 1))
        }
        // Kept from another day's rule, the factor shown is the one this workout was paid.
        _ = try await drink(database)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE item_drink_operation SET factor = 1.25 WHERE request_id NOT IN (SELECT request_id FROM item_drink_source)")
        }
        try await score(database, bench("w3", after: 2))

        let expected: [String: [WorkoutDrinkPayload]?] = [
            "w1": [WorkoutDrinkPayload(itemID: shake, multiplier: 1.1)], "w2": nil,
            "w3": [WorkoutDrinkPayload(itemID: shake, multiplier: 1.25)]]
        for (id, drinks) in expected { #expect(try await logged(database, id) == [drinks, drinks, drinks], "\(id)") }

        // Those scored before originals were stored are read from their live rows.
        try await forgetOriginals(database)
        for (id, drinks) in expected { #expect(try await logged(database, id) == [drinks, drinks, nil], "\(id)") }
        #expect(try await logged(plain, "w1") == [nil, nil, nil])

        // An award kept without its exercises says it too.
        _ = try await drink(database)
        try await SQLiteSkillXPStore(database: database).append(workoutID: "bare", xpBySkill: [.chest: 250], kind: .earned,
                                                                occurredAt: date, for: .owner)
        try await database.writer.write { db in try spendWaitingDrink(on: "bare", in: db, for: .owner) }
        #expect(try await logged(database, "bare") == [expected["w1"]!, expected["w1"]!, nil])
    }

    enum LaterChange: CaseIterable { case edit, editToNothing, rescore, switchOff }

    @Test("The Log's line outlives an edit, a rescore and the switch, whichever way the workout is read", arguments: LaterChange.allCases)
    func logKeepsItsLine(change: LaterChange) async throws {
        let database = try IronroadDatabase.inMemory()
        try await give(database, [shake: 1])
        _ = try await drink(database)
        try await score(database, bench("w1"))
        switch change {
        case .edit:
            _ = try await processor(database, bench("w1", reps: 9)).reingest(workoutID: "w1", causeKey: "edit", at: now)
        case .editToNothing:
            _ = try await processor(database, blank("w1")).reingest(workoutID: "w1", causeKey: "edit", at: now)
        case .rescore:
            try await replay(database)
        case .switchOff:
            try await score(database, bench("w2", after: 1), mixingEnabled: false)
            _ = try await processor(database, bench("w1", reps: 9), mixingEnabled: false).reingest(workoutID: "w1", causeKey: "edit", at: now)
        }
        let used = [WorkoutDrinkPayload(itemID: shake, multiplier: 1.1)]
        #expect(try await logged(database, "w1") == [used, used, used])
        try await forgetOriginals(database)
        #expect(try await logged(database, "w1") == [used, used, nil])
    }

    @Test("A removed workout keeps the line on its preserved original")
    func removedWorkoutKeepsItsLine() async throws {
        let database = try IronroadDatabase.inMemory()
        try await give(database, [shake: 1])
        _ = try await drink(database)
        try await score(database, bench("w1"))
        #expect(try await processor(database, bench("w1")).markDeleted(workoutID: "w1", causeKey: "delete", at: now) != nil)
        #expect(try await logged(database, "w1") == [nil, nil, [WorkoutDrinkPayload(itemID: shake, multiplier: 1.1)]])
    }

    @Test("Another player's drink never shows in this player's bag or Log, even against the same workout id")
    func otherPlayersDrinkStaysTheirs() async throws {
        let database = try IronroadDatabase.inMemory()
        try await score(database, bench("w1"))
        try await database.writer.write { db in
            for request in ["used", "waiting"] {
                try db.execute(sql: """
                    INSERT INTO item_drink_operation (user_id, request_id, item_id, factor, response_json, drunk_at)
                    VALUES (?, ?, 'creatine_shake', 1.1, '{}', 0)
                    """, arguments: [other.rawValue, request])
            }
            try db.execute(sql: "INSERT INTO item_drink_source (user_id, workout_id, request_id, factor) VALUES (?, 'w1', 'used', 1.1)",
                           arguments: [other.rawValue])
        }
        #expect(try await bag(database).waitingDrinks.isEmpty)
        #expect(try await bag(database, user: other).waitingDrinks == [shake])
        #expect(try await logged(database, "w1") == [nil, nil, nil])
        try await forgetOriginals(database)
        #expect(try await logged(database, "w1") == [nil, nil, nil])
    }

    @Test("On a database from before drinking, the bag and the Log read as they did")
    func olderSchema() async throws {
        let database = try IronroadDatabase.inMemory()
        try await give(database, [shake: 1])
        try await score(database, bench("w1"))
        try await database.writer.write { db in try db.execute(sql: "DROP TABLE item_drink_source; DROP TABLE item_drink_operation") }
        #expect(try await bag(database) == BagPayload(stacks: [ItemStack(itemID: shake, quantity: 1)], worn: [], coins: 0))
        #expect(try await logged(database, "w1") == [nil, nil, nil])
        #expect(try await SQLiteWorkoutHistoryStore(database: database).recentWorkouts(limit: 10, for: .owner).map(\.id) == ["w1"])
    }

    @Test("Arrival decides, not the clock: a workout finished before the drink but scored after it is paid the boost")
    func lateArrival() async throws {
        let (database, plain) = (try IronroadDatabase.inMemory(), try IronroadDatabase.inMemory())
        try await give(database, [shake: 1])
        for database in [database, plain] { try await score(database, bench("later", after: 2)) }
        _ = try await drink(database)
        for database in [database, plain] { try await score(database, bench("earlier", after: -2)) }
        try await expectXP(database, "earlier", try await xp(plain, "earlier").mapValues { $0 * 1.1 })
        try await expectXP(database, "later", try await xp(plain, "later"))
    }

    @Test("A paid boost cannot be moved, changed or paid twice")
    func paidBoostIsFixed() async throws {
        let database = try IronroadDatabase.inMemory()
        try await give(database, [shake: 1])
        _ = try await drink(database)
        try await score(database, bench("w1"))
        for sql in ["UPDATE item_drink_source SET factor = 2", "UPDATE item_drink_source SET workout_id = 'w2'",
                    "INSERT INTO item_drink_source SELECT user_id, 'w2', request_id, factor FROM item_drink_source",
                    "INSERT INTO item_drink_source SELECT user_id, workout_id, 'another', factor FROM item_drink_source"] {
            await #expect(throws: DatabaseError.self, "\(sql)") { try await database.writer.write { try $0.execute(sql: sql) } }
        }
    }

    // MARK: - Helpers

    private func drink(_ database: IronroadDatabase, _ item: ItemID = "creatine_shake", id: String = UUID().uuidString,
                       user: UserID = .owner) async throws -> ItemDrinkResult {
        try await SQLiteItemDrinkStore(database: database).drink(ItemDrinkRequest(requestID: id, itemID: item), at: date, for: user)
    }

    private func give(_ database: IronroadDatabase, _ items: [ItemID: Int], user: UserID = .owner) async throws {
        try await database.writer.write { db in
            for (item, quantity) in items { try bagAdjust(db, item: item, by: quantity, at: date, for: user) }
        }
    }

    private func bag(_ database: IronroadDatabase, user: UserID = .owner) async throws -> BagPayload {
        try await database.writer.read { db in try bagReadBag(db, for: user) }
    }

    private func held(_ database: IronroadDatabase, _ item: ItemID) async throws -> Int {
        try await bag(database).stacks.first { $0.itemID == item }?.quantity ?? 0
    }

    /// Drinks no workout has used yet. The owner's bag always says the same.
    private func waiting(_ database: IronroadDatabase) async throws -> Int {
        let count = try await rows(database, "item_drink_operation").count - rows(database, "item_drink_source").count
        #expect(try await bag(database).waitingDrinks.count == count)
        return count
    }

    /// What a workout's Log row, its page and its preserved original say it used.
    private func logged(_ database: IronroadDatabase, _ id: String) async throws -> [[WorkoutDrinkPayload]?] {
        let log = SQLiteWorkoutHistoryStore(database: database)
        return [try await log.recentWorkouts(limit: 10, for: .owner).first { $0.id == id }?.drinks,
                try await log.workout(id: id, for: .owner)?.drinks,
                try await log.workout(id: id, frozenOriginal: true, for: .owner)?.drinks]
    }

    private func forgetOriginals(_ database: IronroadDatabase) async throws {
        try await database.writer.write { db in
            for table in ["energy_history_adjustment", "energy_history_origin_amount", "energy_history_source"] {
                try db.execute(sql: "DELETE FROM \(table)")
            }
        }
    }

    private func saved(_ database: IronroadDatabase, _ sql: String) async throws -> String {
        try #require(try await database.writer.read { db in try String.fetchOne(db, sql: sql) })
    }

    private func rows(_ database: IronroadDatabase, _ tables: String...) async throws -> [SQLiteTestRowSnapshot] {
        try await database.writer.read { db in
            try tables.flatMap { try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY 1, 2, 3") }
        }
    }

    /// Every row but its own number, so two databases can be compared.
    private func snapshot(_ database: IronroadDatabase, _ tables: [String]) async throws -> [String: [String]] {
        try await database.writer.read { db in
            try tables.reduce(into: [:]) { result, table in
                let columns = try db.columns(in: table).map(\.name).filter { $0 != "id" }.map { "quote(\"\($0)\")" }
                result[table] = try String.fetchAll(db, sql: "SELECT \(columns.joined(separator: " || ',' || ")) FROM \"\(table)\" ORDER BY 1")
            }
        }
    }

    private func xp(_ database: IronroadDatabase, _ workoutID: String, user: UserID = .owner) async throws -> [String: Double] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT skill, xp FROM xp_event WHERE user_id = ? AND workout_id = ? AND kind = 'earned'",
                             arguments: [user.rawValue, workoutID])
                .reduce(into: [:]) { $0[$1["skill"] as String] = $1["xp"] as Double }
        }
    }

    private func expectXP(_ database: IronroadDatabase, _ workoutID: String, _ expected: [String: Double], user: UserID = .owner,
                          sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let actual = try await xp(database, workoutID, user: user)
        #expect(Set(actual.keys) == Set(expected.keys), sourceLocation: sourceLocation)
        for (skill, amount) in expected {
            #expect(abs((actual[skill] ?? .nan) - amount) < 1e-8, "\(workoutID) \(skill): expected \(amount), got \(String(describing: actual[skill]))",
                    sourceLocation: sourceLocation)
        }
    }

    private func receiptDrinkMultiplier(_ database: IronroadDatabase) async throws -> Double? {
        let stored = try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT calculation_context_json FROM workout_calculation_receipt WHERE workout_id = 'w1'")
        }
        let json = try #require(stored)
        let context = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        return context["drink_multiplier"] as? Double
    }

    private func replay(_ database: IronroadDatabase) async throws {
        _ = try await database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: now, in: db, for: .owner, bodyMassResolver: { _, _, _ in 80 })
        }
    }

    private func hevy(_ id: String, _ exercises: [HevyExercise], after days: Double = 0) -> HevyWorkout {
        let end = date.addingTimeInterval(days * 86_400)
        let formatter = ISO8601DateFormatter()
        return HevyWorkout(id: id, title: "Fixture", startTime: formatter.string(from: end.addingTimeInterval(-3_600)),
                           endTime: formatter.string(from: end), exercises: exercises)
    }

    private func benchPress(reps: Double = 5) -> HevyExercise {
        HevyExercise(title: "Barbell Bench Press", exerciseTemplateID: "bench",
                     sets: [HevySet(type: .normal, weightKg: 100, reps: reps), HevySet(type: .normal, weightKg: 90, reps: reps)])
    }

    private var rowing: HevyExercise {
        HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42",
                     sets: [HevySet(type: .normal, distanceMeters: 1_000, durationSeconds: 300)])
    }

    private func bench(_ id: String, after days: Double = 0, reps: Double = 5) -> HevyWorkout {
        hevy(id, [benchPress(reps: reps)], after: days)
    }

    /// A set of a kind Hevy has not told us about earns nothing.
    private func blank(_ id: String) -> HevyWorkout {
        hevy(id, [HevyExercise(title: "Barbell Bench Press", exerciseTemplateID: "bench",
                               sets: [HevySet(type: .unknown("mystery"), weightKg: 100, reps: 5)])])
    }

    private func processor(_ database: IronroadDatabase, _ workout: HevyWorkout, version: ScoringVersion = .v1, mixingEnabled: Bool = true,
                           user: UserID = .owner, store: SQLiteWorkoutScoreStore? = nil) -> ScoringWorkoutProcessor {
        ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout }, templates: DrinkTemplates(),
            scoreStore: store ?? SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { now }, user: user,
                                                         mixingEnabled: mixingEnabled, pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: version,
            dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, mixingEnabled: mixingEnabled)
    }

    /// Version 1 has no level multiplier, so a boosted award changes no later one.
    private func score(_ database: IronroadDatabase, _ workout: HevyWorkout, version: ScoringVersion = .v1, mixingEnabled: Bool = true,
                       user: UserID = .owner) async throws {
        // Finishing a workout reads its player's notification switches, and only the owner's are seeded.
        try await database.writer.write { db in try provisionDefaultNotificationPreferences(for: user, at: date, in: db) }
        try await processor(database, workout, version: version, mixingEnabled: mixingEnabled, user: user)
            .process(workoutID: try #require(workout.id))
    }
}

private struct DrinkTemplates: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        [HevyExerciseTemplate(id: "bench", title: "Barbell Bench Press", type: "weight_reps",
                              primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false),
         HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration",
                              primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)]
            .reduce(into: [:]) { if let id = $1.id, ids.contains(id) { $0[id] = $1 } }
    }
}
