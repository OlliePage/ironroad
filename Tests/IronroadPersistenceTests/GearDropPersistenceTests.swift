import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// A gear win is an ordinary unopened `session_drop` row; its roll is kept in
/// `gear_drop_roll` by item, with the odds in force when it was drawn, so a
/// replay re-judges it exactly as the session table re-judges a lamp.
@Suite("Gear rolls are saved per item and kept through replays")
struct GearDropPersistenceTests {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)
    private let user = try! UserID("gear-owner")
    /// Wins only the lesser lamp at 900 base XP or more.
    private var lampRolls: [Double] { [0.99, 0.99, 0.99, 0.10, 0.99, 0.99, 0.99, 0.80, 0] }
    private let dirk: ItemID = "stack_pin_dirk"

    private func dirkRoll(_ roll: Double, oneIn: Double = 150, base: Double = 1_250) -> GearDropRoll {
        GearDropRoll(itemID: dirk, roll: roll, oneIn: oneIn,
                     chance: GearDropTable.chance(oneIn: oneIn, baseWorkoutXP: base))
    }

    @Test("(a) A workout with the nine session rolls and no gear rolls replays to identical rows")
    func legacyWorkoutReplaysUnchanged() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, "stored", base: 1_250, rolls: lampRolls, gear: [])
        try await seed(database, "derived", base: 1_250, rolls: nil, gear: [])
        let before = try await drops(database, "stored")
        #expect(before.map { $0["item_id"] as String } == ["lamp_lesser"])
        try await reconcile(database, "stored", base: 1_250)
        #expect(try await drops(database, "stored") == before)
        // A workout from before stored rolls derives its nine; it never
        // gains a gear roll, so it can never gain a weapon.
        try await reconcile(database, "derived", base: 1_250)
        #expect(try await drops(database, "derived").allSatisfy { !GearDropTable.builtIn.entries.map(\.itemID.rawValue).contains($0["item_id"] as String) })
        #expect(try await gearRolls(database, "stored").isEmpty)
        #expect(try await gearRolls(database, "derived").isEmpty)
    }

    @Test("(b) A committed gear win survives a replay at the same base XP")
    func gearWinSurvivesReplay() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, "win", base: 1_250, rolls: lampRolls, gear: [dirkRoll(0.005)])
        let before = try await drops(database, "win")
        #expect(before.map { $0["item_id"] as String } == ["lamp_lesser", "stack_pin_dirk"])
        try await reconcile(database, "win", base: 1_250)
        #expect(try await drops(database, "win") == before)
        #expect(try await gearRolls(database, "win").map { $0["roll"] as Double } == [0.005])
    }

    @Test("(c) The stored odds decide, not the odds compiled today")
    func storedOddsDecide() async throws {
        let database = try IronroadDatabase.inMemory()
        // Drawn while the dirk was 1 in 2; today's table says 1 in 150, at
        // which 0.3 would lose.
        let then = GearDropTable(entries: [GearDropEntry(itemID: dirk, oneIn: 2)])
        let drawn = then.roll(baseWorkoutXP: 1_250, unitRolls: [0.3])
        #expect(drawn.map(\.won) == [true])
        #expect(GearDropTable.builtIn.entries.first { $0.itemID == dirk }?.oneIn == 150)
        try await seed(database, "odds", base: 1_250, rolls: lampRolls, gear: drawn)
        let before = try await drops(database, "odds")
        try await reconcile(database, "odds", base: 1_250)
        #expect(try await drops(database, "odds") == before)
        let dirkRow = try await drops(database, "odds").first { $0["item_id"] as String == dirk.rawValue }
        #expect(dirkRow?["chance"] as Double? == 0.5)
        // A smaller replay still judges against 1 in 2: 1,000 / 1,250 / 2 = 0.4
        // beats 0.3, where today's 1 in 150 would give 0.0053.
        try await reconcile(database, "odds", base: 1_000)
        let smaller = try await drops(database, "odds").first { $0["item_id"] as String == dirk.rawValue }
        #expect(smaller?["chance"] as Double? == 0.4)
    }

    @Test("(d) A gear row removed from the table keeps the drop it already gave")
    func removedTableRowKeepsItsDrop() async throws {
        let database = try IronroadDatabase.inMemory()
        let retired = GearDropRoll(itemID: "retired_blade", roll: 0.001, oneIn: 100,
                                   chance: GearDropTable.chance(oneIn: 100, baseWorkoutXP: 1_250))
        #expect(!GearDropTable.builtIn.entries.contains { $0.itemID == retired.itemID })
        try await seed(database, "retired", base: 1_250, rolls: lampRolls, gear: [retired])
        let before = try await drops(database, "retired")
        #expect(before.map { $0["item_id"] as String } == ["lamp_lesser", "retired_blade"])
        try await reconcile(database, "retired", base: 1_250)
        #expect(try await drops(database, "retired") == before)
    }

    @Test("(e) Halving base XP removes an unopened gear win that no longer beats its chance, and restores it")
    func smallerReplayRemovesUnopenedWin() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, "halved", base: 1_250, rolls: lampRolls, gear: [dirkRoll(0.005)])
        let original = try await drops(database, "halved")
        let storedRolls = try await gearRolls(database, "halved")
        // 625 base XP: chance 1/300 ≈ 0.0033, below the roll; the lamp's
        // own chance (625 / 6,250 = 0.1) no longer beats 0.10 either.
        try await reconcile(database, "halved", base: 625)
        #expect(try await drops(database, "halved").isEmpty)
        try await reconcile(database, "halved", base: 1_250)
        let regained = try await drops(database, "halved")
        #expect(regained.map { $0["item_id"] as String } == ["lamp_lesser", "stack_pin_dirk"])
        let dirkRow = regained.first { $0["item_id"] as String == dirk.rawValue }
        #expect(dirkRow?["roll"] as Double? == 0.005)
        #expect(dirkRow?["chance"] as Double? == 1.0 / 150)
        #expect(dirkRow?["quantity"] as Int? == 1)
        #expect(original.map { $0["item_id"] as String } == regained.map { $0["item_id"] as String })
        // Luck is never redrawn: the stored roll is exactly as committed.
        #expect(try await gearRolls(database, "halved") == storedRolls)
        // Deleting the workout (base 0) removes the unopened weapon too.
        try await reconcile(database, "halved", base: 0)
        #expect(try await drops(database, "halved").isEmpty)
    }

    @Test("(f) An opened bundle is never re-judged, gear rows included")
    func openedBundleIsFrozen() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, "opened", base: 1_250, rolls: lampRolls, gear: [dirkRoll(0.005)])
        try await seed(database, "partly", base: 1_250, rolls: lampRolls, gear: [dirkRoll(0.005)])
        try await seed(database, "unclaimed", base: 1_250, rolls: lampRolls, gear: [dirkRoll(0.01)])
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE session_drop SET opened_at = ? WHERE user_id = ? AND workout_id = 'opened'",
                           arguments: [date.timeIntervalSince1970, user.rawValue])
            try db.execute(sql: "UPDATE session_drop SET opened_at = ? WHERE user_id = ? AND workout_id IN ('partly', 'unclaimed') AND item_id = 'lamp_lesser'",
                           arguments: [date.timeIntervalSince1970, user.rawValue])
        }
        for workoutID in ["opened", "partly"] {
            let before = try await drops(database, workoutID)
            try await reconcile(database, workoutID, base: 0)
            #expect(try await drops(database, workoutID) == before, "\(workoutID)")
        }
        // A roll that would win at a bigger base never mints a row in an
        // opened bundle: 0.01 loses at 1,250 (1/150) and would win at 1 in 1.
        #expect(try await drops(database, "unclaimed").map { $0["item_id"] as String } == ["lamp_lesser"])
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE gear_drop_roll SET one_in = 1 WHERE user_id = ? AND workout_id = 'unclaimed'",
                           arguments: [user.rawValue])
        }
        try await reconcile(database, "unclaimed", base: 1_250)
        #expect(try await drops(database, "unclaimed").map { $0["item_id"] as String } == ["lamp_lesser"])
    }

    @Test("A stored gear roll the table never offered to an empty bundle is created on replay")
    func replayCreatesMissingGearWin() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, "fresh", base: 1_250, rolls: Array(repeating: 0.99, count: 9), gear: [])
        try await database.writer.write { db in
            try writeGearDropRolls([dirkRoll(0.005)], workoutID: "fresh", to: db, for: user)
        }
        #expect(try await drops(database, "fresh").isEmpty)
        try await reconcile(database, "fresh", base: 1_250)
        let created = try await drops(database, "fresh")
        #expect(created.map { $0["item_id"] as String } == ["stack_pin_dirk"])
        #expect(created.first?["occurred_at"] as Double? == date.timeIntervalSince1970)
        #expect(created.first?["opened_at"] as Double? == nil)
    }

    @Test("Malformed stored gear rolls refuse before any bundle changes",
          arguments: ["roll-negative", "roll-one", "roll-infinite", "one-in-below-one", "one-in-infinite"])
    func malformedStoredGearRollsRefuse(_ fault: String) async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, "bad", base: 1_250, rolls: lampRolls, gear: [dirkRoll(0.005)])
        try await database.writer.write { db in
            try db.execute(sql: "PRAGMA ignore_check_constraints = ON")
            defer { try? db.execute(sql: "PRAGMA ignore_check_constraints = OFF") }
            let (column, value): (String, Double) = switch fault {
            case "roll-negative": ("roll", -0.1)
            case "roll-one": ("roll", 1)
            case "roll-infinite": ("roll", .infinity)
            case "one-in-below-one": ("one_in", 0.5)
            default: ("one_in", .infinity)
            }
            try db.execute(sql: "UPDATE gear_drop_roll SET \(column) = ?", arguments: [value])
        }
        let before = try await drops(database, "bad")
        await #expect(throws: SQLiteProjectedSessionDropError.invalidStoredRolls) {
            try await reconcile(database, "bad", base: 0)
        }
        #expect(try await drops(database, "bad") == before)
    }

    @Test("Gear rolls are validated before any write",
          arguments: ["empty-item", "roll-negative", "roll-one", "roll-nan", "one-in-below-one", "one-in-nan", "chance-above-one", "chance-negative", "duplicate"])
    func gearRollValidation(_ fault: String) {
        let good = dirkRoll(0.5)
        let rolls: [GearDropRoll] = switch fault {
        case "empty-item": [GearDropRoll(itemID: "", roll: 0.5, oneIn: 150, chance: good.chance)]
        case "roll-negative": [GearDropRoll(itemID: dirk, roll: -0.1, oneIn: 150, chance: good.chance)]
        case "roll-one": [GearDropRoll(itemID: dirk, roll: 1, oneIn: 150, chance: good.chance)]
        case "roll-nan": [GearDropRoll(itemID: dirk, roll: .nan, oneIn: 150, chance: good.chance)]
        case "one-in-below-one": [GearDropRoll(itemID: dirk, roll: 0.5, oneIn: 0.5, chance: good.chance)]
        case "one-in-nan": [GearDropRoll(itemID: dirk, roll: 0.5, oneIn: .nan, chance: good.chance)]
        case "chance-above-one": [GearDropRoll(itemID: dirk, roll: 0.5, oneIn: 150, chance: 1.5)]
        case "chance-negative": [GearDropRoll(itemID: dirk, roll: 0.5, oneIn: 150, chance: -0.1)]
        default: [good, good]
        }
        #expect(throws: SQLiteStoreValidationError.self) { try validate(gearRolls: rolls) }
        // A lost roll and a zero chance (a workout with no base XP) are both valid.
        let flail = GearDropRoll(itemID: "plate_flail", roll: 0.999, oneIn: 1, chance: 0)
        #expect(throws: Never.self) { try validate(gearRolls: [good, flail]) }
    }

    // MARK: - Every path that draws rewards saves its gear rolls

    @Test("A scored Hevy workout saves all four gear rolls and its win becomes a loot-box weapon the bag accepts")
    func processorSavesGearRollsAndAwardsWin() async throws {
        let database = try IronroadDatabase.inMemory()
        let template = HevyExerciseTemplate(id: "bench-template", title: "Barbell Bench Press", type: "weight_reps",
                                            primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)
        let workout = HevyWorkout(id: "gear-workout", startTime: "2026-09-01T10:00:00Z", endTime: "2026-09-01T10:45:00Z",
                                  exercises: [HevyExercise(title: "Barbell Bench Press", exerciseTemplateID: "bench-template",
                                                           sets: [HevySet(type: .normal, weightKg: 100, reps: 5)])])
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: GearTemplates(values: ["bench-template": template]),
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 }, user: .owner,
                                                pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            dropRoll: { 0.999 },
            gearRoll: { $0 == "stack_pin_dirk" ? 0 : 0.999 }
        )
        try await processor.process(workoutID: "gear-workout")

        let stored = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT item_id, roll, one_in FROM gear_drop_roll WHERE workout_id = 'gear-workout' ORDER BY item_id")
                .map { "\($0["item_id"] as String):\($0["roll"] as Double):\($0["one_in"] as Double)" }
        }
        #expect(stored == GearDropTable.builtIn.entries.map {
            "\($0.itemID.rawValue):\($0.itemID == "stack_pin_dirk" ? 0.0 : 0.999):\($0.oneIn)"
        })
        let won = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT item_id FROM session_drop WHERE workout_id = 'gear-workout' AND opened_at IS NULL")
        }
        #expect(won == ["stack_pin_dirk"])

        // A full replay (a rescore or weigh-in) keeps the unopened weapon.
        try await database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: Date(timeIntervalSince1970: 1_800_000_000), in: db, for: .owner,
                              bodyMassResolver: { _, _, _ in 80 })
        }
        let afterReplay = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT item_id FROM session_drop WHERE workout_id = 'gear-workout' AND opened_at IS NULL")
        }
        #expect(afterReplay == ["stack_pin_dirk"])

        let opened = try await SQLiteSessionDropStore(database: database)
            .open(workoutID: "gear-workout", at: Date(timeIntervalSince1970: 1_800_000_100), for: .owner)
        guard case .opened(let response) = opened else { Issue.record("Expected .opened, got \(opened)"); return }
        #expect(response.items.map(\.itemID) == ["stack_pin_dirk"])
        let bag = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE item_id = 'stack_pin_dirk'")
        }
        #expect(bag == 1)
    }

    @Test("A Health award saves its gear rolls and a win reaches the loot box")
    func derivedAwardSavesGearRolls() async throws {
        let database = try IronroadDatabase.inMemory()
        let source = HealthSessionTestSupport.endurance
        let request = DerivedAwardRequest(awardID: "derived-gear", source: source.id, skill: .endurance, xp: 1_250,
                                          occurredAt: Date(timeIntervalSince1970: 86_400 * 19_800), formulaVersion: 1)
        let result = try await SQLiteDerivedAwardStore(database: database, dropRoll: { 0.999 }, gearRoll: { _ in 0 },
                                                       pilotDropRoll: { 0.999 })
            .record(request, source: source, receivedAt: request.occurredAt, for: .owner)
        guard case .recorded = result else { Issue.record("Expected .recorded, got \(result)"); return }
        let (stored, won) = try await database.writer.read { db in
            (try String.fetchAll(db, sql: "SELECT item_id FROM gear_drop_roll WHERE workout_id = 'derived-gear' ORDER BY item_id"),
             try String.fetchAll(db, sql: "SELECT item_id FROM session_drop WHERE workout_id = 'derived-gear' ORDER BY item_id"))
        }
        // A run finds the Endurance gear beside every workout's weapons, but
        // the goggles only come from a swim.
        let endurance = SkillGearRules.live.pieces.filter { $0.skill == .endurance && $0.activity == nil }.map(\.itemID.rawValue)
        #expect(endurance.count == 10)
        let gearIDs = (GearDropTable.builtIn.entries.map(\.itemID.rawValue) + endurance).sorted()
        #expect(stored == gearIDs)
        #expect(won == gearIDs)
    }

    /// A weapon drops from one full-size run in about a hundred, so the first
    /// run whose own streams win one is found before it is recorded.
    private static func runThatWinsAWeapon() -> ActivityAwardRequest? {
        (0..<2_000).lazy.map { fullSizeRun($0, source: .health) }.first { run in
            let seed = ActivitySettlement.seed(user: .owner, recordIDs: [run.record.recordID])
            return GearDropTable.builtIn.entries.contains { entry in
                var stream = SeededStream(seed: seed, name: "gear:\(entry.itemID.rawValue)")
                return stream.nextUnit() < GearDropTable.chance(oneIn: entry.oneIn, baseWorkoutXP: GearDropTable.fullSizeBaseXP)
            }
        }
    }

    @Test("(b, settlement) Each item's stored roll is the first unit of its own gear stream", arguments: [false, true])
    func settlementGearRollsComeFromTheirOwnStreams(winning: Bool) throws {
        let database = try IronroadDatabase.inMemory()
        if winning {
            try arrive(try #require(Self.runThatWinsAWeapon()), database)
        } else {
            try arrive(hevyRow(), database)
            try arrive(healthRow(), database)
        }
        let (table, seedKey, lootBase, stored, won) = try database.writer.read { db in
            let settlement = try #require(try Row.fetchOne(db, sql: "SELECT activity_id, seed_key, loot_base_xp FROM activity_settlement"))
            let id: String = settlement["activity_id"]
            return (try gearRolledFor(id, in: db), settlement["seed_key"] as String, settlement["loot_base_xp"] as Double,
                    try Row.fetchAll(db, sql: "SELECT item_id, roll, one_in FROM gear_drop_roll WHERE workout_id = ? ORDER BY item_id",
                                     arguments: [id]),
                    Set(try String.fetchAll(db, sql: "SELECT item_id FROM session_drop WHERE workout_id = ?", arguments: [id])))
        }
        let seed = ActivitySettlement.seed(user: .owner, recordIDs: seedKey.split(separator: "|").map(String.init))
        var weapons = 0
        #expect(stored.map { $0["item_id"] as String } == table.map(\.itemID.rawValue))
        for (row, entry) in zip(stored, table) {
            var stream = SeededStream(seed: seed, name: "gear:\(entry.itemID.rawValue)")
            let expected = stream.nextUnit()
            #expect(row["roll"] as Double == expected, "\(entry.itemID.rawValue)")
            #expect(row["one_in"] as Double == entry.oneIn)
            let wins = expected < GearDropTable.chance(oneIn: entry.oneIn, baseWorkoutXP: lootBase)
            #expect(won.contains(entry.itemID.rawValue) == wins, "\(entry.itemID.rawValue)")
            weapons += wins && GearDropTable.builtIn.entries.contains(entry) ? 1 : 0
        }
        #expect((weapons > 0) == winning)
    }

    // MARK: - Mixing ingredients (`it-mixing`)

    @Test("A scored workout rolls the mixing ingredients only while mixing is on, and switching it later changes nothing it stored",
          arguments: [false, true])
    func ingredientsFollowTheSwitchOnlyAtFirstScoring(mixingEnabled: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        let template = HevyExerciseTemplate(id: "bench-template", title: "Barbell Bench Press", type: "weight_reps",
                                            primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)
        func processor(mixingEnabled: Bool, reps: Double) -> ScoringWorkoutProcessor {
            let workout = HevyWorkout(id: "shaken", startTime: "2026-09-01T10:00:00Z", endTime: "2026-09-01T10:45:00Z",
                                      exercises: [HevyExercise(title: "Barbell Bench Press", exerciseTemplateID: "bench-template",
                                                               sets: [HevySet(type: .normal, weightKg: 100, reps: reps)])])
            return ScoringWorkoutProcessor(
                fetchWorkout: { _ in workout }, templates: GearTemplates(values: ["bench-template": template]),
                scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 }, user: .owner,
                                                    pilotDropRoll: { 0.999 }),
                configuration: BodyweightConfiguration(bodyMassKilograms: 80),
                dropRoll: { 0.999 }, gearRoll: { _ in 0 }, mixingEnabled: mixingEnabled)
        }
        func stored(_ table: String) async throws -> [SQLiteTestRowSnapshot] {
            try await database.writer.read { try SQLiteTestRowSnapshot.fetchAll($0, sql: "SELECT * FROM \(table) ORDER BY item_id") }
        }
        try await processor(mixingEnabled: mixingEnabled, reps: 5).process(workoutID: "shaken")

        let table = mixingEnabled ? GearDropTable.builtInWithIngredients : .builtIn
        let (rolls, won) = (try await stored("gear_drop_roll"), try await stored("session_drop"))
        #expect(rolls.map { "\($0["item_id"] as String):\($0["one_in"] as Double)" } == table.entries.map { "\($0.itemID.rawValue):\($0.oneIn)" })
        #expect(won.map { $0["item_id"] as String } == table.entries.map(\.itemID.rawValue))

        // The switch goes the other way, and Hevy corrects the workout.
        _ = try await database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: date, in: db, for: .owner, bodyMassResolver: { _, _, _ in 80 })
        }
        #expect(try await stored("session_drop") == won)
        _ = try await processor(mixingEnabled: !mixingEnabled, reps: 6).reingest(workoutID: "shaken", causeKey: "edit", at: date)
        #expect(try await stored("gear_drop_roll") == rolls)
        #expect(try await stored("session_drop").map { $0["item_id"] as String } == won.map { $0["item_id"] as String })

        let opened = try await SQLiteSessionDropStore(database: database).open(workoutID: "shaken", at: date, for: .owner)
        guard case .opened = opened else { Issue.record("Expected .opened, got \(opened)"); return }
        #expect(try await stored("bag_item").map { $0["item_id"] as String } == won.map { $0["item_id"] as String })
    }

    @Test("In a settled activity each ingredient rolls on its own stream, so switching mixing on moves no other roll")
    func settledIngredientsUseTheirOwnStreams() throws {
        func settle(mixingEnabled: Bool) throws -> (seedKey: String, session: [Double], gear: [String: Double], table: [GearDropEntry]) {
            let database = try IronroadDatabase.inMemory()
            try arrive(hevyRow(), database, mixingEnabled: mixingEnabled)
            return try database.writer.read { db in
                (try #require(try String.fetchOne(db, sql: "SELECT seed_key FROM activity_settlement")),
                 try Double.fetchAll(db, sql: "SELECT roll FROM session_drop_roll ORDER BY entry_index"),
                 try Row.fetchAll(db, sql: "SELECT item_id, roll FROM gear_drop_roll")
                    .reduce(into: [:]) { $0[$1["item_id"] as String] = $1["roll"] as Double },
                 try gearRolledFor(#require(try String.fetchOne(db, sql: "SELECT activity_id FROM activity_settlement")), in: db))
            }
        }
        let (off, on) = (try settle(mixingEnabled: false), try settle(mixingEnabled: true))
        #expect(on.session == off.session && on.session.count == 9)
        #expect(Set(off.gear.keys) == Set(off.table.map(\.itemID.rawValue)))
        let ingredients = on.gear.filter { off.gear[$0.key] == nil }
        #expect(on.gear.filter { off.gear[$0.key] != nil } == off.gear)
        #expect(Set(ingredients.keys) == Set(ItemRecipeBook.builtIn.rawIngredientIDs.map(\.rawValue)))
        let seed = ActivitySettlement.seed(user: .owner, recordIDs: on.seedKey.split(separator: "|").map(String.init))
        for (item, roll) in ingredients {
            var stream = SeededStream(seed: seed, name: "gear:\(item)")
            #expect(roll == stream.nextUnit(), "\(item)")
        }
    }

    @Test("Two users' ingredients stay their own through a replay")
    func ingredientsAreScopedByUser() async throws {
        let database = try IronroadDatabase.inMemory()
        let source = HealthSessionTestSupport.endurance
        let store = SQLiteDerivedAwardStore(database: database, mixingEnabled: true, dropRoll: { 0.999 },
                                            gearRoll: { $0 == "whey_shake" ? 0 : 0.999 }, pilotDropRoll: { 0.999 })
        for (id, account) in [("owner-award", UserID.owner), ("other-award", user)] {
            let request = DerivedAwardRequest(awardID: id, source: source.id, skill: .endurance, xp: 1_250,
                                              occurredAt: date, formulaVersion: 1)
            guard case .recorded = try await store.record(request, source: source, receivedAt: date, for: account) else {
                Issue.record("Expected the award for \(account.rawValue) to be recorded"); return
            }
        }
        func won(_ account: UserID) async throws -> [String] {
            try await database.writer.read { db in
                try String.fetchAll(db, sql: "SELECT workout_id || ':' || item_id FROM session_drop WHERE user_id = ?",
                                    arguments: [account.rawValue])
            }
        }
        #expect(try await won(.owner) == ["owner-award:whey_shake"])
        #expect(try await won(user) == ["other-award:whey_shake"])
        try await database.writer.write { db in
            try reconcileUnopenedSessionDrops(workoutID: "owner-award", baseWorkoutXP: 0, occurredAt: date, in: db, for: .owner)
        }
        #expect(try await won(.owner).isEmpty)
        #expect(try await won(user) == ["other-award:whey_shake"])
    }

    // MARK: - Loot already won (`it-self-serve-catalogue`)

    /// The winners below were recorded before the `item` rows took over the
    /// item log, damage skills, descriptions and rarities. Every item rolls on
    /// a stream of its own, and one added since never wins, so a new row needs
    /// no edit here.
    @Test("The same awards win the loot they won on 22 December 2026, and a replay leaves every bundle alone, opened or not")
    func sameAwardsKeepTheSameLoot() async throws {
        let database = try IronroadDatabase.inMemory()
        let source = HealthSessionTestSupport.endurance
        let thatDay: Set<ItemID> = ["stack_pin_dirk", "plate_flail", "braemar_hammer", "fellrunners_spear",
                                    "whey_shake", "whey_lump", "creatine_salts"]
        let awards = [UserID.owner, user].flatMap { account in (1...4).map { (account, "derived-\(account.rawValue)-\($0)") } }
        for (account, id) in awards {
            // Raised to a power, a roll is low often enough to win.
            let draws = HealthSessionTestSupport.Counter()
            let store = SQLiteDerivedAwardStore(
                database: database, mixingEnabled: account == user,
                dropRoll: {
                    var stream = SeededStream(seed: 22, name: "\(id):\(draws.take())")
                    return pow(stream.nextUnit(), 3)
                },
                gearRoll: { item in
                    guard thatDay.contains(item) else { return 0.999 }
                    var stream = SeededStream(seed: 22, name: "\(id):\(item.rawValue)")
                    return pow(stream.nextUnit(), 8)
                }, pilotDropRoll: { 0.999 })
            let request = DerivedAwardRequest(awardID: id, source: source.id, skill: .endurance, xp: 1_250,
                                              occurredAt: date, formulaVersion: 1)
            guard case .recorded = try await store.record(request, source: source, receivedAt: date, for: account) else {
                Issue.record("Expected \(id) to be recorded"); return
            }
        }
        func loot() async throws -> [[SQLiteTestRowSnapshot]] {
            try await database.writer.read { db in
                try ["session_drop", "session_drop_roll", "gear_drop_roll", "bag_item"].map {
                    try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid")
                }
            }
        }
        let won = try await loot()[0].reduce(into: [String: [String]]()) { won, row in
            won[row["workout_id"], default: []].append(row["item_id"])
        }
        #expect(won.mapValues { $0.sorted() } == [
            "derived-owner-1": ["fragment_ash_icons"],
            "derived-owner-2": ["bonus_xp_potion", "braemar_hammer", "fragment_iron_frame", "lamp_radiant", "plate_flail", "stack_pin_dirk"],
            "derived-owner-3": ["fragment_moor_palette", "lamp_greater", "lamp_lesser", "stack_pin_dirk"],
            "derived-owner-4": ["braemar_hammer", "lamp_lesser"],
            "derived-gear-owner-1": ["braemar_hammer", "creatine_salts", "fellrunners_spear", "fragment_iron_frame", "lamp_lesser", "plate_flail"],
            "derived-gear-owner-2": ["bonus_xp_potion", "creatine_salts", "fragment_iron_frame", "lamp_lesser", "lamp_radiant", "stack_pin_dirk",
                                     "whey_lump", "whey_shake"],
            "derived-gear-owner-3": ["fragment_iron_frame", "lamp_standard"],
            "derived-gear-owner-4": ["bonus_xp_potion", "braemar_hammer", "creatine_salts", "fellrunners_spear", "lamp_standard", "plate_flail",
                                     "stack_pin_dirk", "whey_lump"]
        ])

        for (account, id) in awards where id.hasSuffix("1") || id.hasSuffix("2") {
            guard case .opened = try await SQLiteSessionDropStore(database: database).open(workoutID: id, at: date, for: account) else {
                Issue.record("Expected \(id) to open"); return
            }
        }
        let before = try await loot()
        #expect(before.allSatisfy { !$0.isEmpty })
        for account in [UserID.owner, user] {
            _ = try await database.writer.write { db in
                try performReplay(anchor: nil, reason: .devReplay, now: date, in: db, for: account)
            }
        }
        #expect(try await loot() == before)
    }

    // MARK: - Helpers

    private func seed(_ database: IronroadDatabase, _ workoutID: String, base: Double, rolls: [Double]?,
                      gear: [GearDropRoll]) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES (?, ?, 'earned', ?)",
                           arguments: [user.rawValue, workoutID, date.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO workout_log (user_id, workout_id, title, ended_at) VALUES (?, ?, 'Fixture', ?)",
                           arguments: [user.rawValue, workoutID, date.timeIntervalSince1970])
            guard let rolls else { return }
            try writeSessionDropRolls(rolls, workoutID: workoutID, to: db, for: user)
            try writeGearDropRolls(gear, workoutID: workoutID, to: db, for: user)
            try writeSessionDrops(SessionDropTable.default.roll(baseWorkoutXP: base, unitRolls: Array(rolls.prefix(8)))
                                    + winningSessionDrops(gear),
                                  workoutID: workoutID, occurredAt: date, to: db, for: user)
        }
    }

    private func reconcile(_ database: IronroadDatabase, _ workoutID: String, base: Double?) async throws {
        try await database.writer.write { db in
            try reconcileUnopenedSessionDrops(workoutID: workoutID, baseWorkoutXP: base, occurredAt: date, in: db, for: user)
        }
    }

    private func drops(_ database: IronroadDatabase, _ workoutID: String) async throws -> [SQLiteTestRowSnapshot] {
        try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM session_drop WHERE user_id = ? AND workout_id = ? ORDER BY item_id",
                                               arguments: [user.rawValue, workoutID])
        }
    }

    private func gearRolls(_ database: IronroadDatabase, _ workoutID: String) async throws -> [SQLiteTestRowSnapshot] {
        try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM gear_drop_roll WHERE user_id = ? AND workout_id = ? ORDER BY item_id",
                                               arguments: [user.rawValue, workoutID])
        }
    }
}

private struct GearTemplates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]

    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        values.filter { ids.contains($0.key) }
    }
}
