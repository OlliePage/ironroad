import Foundation
import GRDB
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
@testable import IronroadServer
import Testing

@testable import IronroadPersistence

/// Made-up pieces, so moving a real one's level never breaks these tests.
/// Levels by slot (head, body, legs, hands, feet) are the ones option B was
/// measured with; ids read `mid_head`.
private let outfits = try! OutfitLadder(itemsByGrade: [
    OutfitGrade.early: [5, 10, 10, 5, 1], .mid: [20, 35, 25, 30, 40], .late: [50, 60, 55, 50, 55], .end: [75, 80, 85, 75, 80]
].reduce(into: [:]) { items, entry in
    items[entry.key] = zip(OutfitLadder.slots, entry.value).map { slot, level in
        ItemDefinition(id: ItemID(rawValue: "\(entry.key)_\(slot.rawValue)"), name: "\(entry.key) \(slot.rawValue)", kind: .armour,
                       slot: slot, requirement: .anyLifting(level: level), defence: 1, sellPrice: 1, assetName: "")
    }
})

private struct EngineTemplates: ExerciseTemplateProviding {
    static let all = [
        HevyExerciseTemplate(id: "bench", title: "Barbell Bench Press", type: "weight_reps", primaryMuscleGroup: .chest,
                             secondaryMuscleGroups: [.triceps, .shoulders], isCustom: false),
        HevyExerciseTemplate(id: "squat", title: "Squat", type: "weight_reps", primaryMuscleGroup: .quadriceps,
                             secondaryMuscleGroups: [.glutes], isCustom: false),
        HevyExerciseTemplate(id: "assisted", title: "Assisted Pull Up", type: "bodyweight_assisted", primaryMuscleGroup: .lats,
                             secondaryMuscleGroups: [.biceps], isCustom: false),
        HevyExerciseTemplate(id: "AC1BB830", title: "Running", type: "distance_duration", primaryMuscleGroup: .cardio,
                             secondaryMuscleGroups: [], isCustom: false)
    ]
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        Dictionary(uniqueKeysWithValues: Self.all.filter { ids.contains($0.id ?? "") }.map { ($0.id!, $0) })
    }
}

private let today = Date(timeIntervalSince1970: 1_790_000_000)

private struct Lift {
    var template = "bench"
    var sets = 8
    var weight = 80.0
}

private func workout(_ id: String, _ lifts: [Lift] = [Lift()], at date: Date = today) -> HevyWorkout {
    let formatter = ISO8601DateFormatter()
    return HevyWorkout(id: id, title: id, startTime: formatter.string(from: date.addingTimeInterval(-3600)),
                       endTime: formatter.string(from: date), exercises: lifts.map { lift in
        HevyExercise(title: lift.template, exerciseTemplateID: lift.template,
                     sets: (0..<lift.sets).map { _ in HevySet(type: .normal, weightKg: lift.weight, reps: 8) })
    })
}

/// A 5 km run, as the phone sends it from Apple Health.
private enum Run {
    static let uuid = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
    static let id = "activity-health-\(uuid)"
    static func submission(at date: Date) -> HealthActivitySubmission {
        HealthActivitySubmission(
            submissionID: "health-\(uuid)", workoutUUID: uuid, sourceRevision: 1, activity: .running,
            startedAt: date.addingTimeInterval(-1860), endedAt: date.addingTimeInterval(-60), activeSeconds: 1800,
            distanceMetres: 5000, averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil,
            formulaVersion: ScoringVersion.current.id)
    }
}

/// One player on a fresh server.
private struct Player {
    let database: IronroadDatabase
    /// `IRONROAD_GEAR_WEAR`.
    let gearWears: Bool

    /// The level is granted in Back, which none of these workouts train.
    init(backLevel: Int = 1, gearWears: Bool = false) async throws {
        self.gearWears = gearWears
        database = try IronroadDatabase.inMemory()
        // Live prices a workout's Energy by its XP; a bare database still uses the older rules, which ignore it.
        try await SQLiteRecoveryEnergyRules.record(
            version: ServerConfiguration.defaultEnergyRulesVersion, at: Date(timeIntervalSince1970: 1), in: database)
        guard backLevel > 1 else { return }
        try await SQLiteSkillXPStore(database: database).append(
            workoutID: "grant", xpBySkill: [.back: Double(LevelCurve.xp(forLevel: backLevel))], kind: .granted,
            occurredAt: today.addingTimeInterval(-3600), for: .owner)
    }

    func wear(_ grade: OutfitGrade, as user: UserID = .owner) async throws {
        try await database.writer.write { db in
            for slot in OutfitLadder.slots {
                try db.execute(sql: "INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at) VALUES (?, ?, 1, ?, 0)",
                               arguments: [user.rawValue, "\(grade)_\(slot.rawValue)", slot.rawValue])
            }
        }
    }

    func undress() async throws {
        try await database.writer.write { try $0.execute(sql: "UPDATE bag_item SET worn_slot = NULL") }
    }

    /// Nil `ladder` is the engine switched off. A find roll of 0 always wins.
    private func processor(_ workout: HevyWorkout, ladder: OutfitLadder?, find: Double, pick: Double, dropRoll: Double) -> ScoringWorkoutProcessor {
        ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout }, templates: EngineTemplates(),
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                                                workoutXPFinalizationPolicy: .immediateNeutral, now: { workout.endDate! },
                                                user: .owner, gearWears: gearWears, pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80), dropRoll: { dropRoll }, gearRoll: { _ in 0.999 },
            outfits: ladder, drawOutfit: { $0.draw(findRoll: find, gradeRoll: 0, pickRoll: pick) })
    }

    func finish(_ workout: HevyWorkout, ladder: OutfitLadder? = outfits, find: Double = 0.999, dropRoll: Double = 0.999) async throws {
        try await processor(workout, ladder: ladder, find: find, pick: 0, dropRoll: dropRoll).process(workoutID: workout.id!)
    }

    func edit(_ workout: HevyWorkout, ladder: OutfitLadder? = outfits, find: Double = 0.999, at date: Date = today) async throws {
        _ = try #require(try await processor(workout, ladder: ladder, find: find, pick: 0.99, dropRoll: 0.999)
            .reingest(workoutID: workout.id!, causeKey: UUID().uuidString, at: date))
    }

    func delete(_ workout: HevyWorkout) async throws {
        _ = try #require(try await processor(workout, ladder: outfits, find: 0.999, pick: 0, dropRoll: 0.999)
            .markDeleted(workoutID: workout.id!, causeKey: "delete-\(workout.id!)", at: today))
    }

    @discardableResult
    func run(ladder: OutfitLadder? = outfits, at date: Date = today) async throws -> HealthActivityRecordResult {
        let submission = Run.submission(at: date)
        return try await SQLiteHealthActivityStore(database: database, dropRoll: { 0.999 }, pilotDropRoll: { 0.999 }, outfits: ladder)
            .record(submission, record: HealthActivities.validate(submission, now: date), receivedAt: date, for: .owner)
    }

    /// Turns bonus weekends on or off, and returns a time during the first one after `today`.
    @discardableResult
    func bonusWeekends(on enabled: Bool, at date: Date = today) async throws -> Date {
        try await SQLiteBonusWeekendStore(database: database).configure(enabled: enabled, at: date, seed: 42)
        let start: Double = try #require(try await rows(
            "SELECT MIN(starts_at) AS start FROM bonus_weekend_schedule WHERE starts_at > \(today.timeIntervalSince1970)").first)["start"]
        return Date(timeIntervalSince1970: start + 7200)
    }

    /// Loses a fight with `stacks` in the bag and Leather on.
    func loseFight(ladder: OutfitLadder?, carrying stacks: [ItemStack]) async throws -> FightResultPayload {
        try await database.writer.write { db in
            let leather = OutfitLadder.live.pieces(in: .early).map { (ItemStack(itemID: $0.id, quantity: 1), $0.slot?.rawValue) }
            for (stack, slot) in leather + stacks.map({ ($0, nil) }) {
                try db.execute(sql: "INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at) VALUES (?, ?, ?, ?, 0)",
                               arguments: [UserID.owner.rawValue, stack.itemID.rawValue, stack.quantity, slot])
            }
        }
        let store = SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database), outfits: ladder)
        guard case .opened(let ticket) = try await store.open(
            speciesID: "reeve", levelsBySkill: SQLiteFightStoreTests.uniform(1), seed: 8, at: today, for: .owner
        ) else { throw FightNotLost() }
        let fight = try SQLiteFightStoreTests.play(ticket)
        guard fight.log.outcome == .knockedOut, case .accepted(let result) = try await store.submit(
            fightID: ticket.fightID, plays: fight.plays, fingerprint: fight.log.fingerprint(), at: today, for: .owner
        ) else { throw FightNotLost() }
        return result
    }

    struct FightNotLost: Error {}

    func open(_ id: String) async throws {
        _ = try await SQLiteSessionDropStore(database: database).open(workoutID: id, at: today, for: .owner)
    }

    private func projection(bodyMass: Double = 80) -> SQLiteProjectionStore {
        SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in bodyMass })
    }

    func replay(bodyMass: Double = 80, at date: Date = today) async throws {
        _ = try await projection(bodyMass: bodyMass).replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
    }

    /// The operator command that scores a player's whole history under one version.
    func rescore(to version: ScoringVersion) async throws {
        _ = try await projection().rescore(toScoringVersion: version.id, operationID: "to-\(version.id)", now: today, for: .owner)
    }

    /// The operator command that corrects which skills an exercise trains, past workouts included.
    func credit(_ template: String, to shares: [Skill: Double]) async throws {
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO exercise_template (id, title, type, primary_muscle_group, secondary_muscle_groups, is_custom, fetched_at)
                VALUES (?, ?, 'weight_reps', 'chest', '[]', 0, 0)
                """, arguments: [template, template])
        }
        _ = try await projection().reattributeLifting(
            operationID: "credit", now: today, dryRun: false, for: .owner, attribution: { _ in shares })
    }

    func xp(_ id: String) async throws -> [String: Double] {
        try await database.writer.read { db in
            try Dictionary(uniqueKeysWithValues: Row.fetchAll(
                db, sql: "SELECT skill, xp FROM xp_event WHERE workout_id = ? AND kind = 'earned'", arguments: [id]
            ).map { ($0["skill"] as String, $0["xp"] as Double) })
        }
    }

    /// The XP a workout is worth at today's rate before gear.
    func effort(_ id: String) async throws -> Double {
        try await database.writer.read { db in
            try #require(try Double.fetchOne(db, sql: "SELECT unmodified_base_xp FROM workout_base_award WHERE workout_id = ?", arguments: [id]))
        }
    }

    func saved(_ id: String) async throws -> (version: Int, json: String, input: WorkoutScoringInput) {
        try await database.writer.read { db in
            let row = try #require(try Row.fetchOne(db, sql: """
                SELECT scoring_version, input_json FROM workout_log JOIN workout_scoring_input USING (user_id, workout_id) WHERE workout_id = ?
                """, arguments: [id]))
            let json: String = row["input_json"]
            return (row["scoring_version"], json, try JSONDecoder().decode(WorkoutScoringInput.self, from: Data(json.utf8)))
        }
    }

    func chest(_ id: String) async throws -> [String] {
        try await rows("SELECT item_id FROM session_drop WHERE workout_id = '\(id)' ORDER BY item_id").map { $0["item_id"] }
    }

    func rows(_ sql: String) async throws -> [SQLiteTestRowSnapshot] {
        try await database.writer.read { try SQLiteTestRowSnapshot.fetchAll($0, sql: sql, arguments: []) }
    }
}

private func expectRatio(_ ratio: Double, _ amounts: [String: Double], over base: [String: Double],
                         sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(!base.isEmpty && amounts.keys.sorted() == base.keys.sorted(), sourceLocation: sourceLocation)
    for (skill, amount) in base {
        #expect(abs((amounts[skill] ?? 0) / amount - ratio) < 1e-9, "\(skill)", sourceLocation: sourceLocation)
    }
}

/// Option B's gear engine on real workouts (`it-progression-contracts`,
/// `docs/superpowers/specs/2026-12-22-gear-engine-design.md`).
@Suite("Gear engine: real workouts")
struct GearEngineTests {

    // MARK: The switch

    @Test("The engine runs on the four real outfits unless it is turned off")
    func configuration() throws {
        func read(_ value: String?) throws -> OutfitLadder? {
            let long = "0123456789abcdef0123456789abcdef"
            var environment = ["HEVY_API_KEY": "hevy", "BODY_MASS_KG": "80", "HEVY_WEBHOOK_SECRET": "hook-\(long)",
                               "READ_API_KEY": "read-\(long)", "APP_WRITE_API_KEY": "write-\(long)",
                               "NOTIFICATION_WRITE_API_KEY": "notify-\(long)"]
            environment["IRONROAD_GEAR_ENGINE"] = value
            return try ServerConfiguration.fromEnvironment(environment).outfits
        }
        for value in [nil, "true", "1"] { #expect(try read(value) == .live) }
        for value in ["false", "0"] { #expect(try read(value) == nil) }
        #expect(throws: ServerConfiguration.ConfigurationError.invalid(
            variable: "IRONROAD_GEAR_ENGINE", reason: "Use true, false, 1 or 0.")) { try read("yes") }
    }

    @Test("Switched off, a workout keeps today's scoring version and saves no outfit")
    func switchedOff() async throws {
        let player = try await Player(backLevel: 50)
        try await player.wear(.mid)
        try await player.finish(workout("w"), ladder: nil, find: 0)
        let saved = try await player.saved("w")
        #expect(saved.version == ScoringVersion.current.id)
        #expect(!saved.json.contains("outfit"))
        #expect(try await player.chest("w").isEmpty)
    }

    @Test("Switched on, a set pays a quarter of today's XP with the smaller bonus")
    func quarterRate() async throws {
        let off = try await Player(), on = try await Player()
        try await off.finish(workout("w"), ladder: nil)
        try await on.finish(workout("w"))
        #expect(try await on.saved("w").version == 9)
        let bonus = ScoringVersion.v9.levelMultiplier(for: .chest, atLevel: 1) / ScoringVersion.v7.levelMultiplier(forLevel: 1)
        expectRatio(0.25 * bonus, try await on.xp("w"), over: try await off.xp("w"))
    }

    @Test("Switched on, a workout still costs the same Energy, walks as far and rolls the same ordinary loot", arguments: [
        "SELECT * FROM recovery_energy_workout_debit", "SELECT * FROM workout_base_award", "SELECT * FROM session_drop_roll",
        "SELECT * FROM session_drop", "SELECT * FROM gear_drop_roll"
    ])
    func restOfTheWorkoutIsTheSame(sql: String) async throws {
        let off = try await Player(backLevel: 50), on = try await Player(backLevel: 50)
        try await on.wear(.mid)
        // Energy is priced against at least three earlier workouts.
        for day in 1...3 {
            let earlier = workout("day-\(day)", at: today.addingTimeInterval(Double(day - 4) * 86_400))
            try await off.finish(earlier, ladder: nil)
            try await on.finish(earlier, ladder: nil)
        }
        // One light set: chest odds stop rising at 1,250 XP, which would hide a difference.
        let small = workout("w", [Lift(sets: 1, weight: 50)])
        try await off.finish(small, ladder: nil, dropRoll: 0.04)
        try await on.finish(small, dropRoll: 0.04)
        #expect(try await (200...1_000).contains(off.effort("w")))
        let rows = try await off.rows(sql)
        #expect(!rows.isEmpty)
        #expect(try await on.rows(sql) == rows)
    }

    @Test("Workouts from before the switch keep their XP and never gain a find, edited or replayed")
    func beforeTheSwitch() async throws {
        let player = try await Player(backLevel: 50), untouched = try await Player(backLevel: 50)
        try await player.wear(.mid)
        try await player.finish(workout("w"), ladder: nil)
        try await untouched.finish(workout("w"), ladder: nil)
        try await player.edit(workout("w"), find: 0)
        try await player.replay()
        #expect(try await player.saved("w").version == ScoringVersion.current.id)
        #expect(try await !player.saved("w").json.contains("outfit"))
        #expect(try await player.chest("w").isEmpty)
        expectRatio(1, try await player.xp("w"), over: try await untouched.xp("w"))
    }

    @Test("Rescoring back to today's version undoes the engine: full XP, no outfit bonus and no find, even after an edit")
    func rescoredBack() async throws {
        let off = try await Player(backLevel: 50), on = try await Player(backLevel: 50)
        try await on.wear(.mid)
        try await off.finish(workout("w"), ladder: nil)
        try await on.finish(workout("w"), find: 0)
        let geared = try await on.xp("w")

        try await on.rescore(to: .current)
        #expect(try await on.chest("w").isEmpty)
        expectRatio(1, try await on.xp("w"), over: try await off.xp("w"))

        let longer = workout("w", [Lift(sets: 5)])
        try await off.edit(longer, ladder: nil)
        try await on.edit(longer)
        expectRatio(1, try await on.xp("w"), over: try await off.xp("w"))

        try await on.edit(workout("w"))
        try await on.rescore(to: .v9)
        #expect(try await on.chest("w") == ["late_head"])
        expectRatio(1, try await on.xp("w"), over: geared)
    }

    // MARK: Worn outfits

    @Test("A worn outfit multiplies every lifting skill the workout trains")
    func wornOutfit() async throws {
        let bare = try await Player(backLevel: 50), dressed = try await Player(backLevel: 50)
        try await dressed.wear(.mid)
        try await bare.finish(workout("w"))
        try await dressed.finish(workout("w"))
        expectRatio(2.5, try await dressed.xp("w"), over: try await bare.xp("w"))
    }

    @Test("The receipt kept with a workout shows the XP its outfit really paid")
    func receipt() async throws {
        let player = try await Player(backLevel: 50)
        try await player.wear(.mid)
        try await player.finish(workout("w"))
        let row = try #require(try await player.rows("""
            SELECT json_extract(source_workout_json, '$.totalXP') AS total FROM workout_calculation_receipt WHERE workout_id = 'w'
            """).first)
        let total: Double = row["total"], paid = try await player.xp("w").values.reduce(0, +)
        #expect(paid > 0 && abs(total - paid) < 1e-6, "\(total) on the receipt, \(paid) paid")
    }

    @Test("Pieces above the player's best level stay on but add nothing")
    func piecesOutOfReach() async throws {
        let player = try await Player(backLevel: 25)
        try await player.wear(.mid)
        try await player.finish(workout("w"))
        #expect(try await player.saved("w").input.outfit?.worn.map(\.itemID) == ["mid_head", "mid_legs"])
    }

    @Test("A level faded by a long rest still counts at its best")
    func restedPlayer() async throws {
        let player = try await Player()
        try await player.wear(.mid)
        try await player.finish(workout("last-spring", [Lift(sets: 60)], at: today.addingTimeInterval(-180 * 86_400)), ladder: nil)
        _ = try await SQLiteSkillDecayStore(database: player.database, bodyMassResolver: { _, _, _ in 80 }).evaluate(at: today, for: .owner)
        let chest = try #require(try await SQLiteSkillXPStore(database: player.database).totals(for: .owner).first { $0.skill == .chest })
        #expect(chest.level < 40 && chest.peakLevel >= 40, "level \(chest.level), best \(chest.peakLevel)")
        try await player.finish(workout("w"))
        #expect(try await player.saved("w").input.outfit?.worn.count == 5)
    }

    @Test("Another player's outfit does not count")
    func anotherPlayersOutfit() async throws {
        let player = try await Player(backLevel: 50)
        try await player.wear(.mid, as: UserID("someone-else"))
        try await player.finish(workout("w"))
        #expect(try await player.saved("w").input.outfit?.worn == [])
    }

    @Test("A lift that only a later weigh-in makes count still gets the outfit it was done in")
    func laterWeighIn() async throws {
        let bare = try await Player(backLevel: 50), dressed = try await Player(backLevel: 50)
        try await dressed.wear(.mid)
        for player in [bare, dressed] {
            try await player.finish(workout("w", [Lift(template: "assisted", weight: 200)]))
            #expect(try await player.xp("w").isEmpty)
            try await player.replay(bodyMass: 230)
        }
        expectRatio(2.5, try await dressed.xp("w"), over: try await bare.xp("w"))
    }

    @Test("An exercise later credited to another skill pays that skill with the outfit too")
    func laterReattribution() async throws {
        let bare = try await Player(backLevel: 50), dressed = try await Player(backLevel: 50)
        try await dressed.wear(.mid)
        for player in [bare, dressed] {
            try await player.finish(workout("w"))
            try await player.credit("bench", to: [.chest: 1, .forearms: 0.5])
        }
        #expect(try await bare.xp("w").keys.sorted() == ["chest", "forearms"])
        expectRatio(2.5, try await dressed.xp("w"), over: try await bare.xp("w"))
    }

    // MARK: Finds

    @Test("A winning roll puts a piece in the workout's own chest, and opening it puts the piece in the bag")
    func find() async throws {
        let player = try await Player(backLevel: 50)
        try await player.finish(workout("w"), find: 0)
        #expect(try await player.chest("w") == ["late_head"])
        let chance: Double = try #require(try await player.rows("SELECT chance FROM session_drop").first)["chance"]
        #expect(abs(chance - OutfitRules.v1.chance(gearedXP: try await player.effort("w"))) < 1e-9)
        try await player.open("w")
        let bag = try await player.rows("SELECT quantity FROM bag_item WHERE item_id = 'late_head'")
        #expect(bag.map { $0["quantity"] as Int } == [1])
    }

    @Test("Worn gear raises the odds, because it raises the XP they are read from")
    func wornGearRaisesTheOdds() async throws {
        let player = try await Player(backLevel: 50)
        try await player.wear(.mid)
        try await player.finish(workout("w", [Lift(sets: 2)]), find: 0)
        let chance: Double = try #require(try await player.rows("SELECT chance FROM session_drop").first)["chance"]
        #expect(abs(chance - OutfitRules.v1.chance(gearedXP: 2.5 * (try await player.effort("w")))) < 1e-9)
    }

    @Test("A losing roll finds nothing")
    func noFind() async throws {
        let player = try await Player(backLevel: 50)
        try await player.finish(workout("w"), find: 0.999)
        #expect(try await player.chest("w").isEmpty)
    }

    // MARK: Edits, deletions and replays

    @Test("An edit keeps the outfit and the roll the workout arrived with, and dresses an added exercise the same", arguments: [true, false])
    func editKeepsOutfitAndRoll(engineStillOn: Bool) async throws {
        let bare = try await Player(backLevel: 50), player = try await Player(backLevel: 50)
        let longer = workout("w", [Lift(), Lift(template: "squat", weight: 100)])
        try await bare.finish(longer)
        try await player.wear(.mid)
        try await player.finish(workout("w"), find: 0)
        let arrived = try #require(try await player.saved("w").input.outfit)

        try await player.undress()
        try await player.edit(longer, ladder: engineStillOn ? outfits : nil, find: 0.999)

        let edited = try await player.saved("w")
        #expect(edited.version == 9 && edited.input.outfit == arrived)
        #expect(try await player.chest("w") == ["late_head"])
        expectRatio(2.5, try await player.xp("w"), over: try await bare.xp("w"))
    }

    @Test("Shrinking a workout loses an unopened find, and undoing the edit brings the same one back")
    func editsRejudgeTheFind() async throws {
        let full = workout("w", [Lift(sets: 12)]), half = workout("w", [Lift(sets: 6)])
        let measured = try await Player(backLevel: 25)
        try await measured.finish(full)
        let odds = OutfitRules.v1.chance(gearedXP: try await measured.effort("w"))

        let player = try await Player(backLevel: 25)
        try await player.finish(full, find: odds * 0.75)
        #expect(try await player.chest("w") == ["mid_head"])
        try await player.edit(half)
        #expect(try await player.chest("w").isEmpty)
        try await player.edit(full)
        #expect(try await player.chest("w") == ["mid_head"])
    }

    @Test("Deleting a workout takes back an unopened find and leaves an opened one")
    func deletion() async throws {
        let player = try await Player(backLevel: 25)
        let unopened = workout("unopened"), opened = workout("opened", at: today.addingTimeInterval(-1800))
        try await player.finish(opened, find: 0)
        try await player.finish(unopened, find: 0)
        try await player.open("opened")
        try await player.delete(unopened)
        try await player.delete(opened)
        #expect(try await player.chest("unopened").isEmpty)
        #expect(try await player.chest("opened") == ["mid_head"])
        #expect(try await player.rows("SELECT quantity FROM bag_item WHERE item_id = 'mid_head'").map { $0["quantity"] as Int } == [1])
    }

    @Test("Replaying history changes nothing, whatever is worn by then", arguments: [
        "SELECT workout_id, skill, xp FROM xp_event ORDER BY workout_id, skill",
        "SELECT workout_id, exercise_index, set_index, skill, xp FROM workout_set_xp ORDER BY 1, 2, 3, 4",
        "SELECT * FROM workout_base_award ORDER BY workout_id", "SELECT * FROM session_drop ORDER BY workout_id, item_id",
        "SELECT * FROM workout_scoring_input ORDER BY workout_id", "SELECT * FROM rolling_best ORDER BY exercise_id"
    ])
    func replayIsStable(sql: String) async throws {
        let player = try await Player(backLevel: 50)
        try await player.finish(workout("before", at: today.addingTimeInterval(-7200)), ladder: nil)
        try await player.wear(.mid)
        try await player.finish(workout("after"), find: 0)
        try await player.undress()
        let rows = try await player.rows(sql)
        #expect(!rows.isEmpty)
        try await player.replay()
        #expect(try await player.rows(sql) == rows)
    }

    @Test("A damaged saved outfit stops the replay instead of being guessed at")
    func damagedOutfit() async throws {
        let player = try await Player(backLevel: 50)
        try await player.finish(workout("w"), find: 0)
        try await player.database.writer.write { db in
            try db.execute(sql: "UPDATE workout_scoring_input SET input_json = json_set(input_json, '$.outfit.draw.findRoll', 2.0)")
        }
        await #expect(throws: SQLiteProjectionStoreError.invalidScoringInput(workoutID: "w")) { try await player.replay() }
        #expect(try await player.chest("w") == ["late_head"])
    }

    // MARK: The forecast and the composed server

    @Test("A planned workout forecasts what the worn outfit then really pays, on a bonus weekend too", arguments: [false, true])
    func forecast(onBonusWeekend: Bool) async throws {
        let player = try await Player(backLevel: 50)
        try await player.wear(.mid)
        let planned = onBonusWeekend ? try await player.bonusWeekends(on: true) : today
        let later = planned.addingTimeInterval(86_400)
        let routine = HevyRoutine(id: "push", title: "Push", folderID: nil, updatedAt: "2026-09-01T18:00:00Z", exercises: [
            .init(index: 0, title: "Bench", exerciseTemplateID: "bench", restSeconds: 120, sets: (0..<8).map {
                .init(index: Double($0), type: .normal, weightKg: 80, reps: 8, repRange: nil)
            })
        ])
        let service = XPForecastService(
            store: SQLiteXPForecastStore(database: player.database, bodyMassResolver: { _, _, _ in 80 }), templates: EngineTemplates(),
            fetchLibrary: { HevyRoutineLibrary(routines: [routine], folders: [], fetchedAt: $0) }, connection: "test",
            configuredBodyMassKilograms: 80, outfits: outfits, now: { planned },
            bonusWeekends: SQLiteBonusWeekendStore(database: player.database))
        _ = try await service.refreshLibrary(plannedAt: nil, weekStart: nil, weekEnd: nil, timeZone: "Europe/London",
                                             energy: .normal, for: .owner)
        let session = try #require(try await service.routineDetail(
            routineID: "push", planID: nil, plannedAt: later, timeZone: "Europe/London", energy: .normal, for: .owner).session)

        try await player.finish(workout("w", at: later))
        #expect(session.scoringContext?.scoringVersion == 9)
        #expect(session.scoringContext?.trainingMultiplier == (onBonusWeekend ? 1.5 : nil))
        expectRatio(1, Dictionary(uniqueKeysWithValues: session.skills.map { ($0.skill, $0.xp) }), over: try await player.xp("w"))
    }

    // MARK: Bonus weekends

    @Test("A bonus weekend pays half as much again on top of a worn outfit, and leaves the odds of a find alone")
    func bonusWeekend() async throws {
        let usual = try await Player(backLevel: 50), boosted = try await Player(backLevel: 50)
        let saturday = try await boosted.bonusWeekends(on: true)
        for player in [usual, boosted] {
            try await player.wear(.mid)
            try await player.finish(workout("w", [Lift(sets: 2)], at: saturday), find: 0)
        }
        expectRatio(1.5, try await boosted.xp("w"), over: try await usual.xp("w"))
        let logged = try #require(try await SQLiteWorkoutHistoryStore(database: boosted.database).workout(id: "w", for: .owner))
        #expect(logged.bonusWeekend?.contains(saturday) == true)
        #expect(try await abs(logged.totalXP - boosted.xp("w").values.reduce(0, +)) < 1e-6)
        let finds = "SELECT item_id, chance FROM session_drop"
        let find = try #require(try await usual.rows(finds).first), odds: Double = find["chance"]
        #expect(odds < 0.15, "a longer workout reaches the 20% limit, where more XP would change nothing")
        #expect(try await boosted.rows(finds) == [find])
    }

    @Test("It pays a run half as much again too")
    func bonusWeekendRun() async throws {
        let usual = try await Player(), boosted = try await Player()
        let saturday = try await boosted.bonusWeekends(on: true)
        for player in [usual, boosted] { try await player.run(at: saturday) }
        expectRatio(1.5, try await boosted.xp(Run.id), over: try await usual.xp(Run.id))
    }

    @Test("A workout keeps its bonus weekend when it is edited or replayed after they are turned off")
    func bonusWeekendIsKept() async throws {
        let usual = try await Player(backLevel: 50), boosted = try await Player(backLevel: 50)
        let saturday = try await boosted.bonusWeekends(on: true), tuesday = saturday.addingTimeInterval(3 * 86_400)
        let longer = workout("w", [Lift(), Lift(template: "squat", weight: 100)], at: saturday)
        for player in [usual, boosted] {
            try await player.wear(.mid)
            try await player.finish(workout("w", at: saturday))
        }
        try await boosted.bonusWeekends(on: false, at: tuesday)
        for player in [usual, boosted] {
            try await player.edit(longer, at: tuesday)
            try await player.replay(at: tuesday)
        }
        #expect(try await boosted.xp("w").keys.contains("quads"))
        expectRatio(1.5, try await boosted.xp("w"), over: try await usual.xp("w"))
    }

    // MARK: Runs, rows and rides

    /// What a lifting skill is paid now, over what it was paid before, for a level 1 player.
    private static let setRate = 0.25 * ScoringVersion.v9.levelMultiplier(for: .chest, atLevel: 1) / ScoringVersion.v7.levelMultiplier(forLevel: 1)

    private func expectSetRate(_ paid: [String: Double], over before: [String: Double], sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(before.keys.contains("quads") && before.keys.contains("endurance"), sourceLocation: sourceLocation)
        for (kind, rate) in [(true, Self.setRate), (false, 1)] {
            let keep = { (row: (key: String, value: Double)) in Skill(rawValue: row.key)!.isLifting == kind }
            expectRatio(rate, paid.filter(keep), over: before.filter(keep), sourceLocation: sourceLocation)
        }
    }

    @Test("A run from Apple Health pays leg skills at the rate of a set, and its own skills as before")
    func healthRun() async throws {
        let before = try await Player(), player = try await Player()
        try await before.run(ladder: nil)
        try await player.run()
        try await expectSetRate(player.xp(Run.id), over: before.xp(Run.id))
        #expect(try await player.rows("SELECT scoring_version FROM activity").first?["scoring_version"] == 9)
        for runner in [before, player] {
            let receipt = try await runner.database.writer.read { try readActivityReceipt(activityID: Run.id, in: $0, for: .owner) }
            let basis = try #require(receipt?.basis, "The receipt must still say how the XP was worked out")
            let shown = Dictionary(uniqueKeysWithValues: basis.skills.map { ($0.skill, $0.earnedXP) })
            expectRatio(1, shown, over: try await runner.xp(Run.id))
        }
        #expect(try await before.rows("SELECT scoring_version FROM activity").first?["scoring_version"] == ScoringVersion.current.id)
    }

    @Test("So does a run logged in a Hevy workout")
    func hevyRun() async throws {
        var session = workout("w")
        session = HevyWorkout(id: "w", title: "w", startTime: session.startTime, endTime: session.endTime, exercises: session.exercises! + [
            HevyExercise(title: "Running", exerciseTemplateID: "AC1BB830",
                         sets: [HevySet(type: .normal, distanceMeters: 5000, durationSeconds: 1800)])
        ])
        let before = try await Player(), player = try await Player()
        try await before.finish(session, ladder: nil)
        try await player.finish(session)
        try await expectSetRate(player.xp("activity-hevy-w-1"), over: before.xp("activity-hevy-w-1"))
    }

    @Test("Sending the same run again changes nothing, even if it first arrived before the switch", arguments: [true, false])
    func runSentTwice(engineWasOn: Bool) async throws {
        let player = try await Player()
        try await player.run(ladder: engineWasOn ? outfits : nil)
        let first = try await player.xp(Run.id)
        guard case .duplicate = try await player.run() else { Issue.record("the phone would show an error"); return }
        #expect(try await player.xp(Run.id) == first)
    }

    // MARK: Lost fights

    @Test("A lost fight never takes an outfit piece, worn or spare, and still takes the rest")
    func lostFight() async throws {
        let loot = [ItemStack(itemID: "plate_cuirass", quantity: 2), ItemStack(itemID: "stew", quantity: 5)]
        let leather = Set(OutfitLadder.live.pieces(in: .early).map(\.id))

        let result = try await Player().loseFight(ladder: .live, carrying: loot)
        #expect(result.dropped == [ItemStack(itemID: "stew", quantity: 2)])
        #expect(result.bag.stacks.contains(loot[0]))
        #expect(Set(result.bag.worn.map(\.itemID)) == Set(leather.map(\.rawValue)))

        // Prayer and Endurance gear is as safe, and does not use up a place among the three dearest things.
        let robes = ItemStack(itemID: "abbey_robe", quantity: 2)
        let robed = try await Player().loseFight(ladder: .live, carrying: loot + [robes])
        #expect(robed.dropped == result.dropped && robed.bag.stacks.contains(robes))

        let engineOff = try await Player().loseFight(ladder: nil, carrying: loot)
        #expect(!leather.isDisjoint(with: engineOff.dropped.map(\.itemID)), "with the engine off, fights work as before")
    }

    @Test("The composed server scores with the outfits it is given, and as today without them", arguments: [true, false])
    func composedServer(engine: Bool) async throws {
        let player = try await Player(backLevel: 10)
        let archive = FileManager.default.temporaryDirectory.appendingPathComponent("gear-engine-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: archive) }
        let stores = SQLiteStoreSet(
            database: player.database, user: .owner, energyXPDeadlinePolicy: .default, now: { today },
            projectionBodyMassResolver: { _, _, _ in 80 }, outfits: engine ? outfits : nil,
            refreshExerciseTemplates: { EngineTemplates.all })
        let composition = try await ServerComposition.build(
            stores: stores.stores,
            settings: ServerSettings(webhookSecret: "secret", webhookPath: "/hook", readAPIKey: "read", appWriteAPIKey: "write",
                                     notificationWriteAPIKey: "notify", bodyMassKilograms: 80, failedIngestRetryInterval: .seconds(60),
                                     energyXPDeadlinePolicy: .default, archiveDirectory: archive, activityScoringEnabled: true),
            fetchWorkout: { workout($0) }, currentUser: SingleOwnerUserResolver(), now: { today },
            outfits: engine ? outfits : nil, logger: .init(label: "test.gear-engine"))
        try await composition.scoringProcessor.process(workoutID: "w")
        let saved = try await player.saved("w")
        #expect(saved.version == (engine ? 9 : ScoringVersion.current.id))
        #expect((saved.input.outfit != nil) == engine)
        let run = Run.submission(at: today)
        _ = try await stores.healthActivities.record(
            run, record: HealthActivities.validate(run, now: today), receivedAt: today, for: .owner)
        #expect(try await player.rows("SELECT scoring_version FROM activity").first?["scoring_version"] == saved.version)
        #expect(stores.fights.outfits == (engine ? outfits : nil))

        // The app is told what the worn outfit adds, and told nothing when it adds nothing.
        try await player.wear(.early)
        try await Application(router: composition.router).test(.router) { client in
            func bag(_ response: TestResponse) throws -> Double? {
                try APIJSONCoding.decode(BagPayload.self, from: Data(response.body.readableBytesView)).liftingXPMultiplier
            }
            try await client.execute(uri: "/bag", method: .get, headers: [.authorization: "read"]) { response in
                let multiplier = try bag(response)
                #expect((multiplier != nil) == engine)
                if let multiplier { #expect(abs(multiplier - 1.5) < 1e-12) }
            }
            try await client.execute(uri: "/skills/chest/ledger", method: .get, headers: [.authorization: "read"]) { response in
                let page = try JSONDecoder().decode(SkillLedgerPayload.self, from: Data(response.body.readableBytesView))
                #expect(page.activeEffects.map(\.detail) == (engine ? ["+50% Chest XP from every lift"] : []))
            }
            try await client.execute(uri: "/skills/endurance/ledger", method: .get, headers: [.authorization: "read"]) { response in
                let page = try JSONDecoder().decode(SkillLedgerPayload.self, from: Data(response.body.readableBytesView))
                #expect(page.activeEffects.isEmpty)
            }
            try await client.execute(uri: "/bag/worn/head", method: .put,
                                     headers: [.authorization: "write", .contentType: "application/json"],
                                     body: ByteBuffer(string: #"{"itemID":null}"#)) { response in
                let multiplier = try bag(response)
                #expect((multiplier != nil) == engine)
                if let multiplier { #expect(abs(multiplier - pow(1.5, 0.8)) < 1e-12) }
            }
        }
    }

    @Test("A worn piece out of reach adds nothing to the boost the app shows")
    func outOfReachBoost() async throws {
        let player = try await Player(backLevel: 79)
        try await player.wear(.end)
        let router = WebhookRouter.build(
            ingest: WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "secret"), ledger: InMemoryIngestLedger(),
                                         processor: Unprocessed(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner()),
            webhookPath: "/hook", xpStore: SQLiteSkillXPStore(database: player.database), readAPIKey: "read",
            bag: SQLiteFightStore(database: player.database, equipment: SQLiteEquipmentStore(database: player.database)), outfits: outfits)
        try await Application(router: router).test(.router) { client in
            try await client.execute(uri: "/bag", method: .get, headers: [.authorization: "read"]) { response in
                let bag = try APIJSONCoding.decode(BagPayload.self, from: Data(response.body.readableBytesView))
                #expect(bag.worn.count == 5)
                // Level 79 allows the head and hands pieces only.
                #expect(abs(try #require(bag.liftingXPMultiplier) - pow(7, 0.4)) < 1e-12)
            }
        }
    }

    private struct Unprocessed: WorkoutProcessor { func process(workoutID: String) async throws {} }
}

/// How the outfits wear out in those workouts, and how a campfire mends them
/// (`it-degradation`, `docs/product/2026-12-28-points-and-wear.md`).
@Suite("Gear wear: real workouts")
struct GearWearRecordTests {
    /// Five Ironbound-strength pieces against the same five when good.
    private static func share(_ left: Double) -> Double {
        let full = pow(2.5, 0.2)
        return pow((1 + (full - 1) * left) / full, 5)
    }

    private static func small(_ number: Int) -> HevyWorkout {
        workout("w\(number)", [Lift(sets: 1, weight: 20)], at: today.addingTimeInterval(Double(number) * 3600))
    }

    /// Someone in all five pieces who does `workouts` small workouts, an hour apart.
    private static func player(gearWears: Bool, rested: Bool, workouts: Int) async throws -> Player {
        let player = try await Player(backLevel: 50, gearWears: gearWears)
        try await player.wear(.mid)
        if rested { try await rest(player) }
        for number in 0..<workouts { try await player.finish(small(number)) }
        return player
    }

    /// As `SQLiteJourneyStore` writes a campfire reached on the road.
    private static func rest(_ player: Player, at date: Date = today.addingTimeInterval(-60)) async throws {
        try await player.database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO journey_node_event (user_id, region_id, leg, kind, spend_ordinal, occurred_at) VALUES (?, 'lowlands', 2, 'rest', 1, ?)
                """, arguments: [UserID.owner.rawValue, date.timeIntervalSince1970])
        }
    }

    private static func store(_ player: Player) -> SQLiteGearMendStore {
        SQLiteGearMendStore(database: player.database, ladder: outfits, isOpen: player.gearWears)
    }

    private static func wear(_ player: Player) async throws -> Set<Int>? {
        try await store(player).wear(for: .owner).map { Set($0.values) }
    }

    private static func request(_ number: Int, _ item: ItemID, _ payWith: MendPayment) -> MendRequest {
        MendRequest(transactionID: "mend-11111111-1111-4111-8111-00000000000\(number)", itemID: item, payWith: payWith)
    }

    @Test("Nothing wears for a player today, nor before a campfire can mend: every workout pays what it always did")
    func nothingWearsYet() async throws {
        let plain = try await Self.player(gearWears: false, rested: false, workouts: 21)
        let today = try await Self.player(gearWears: false, rested: true, workouts: 21)
        let noCampfire = try await Self.player(gearWears: true, rested: false, workouts: 21)
        for player in [today, noCampfire] {
            for id in ["w0", "w20"] {
                #expect(try await player.xp(id) == plain.xp(id))
                #expect(try await player.saved(id).json == plain.saved(id).json)
                #expect(try await !player.saved(id).json.contains("wear"))
            }
            #expect(try await Self.wear(player) == nil)
            let mending = try await Self.store(player).mending(for: .owner)
            #expect(!mending.canMend && mending.pieces.isEmpty)
        }
        #expect(try await Self.store(today).mend(Self.request(1, "mid_head", .spare), at: .now, for: .owner) == .refused(.closed))
        #expect(try await Self.store(noCampfire).mend(Self.request(1, "mid_head", .spare), at: .now, for: .owner) == .refused(.noCampfire))

        // The first rest starts the count at nothing, whatever was done before it.
        try await Self.rest(noCampfire, at: Self.small(20).endDate!.addingTimeInterval(60))
        #expect(try await Self.wear(noCampfire) == [])
        try await noCampfire.finish(Self.small(21))
        #expect(try await Self.wear(noCampfire) == [1])
    }

    @Test("An outfit pays nine tenths of its bonus from the twenty-first workout, and earlier workouts keep their XP")
    func wearsOut() async throws {
        let plain = try await Self.player(gearWears: false, rested: true, workouts: 21)
        let player = try await Self.player(gearWears: true, rested: true, workouts: 21)
        expectRatio(1, try await player.xp("w19"), over: try await plain.xp("w19"))
        expectRatio(Self.share(0.9), try await player.xp("w20"), over: try await plain.xp("w20"))
        #expect(try await player.saved("w20").input.outfit?.worn.map(\.wear) == Array(repeating: 20, count: 5))

        // Nothing that works history out again wears it further, or pays it again at today's strength.
        let paid = [try await player.xp("w0"), try await player.xp("w20")]
        try await player.edit(Self.small(3))
        try await player.replay()
        #expect(try await Self.wear(player) == [21])
        expectRatio(1, try await player.xp("w0"), over: paid[0])
        expectRatio(1, try await player.xp("w20"), over: paid[1])

        // A run adds nothing to the outfit's work, and a deleted workout gives its wear back.
        try await player.run(at: today.addingTimeInterval(40 * 3600))
        try await player.finish(workout("treadmill", [Lift(template: "AC1BB830")], at: today.addingTimeInterval(41 * 3600)))
        try await player.delete(Self.small(5))
        try await player.delete(Self.small(6))
        #expect(try await Self.wear(player) == [19])
        // Level 50 or not, the next workout is good again.
        try await player.finish(Self.small(60))
        #expect(try await player.saved("w60").input.outfit?.worn.first == WornOutfitPiece(itemID: "mid_head", multiplier: pow(2.5, 0.2), wear: 19))
    }

    @Test("Kinetics or a spare copy make one piece as good as new, once, and nothing else changes")
    func mending() async throws {
        let player = try await Self.player(gearWears: true, rested: true, workouts: 19), store = Self.store(player)
        let date = Self.small(22).endDate!.addingTimeInterval(60)
        func mend(_ number: Int, _ item: ItemID, _ payWith: MendPayment) async throws -> MendResult {
            try await store.mend(Self.request(number, item, payWith), at: date, for: .owner)
        }
        #expect(try await mend(1, "mid_head", .spare) == .refused(.stillGood))
        for number in 19..<22 { try await player.finish(Self.small(number)) }
        #expect(try await mend(1, "mid_head", .spare) == .refused(.noSpare))
        #expect(try await mend(1, "mid_head", .kinetics) == .refused(.insufficientKinetics))
        #expect(try await mend(1, "late_head", .kinetics) == .refused(.notHeld))
        #expect(try await mend(1, "bread", .kinetics) == .refused(.notMendable))
        #expect(try await player.rows("SELECT * FROM gear_mend").isEmpty)

        try await player.database.writer.write { db in
            try db.execute(sql: "UPDATE bag_item SET quantity = 2 WHERE item_id = 'mid_body'")
            try db.execute(sql: """
                INSERT INTO kinetics_forge
                    (user_id, workout_id, current_units, eligible_units, forged, remainder_before, remainder_after, balance_after)
                VALUES (?, 'seed', ?, ?, 10, 0, 0, 10)
                """, arguments: [UserID.owner.rawValue, 10 * Kinetics.unitsPerCoin, 10 * Kinetics.unitsPerCoin])
        }
        let before = try await store.mending(for: .owner)
        #expect(before.canMend && before.pieces.map(\.itemID) == ["mid_head", "mid_body", "mid_legs", "mid_hands", "mid_feet"])
        #expect(before.pieces[1] == MendingPiecePayload(itemID: "mid_body", condition: .worn, workouts: 22, nextStepAt: 40,
                                                        mendThousandths: 4_000, spares: 1))

        guard case .mended(let paid) = try await mend(1, "mid_head", .kinetics), case .mended(let swapped) = try await mend(2, "mid_body", .spare)
        else { Issue.record("both should be mended"); return }
        #expect(!paid.duplicate && paid.mending.balanceThousandths == before.balanceThousandths - 4_000)
        #expect(swapped.mending.balanceThousandths == paid.mending.balanceThousandths)
        #expect(swapped.mending.pieces.map(\.workouts) == [0, 0, 22, 22, 22] && swapped.mending.pieces.map(\.spares) == [0, 0, 0, 0, 0])
        #expect(try await player.rows("SELECT quantity, worn_slot FROM bag_item WHERE item_id = 'mid_body' AND quantity = 1 AND worn_slot = 'body'").count == 1)

        // Asked again, it answers and takes nothing; under another piece or payment the id is refused.
        guard case .mended(let again) = try await mend(1, "mid_head", .kinetics) else { Issue.record("a retry should be answered"); return }
        #expect(again.duplicate && again.mending == swapped.mending)
        #expect(try await mend(1, "mid_legs", .kinetics) == .conflict)
        #expect(try await mend(1, "mid_head", .spare) == .conflict)
        #expect(try await SQLiteGearMendStore(database: player.database, ladder: outfits).mend(
            Self.request(2, "mid_body", .spare), at: date, for: .owner) != .refused(.closed), "A mending already made is still answered after closing")

        try await player.finish(Self.small(30))
        #expect(try await player.saved("w30").input.outfit?.worn.map(\.wear) == [0, 0, 22, 22, 22])
    }

    @Test("The app's boost, a plan and the mending page all read the gear as worn as it is")
    func served() async throws {
        let player = try await Self.player(gearWears: true, rested: true, workouts: 20)
        let inputs = try await SQLiteXPForecastStore(database: player.database, bodyMassResolver: { _, _, _ in 80 }, gearWears: true)
            .inputs(at: today.addingTimeInterval(86_400), for: .owner)
        #expect(inputs.gearWear?.count == 5 && inputs.gearWear?["mid_head"] == 20)
        #expect(try await SQLiteXPForecastStore(database: player.database, bodyMassResolver: { _, _, _ in 80 })
            .inputs(at: today.addingTimeInterval(86_400), for: .owner).gearWear == nil)

        func router(_ store: SQLiteGearMendStore?) -> some ApplicationProtocol {
            Application(router: WebhookRouter.build(
                ingest: WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "secret"), ledger: InMemoryIngestLedger(),
                                             processor: Unprocessed(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner()),
                webhookPath: "/hook", xpStore: SQLiteSkillXPStore(database: player.database), readAPIKey: "read", appWriteAPIKey: "write",
                bag: SQLiteFightStore(database: player.database, equipment: SQLiteEquipmentStore(database: player.database)),
                outfits: outfits, gearMending: store))
        }
        func body(_ id: String, _ payWith: String) -> ByteBuffer {
            ByteBuffer(string: #"{"transactionID":"\#(id)","itemID":"mid_head","payWith":"\#(payWith)"}"#)
        }
        let id = Self.request(1, "mid_head", .spare).transactionID
        try await router(Self.store(player)).test(.router) { client in
            func boost() async throws -> Double? {
                let response = try await client.execute(uri: "/bag", method: .get, headers: [.authorization: "read"])
                return try APIJSONCoding.decode(BagPayload.self, from: Data(response.body.readableBytesView)).liftingXPMultiplier
            }
            #expect(abs(try #require(try await boost()) - 2.5 * Self.share(0.9)) < 1e-12)
            let page = try await client.execute(uri: "/mending", method: .get, headers: [.authorization: "read"])
            let mending = try APIJSONCoding.decode(MendingPayload.self, from: Data(page.body.readableBytesView))
            #expect(mending.canMend && mending.pieces.allSatisfy { $0.condition == .worn })

            for (sent, key, status) in [(body(id, "spare"), "read", HTTPResponse.Status.unauthorized), (body("shop-1", "spare"), "write", .badRequest),
                                        (body(id, "gold"), "write", .badRequest), (body(id, "spare"), "write", .conflict)] {
                #expect(try await client.execute(uri: "/mending", method: .post, headers: [.authorization: key], body: sent).status == status)
            }
            try await player.database.writer.write { try $0.execute(sql: "UPDATE bag_item SET quantity = 2 WHERE item_id = 'mid_head'") }
            let mended = try await client.execute(uri: "/mending", method: .post, headers: [.authorization: "write"], body: body(id, "spare"))
            #expect(mended.status == .ok)
            #expect(try APIJSONCoding.decode(MendReceipt.self, from: Data(mended.body.readableBytesView)).mending.pieces.first?.condition == .good)
        }
        try await router(nil).test(.router) { client in
            #expect(try await client.execute(uri: "/mending", method: .get, headers: [.authorization: "read"]).status == .serviceUnavailable)
            #expect(try await client.execute(uri: "/mending", method: .post, headers: [.authorization: "write"], body: body(id, "spare"))
                .status == .serviceUnavailable)
        }
    }

    private struct Unprocessed: WorkoutProcessor { func process(workoutID: String) async throws {} }
}
