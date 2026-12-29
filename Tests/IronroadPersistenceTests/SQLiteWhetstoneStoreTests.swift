import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// `it-charged-items`: a Whetstone doubles one skill's earned XP until it has
/// paid half a level. Each test sets a second database, `plain`, beside the
/// first, scored the same way with no stone at work.
@Suite("Whetstones")
struct SQLiteWhetstoneStoreTests {
    private let date = t0
    private var now: Date { date.addingTimeInterval(3 * 86_400) }
    private let other = try! UserID("whetstone-other")
    private let requestID = "whetstone-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

    // MARK: - Using one

    @Test("Using one takes it from the bag and sets its charge at the level shown; a retry changes nothing")
    func usingOne() async throws {
        let database = try await start(level: 94, stones: 2)
        let first = try await used(database, on: .chest, id: requestID)
        #expect(first.stone == WhetstoneAtWork(skill: .chest, level: 94, charge: 413_472, left: 413_472, usedAt: date))
        #expect(first.bag.stacks == [ItemStack(itemID: Whetstone.itemID, quantity: 1)])
        #expect(!first.duplicate)

        let again = try await used(database, on: .chest, id: requestID)
        #expect(again.duplicate && again.stone == first.stone && again.bag == first.bag)
        #expect(try await use(database, on: .back, id: requestID) == .conflict)
        #expect(try await listed(database) == WhetstonesPayload(canUse: true, atWork: [first.stone], payments: []))
    }

    @Test("A skill has one stone at work at a time, and a stone it cannot use stays in the bag")
    func refusals() async throws {
        let database = try await start(level: 94, stones: 2)
        _ = try await used(database, on: .chest)
        #expect(try await use(database, on: .chest) == .refused(.alreadyAtWork))
        _ = try await used(database, on: .back)
        #expect(try await use(database, on: .quads) == .refused(.notHeld))

        let finished = try await start(level: 99, stones: 1)
        #expect(try await use(finished, on: .chest) == .refused(.skillAtMaximumLevel))
        #expect(try await held(finished) == 1)
    }

    @Test("Each player's stones are their own, even under one request id")
    func scopedByUser() async throws {
        let database = try await start(level: 50, stones: 1)
        try await database.writer.write { db in try bagAdjust(db, item: Whetstone.itemID, by: 1, at: date, for: other) }
        _ = try await used(database, on: .chest, id: requestID)
        let second = try await used(database, on: .chest, id: requestID, user: other)
        #expect(!second.duplicate)
        try await score(database, bench("w1"))
        #expect(try await listed(database).payments.map(\.workoutID) == ["w1"])
        let theirs = try await listed(database, user: other)
        #expect(theirs.payments.isEmpty && theirs.atWork.map(\.left) == [42])
    }

    // MARK: - Paying

    @Test("A session's XP in the skill is paid again, and nothing else about the session moves")
    func paysTheSessionAgain() async throws {
        let (database, plain) = (try await start(level: 60, stones: 1), try await start(level: 60, stones: 1))
        let charge = Double(try await used(database, on: .chest).stone.charge)
        for database in [database, plain] { try await score(database, bench("w1")) }

        let earned = try #require(try await xp(plain, "w1")["chest"])
        let payment = try #require(try await listed(database).payments.first)
        #expect(payment.workoutID == "w1" && payment.skill == .chest && payment.paidAt == now && isClose(payment.xp, earned))
        #expect(isClose(try #require(try await listed(database).atWork.first).left, charge - earned))
        // The session's own XP, its Kinetics and its pets never count the bonus.
        for sql in ["SELECT skill, xp FROM xp_event WHERE workout_id = 'w1' ORDER BY skill",
                    "SELECT skill, xp_bonus FROM muscle_memory_event ORDER BY skill",
                    "SELECT eligible_units, forged FROM kinetics_forge ORDER BY workout_id",
                    "SELECT skill, peak_earned_xp_after FROM skill_pet ORDER BY skill"] {
            let (paid, ordinary) = (try await rows(database, sql), try await rows(plain, sql))
            #expect(paid == ordinary, "\(sql)")
        }
        let page = try await SQLiteSkillLedgerStore(database: database).entries(for: .chest, awardLimit: 10, user: .owner)
        #expect(page.entries.map(\.workoutTitle).contains("Whetstone"))
    }

    @Test("The last of a stone is paid and it is finished, and then the skill can have another")
    func runsOut() async throws {
        let database = try await start(level: 60, stones: 2)
        _ = try await used(database, on: .chest)
        try await database.writer.write { db in try db.execute(sql: "UPDATE whetstone_use SET remaining = 10") }
        try await score(database, bench("w1"))
        #expect(try await listed(database).payments.map(\.xp) == [10])
        #expect(try await listed(database).atWork.isEmpty)
        try await score(database, bench("w2", after: 1))
        #expect(try await listed(database).payments.count == 1)
        _ = try await used(database, on: .chest)
    }

    @Test("A weekend, a comeback and a shake together use only the XP the session would have earned without them")
    func boostsAreNotDoubled() async throws {
        let (database, plain) = (try await start(level: 60, stones: 1), try await start(level: 60, stones: 0))
        try await SQLiteComebackStore(database: database).configure(enabled: true, at: date.addingTimeInterval(-60 * 86_400))
        for database in [database, plain] { try await score(database, bench("before", after: -8)) }
        try await database.writer.write { db in
            try bagAdjust(db, item: "creatine_shake", by: 1, at: date, for: .owner)
            let weekend = date.addingTimeInterval(-86_400).timeIntervalSince1970
            try db.execute(sql: "INSERT INTO bonus_weekend_schedule (starts_at, year) VALUES (?, 2025)", arguments: [weekend])
            try db.execute(sql: "INSERT INTO bonus_weekend_source (user_id, workout_id, starts_at, factor) VALUES ('owner', 'w1', ?, 1.5)",
                           arguments: [weekend])
        }
        let drink = ItemDrinkRequest(requestID: UUID().uuidString, itemID: "creatine_shake")
        guard case .drunk = try await SQLiteItemDrinkStore(database: database).drink(drink, at: date, for: .owner) else {
            Issue.record("Drink refused"); return
        }
        _ = try await used(database, on: .chest)
        for database in [database, plain] { try await score(database, bench("w1")) }

        let ordinary = try #require(try await xp(plain, "w1")["chest"])
        #expect(isClose(try #require(try await xp(database, "w1")["chest"]), ordinary * 1.5 * 2 * 1.1))
        #expect(isClose(try #require(try await listed(database).payments.first).xp, ordinary))
    }

    @Test("Low Energy lowers the bonus with the XP it matches")
    func lowEnergy() async throws {
        let database = try await start(level: 60, stones: 1)
        _ = try await used(database, on: .chest)
        let started = date.addingTimeInterval(-3_600)
        let snapshot = RecoveryEnergySnapshotUploadPayload(
            snapshotID: UUID().uuidString.lowercased(), storeInstanceID: "phone", ledgerRevision: 1, balance: 22,
            asOf: started.addingTimeInterval(-1), workoutCursor: 0, passiveAnchor: started.addingTimeInterval(-100))
        _ = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(
            snapshot, body: JSONEncoder().encode(snapshot), receivedAt: started, for: .owner)
        try await score(database, bench("w1"))
        let multiplier = try #require(try await number(database, """
            SELECT multiplier_numerator * 1.0 / multiplier_denominator FROM recovery_energy_xp_outcome WHERE workout_id = 'w1'
            """))
        #expect(multiplier < 1)
        let earned = try #require(try await xp(database, "w1")["chest"])
        #expect(isClose(try #require(try await listed(database).payments.first).xp, earned * multiplier))
    }

    @Test("An edit, a rescore, a changed Energy check and a deletion leave the bonus and the charge as they were")
    func corrections() async throws {
        let database = try await start(level: 60, stones: 1)
        _ = try await used(database, on: .chest)
        try await score(database, bench("w1"))
        let paid = try await rows(database, "SELECT workout_id, xp FROM xp_event WHERE workout_id LIKE 'whetstone:%'")
        let left = try await rows(database, "SELECT remaining, finished_at FROM whetstone_use")
        #expect(paid.count == 1)

        _ = try await processor(database, bench("w1", reps: 9)).reingest(workoutID: "w1", causeKey: "edit", at: now)
        try await replay(database)
        try await database.writer.write { db in
            try db.execute(sql: """
                UPDATE recovery_energy_xp_outcome
                SET status = 'applied', pre_workout_balance = 50, tier = 'normal', multiplier_numerator = 1, multiplier_denominator = 2,
                    energy_rules_version = 1, store_instance_id = 'phone', ledger_revision = 0, workout_cursor = 0,
                    computed_at = ?, evidence_status = 'complete', finalized_at = ?
                WHERE workout_id = 'w1'
                """, arguments: [now.timeIntervalSince1970, now.timeIntervalSince1970])
            #expect(db.changesCount == 1)
        }
        try await replay(database)
        #expect(try await processor(database, bench("w1")).markDeleted(workoutID: "w1", causeKey: "delete", at: now) != nil)
        #expect(try await rows(database, "SELECT workout_id, xp FROM xp_event WHERE workout_id LIKE 'whetstone:%'") == paid)
        #expect(try await rows(database, "SELECT remaining, finished_at FROM whetstone_use") == left)
    }

    @Test("A workout deleted by itself takes what the stone paid on it, and the stone stays as worn as it is")
    func deletedByItself() async throws {
        let database = try await start(level: 60, stones: 1)
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: "a-read-key", at: date)
        _ = try await used(database, on: .chest)
        for (day, id) in ["w1", "w2"].enumerated() { try await score(database, bench(id, after: Double(day))) }
        let paid = try await listed(database).payments, worn = try await rows(database, "SELECT remaining, finished_at FROM whetstone_use")
        #expect(Set(paid.map(\.workoutID)) == ["w1", "w2"])
        let bonus = try #require(paid.first { $0.workoutID == "w1" }).xp

        let data = SQLitePlayerDataStore(database: database, provider: SQLiteBodyMassProvider(database: database))
        let asked = try await data.previewWorkout("w1", at: now, for: .owner)
        #expect(asked.xpBefore - asked.xpAfter > bonus)
        _ = try await data.deleteWorkout("w1", stamp: asked.stamp, at: now, for: .owner)
        #expect(try await listed(database).payments.map(\.workoutID) == ["w2"])
        #expect(try await rows(database, "SELECT source_id FROM energy_history_source WHERE source_id LIKE 'whetstone:%:w1'").isEmpty)
        #expect(try await rows(database, "SELECT remaining, finished_at FROM whetstone_use") == worn)
    }

    /// What to do about these is Ollie's to say. Until then nothing takes it.
    @Test("A workout deleted before keeps what the stone paid on it, whatever is replayed or deleted now")
    func deletedBefore() async throws {
        let database = try await start(level: 60, stones: 1)
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: "a-read-key", at: date)
        _ = try await used(database, on: .chest)
        for (day, id) in ["w1", "w2"].enumerated() { try await score(database, bench(id, after: Double(day))) }
        #expect(try await processor(database, bench("w1")).markDeleted(workoutID: "w1", causeKey: "delete", at: now) != nil)
        let bonus = "SELECT workout_id, xp FROM xp_event WHERE workout_id LIKE 'whetstone:%:w1'"
        let paid = try await rows(database, bonus)
        #expect(paid.count == 1)

        try await replay(database)
        let data = SQLitePlayerDataStore(database: database, provider: SQLiteBodyMassProvider(database: database))
        let asked = try await data.previewWorkout("w2", at: now, for: .owner)
        _ = try await data.deleteWorkout("w2", stamp: asked.stamp, at: now, for: .owner)
        let hidden = try await data.hiddenWorkouts(at: now, for: .owner)
        _ = try await data.deleteHiddenWorkouts(stamp: hidden.stamp, at: now, for: .owner)
        #expect(try await rows(database, bonus) == paid)
    }

    @Test("A workout that fails halfway pays nothing and uses none of the stone",
          arguments: [SQLiteInitialScoreFailpoint.afterEventShell, .afterEnergyHistory])
    func failedCommit(failpoint: SQLiteInitialScoreFailpoint) async throws {
        let database = try await start(level: 60, stones: 1)
        let charge = Double(try await used(database, on: .chest).stone.charge)
        let failing = SQLiteWorkoutScoreStore(
            database: database, bodyMassResolver: { _, _, _ in 80 }, now: { now }, user: .owner,
            eventIDGenerator: { "evt_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" }, initialScoreFailpoint: failpoint, pilotDropRoll: { 0.999 })
        await #expect(throws: SQLiteInitialScoreInjectedFailure.self) {
            try await processor(database, bench("w1"), store: failing).process(workoutID: "w1")
        }
        let listed = try await listed(database)
        #expect(listed.payments.isEmpty && listed.atWork.map(\.left) == [charge])
        #expect(try await rows(database, "SELECT * FROM whetstone_roll").isEmpty)
    }

    @Test("A recorded activity and a Health session are paid as a workout is")
    func otherSessions() async throws {
        let database = try await start(level: 60, stones: 2, skills: [.back, .endurance])
        for skill in [Skill.back, .endurance] { _ = try await used(database, on: skill) }
        try arrive(healthRow(), database)
        let row = try await xp(database, "activity-health-a")
        let first = try await listed(database).payments
        #expect(isClose(try #require(first.first { $0.skill == .back }).xp, try #require(row["back"])))
        #expect(first.allSatisfy { $0.workoutID == "activity-health-a" })

        let source = HealthSessionTestSupport.endurance
        let request = DerivedAwardRequest(awardID: "derived-1", source: source.id, skill: .endurance, xp: 500,
                                          occurredAt: date.addingTimeInterval(86_400), formulaVersion: 1)
        _ = try await SQLiteDerivedAwardStore(database: database, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
            .record(request, source: source, receivedAt: now, for: .owner)
        let earned = try #require(try await xp(database, "derived-1")["endurance"])
        #expect(isClose(try #require(try await listed(database).payments.first { $0.workoutID == "derived-1" }).xp, earned))
    }

    @Test("A result whose level came from the bonus says so, and installed phones accept it")
    func levelFromTheBonus() async throws {
        let probe = try await start(level: 60, stones: 0)
        try await score(probe, bench("w1"))
        let earned = try #require(try await xp(probe, "w1")["chest"])
        // One session short of level 61 by half that session again.
        let held = Double(LevelCurve.xp(forLevel: 61)) - earned * 1.5
        let (database, plain) = (try await start(xp: held, stones: 1), try await start(xp: held, stones: 0))
        _ = try await used(database, on: .chest)
        for (database, level) in [(database, 61), (plain, 60)] {
            try await score(database, bench("w1"))
            let outcome = try #require(try await outcome(database, "w1"))
            try validateWorkoutOutcome(outcome)
            #expect(outcome.skillAwards.first { $0.skill == .chest }?.levelAfter == level)
        }
    }

    // MARK: - Finding one

    @Test("Switched off, nothing rolls and nothing can be used, but a stone at work goes on paying")
    func switchedOff() async throws {
        let database = try await start(level: 60, stones: 2)
        _ = try await used(database, on: .chest)
        try await SQLiteWhetstoneStore(database: database).configure(enabled: false, at: date)
        #expect(try await use(database, on: .back) == .refused(.switchedOff))
        #expect(try await held(database) == 1)
        try await score(database, bench("w1"))
        #expect(try await rows(database, "SELECT * FROM whetstone_roll").isEmpty)
        let listed = try await listed(database)
        #expect(!listed.canUse && listed.payments.count == 1)
    }

    @Test("A session that finds one leaves it in that session's shut box, once")
    func finding() async throws {
        let probe = try await start(level: 60, stones: 0)
        try await score(probe, bench("w1", reps: 50))
        let chance = try #require(try await number(probe, "SELECT chance FROM whetstone_roll"))
        #expect(isClose(chance, Whetstone.chance(earnedXP: try await xp(probe, "w1").values.reduce(0, +))))
        let lucky = luckyID(below: chance * 0.99)

        let database = try await start(level: 60, stones: 0)
        try await score(database, bench(lucky, reps: 50))
        #expect(try await outcome(database, lucky)?.reward != nil)
        #expect(try await found(database, in: lucky) == 1)
        try await replay(database)
        #expect(try await found(database, in: lucky) == 1)
        _ = try await SQLiteSessionDropStore(database: database).open(workoutID: lucky, at: now, for: .owner)
        try await replay(database)
        #expect(try await held(database) == 1)
    }

    @Test("A correction judges the same roll again while the box is shut, and an unrelated replay leaves it alone")
    func correctedFind() async throws {
        let database = try await start(level: 60, stones: 0)
        try await score(database, bench("w1", reps: 20))
        try await score(database, bench("w2", after: 1))
        // As lucky as this session could just be.
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE whetstone_roll SET roll = chance * 0.95 WHERE workout_id = 'w1'")
        }
        try await replay(database)
        #expect(try await found(database, in: "w1") == 1)
        for (step, reps) in [10.0, 20].enumerated() {
            _ = try await processor(database, bench("w1", reps: reps)).reingest(workoutID: "w1", causeKey: "edit-\(step)", at: now)
            #expect(try await found(database, in: "w1") == step)
        }
        _ = try await processor(database, bench("w2", after: 1)).markDeleted(workoutID: "w2", causeKey: "delete-2", at: now)
        #expect(try await found(database, in: "w1") == 1)
        _ = try await processor(database, bench("w1")).markDeleted(workoutID: "w1", causeKey: "delete-1", at: now)
        #expect(try await found(database, in: "w1") == 0)
        #expect(try await rows(database, "SELECT * FROM whetstone_roll").count == 2)
    }

    // MARK: - Helpers

    /// A database with Whetstones on, `stones` in the bag and `skills` at the start of `level`.
    private func start(level: Int, stones: Int, skills: [Skill] = [.chest]) async throws -> IronroadDatabase {
        try await start(xp: Double(LevelCurve.xp(forLevel: level)), stones: stones, skills: skills)
    }

    private func start(xp: Double, stones: Int, skills: [Skill] = [.chest]) async throws -> IronroadDatabase {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteWhetstoneStore(database: database).configure(enabled: true, at: date.addingTimeInterval(-90 * 86_400))
        let xpBySkill = Dictionary(uniqueKeysWithValues: skills.map { ($0, xp) })
        try await SQLiteSkillXPStore(database: database).append(workoutID: "seed", xpBySkill: xpBySkill, kind: .granted,
                                                                occurredAt: date.addingTimeInterval(-30 * 86_400), for: .owner)
        if stones > 0 {
            try await database.writer.write { db in try bagAdjust(db, item: Whetstone.itemID, by: stones, at: date, for: .owner) }
        }
        return database
    }

    private func use(_ database: IronroadDatabase, on skill: Skill, id: String? = nil, user: UserID = .owner) async throws -> WhetstoneUseResult {
        let request = WhetstoneUseRequest(requestID: id ?? "whetstone-" + UUID().uuidString.lowercased(), skill: skill)
        return try await SQLiteWhetstoneStore(database: database).use(request, at: date, for: user)
    }

    private struct Refused: Error { let result: WhetstoneUseResult }

    private func used(_ database: IronroadDatabase, on skill: Skill, id: String? = nil, user: UserID = .owner) async throws -> WhetstoneUseResponse {
        let result = try await use(database, on: skill, id: id, user: user)
        guard case .used(let response) = result else { throw Refused(result: result) }
        return response
    }

    private func listed(_ database: IronroadDatabase, user: UserID = .owner) async throws -> WhetstonesPayload {
        try await SQLiteWhetstoneStore(database: database).whetstones(for: user)
    }

    private func held(_ database: IronroadDatabase) async throws -> Int {
        try await database.writer.read { db in try bagReadBag(db, for: .owner) }.stacks.first { $0.itemID == Whetstone.itemID }?.quantity ?? 0
    }

    private func found(_ database: IronroadDatabase, in workoutID: String) async throws -> Int {
        try await rows(database, "SELECT quantity FROM session_drop WHERE item_id = 'whetstone' AND opened_at IS NULL AND workout_id = '\(workoutID)'").count
    }

    /// The first session id whose own roll wins at `chance`.
    private func luckyID(below chance: Double) -> String {
        for number in 0..<5_000_000 {
            var stream = SeededStream(seed: FNV1a64.hash(UserID.owner.rawValue.utf8), name: "whetstone:w-\(number)")
            if stream.nextUnit() < chance { return "w-\(number)" }
        }
        return "no lucky id"
    }

    private func isClose(_ one: Double, _ another: Double) -> Bool { abs(one - another) < 1e-6 }

    private func number(_ database: IronroadDatabase, _ sql: String) async throws -> Double? {
        try await database.writer.read { db in try Double.fetchOne(db, sql: sql) }
    }

    private func rows(_ database: IronroadDatabase, _ sql: String) async throws -> [SQLiteTestRowSnapshot] {
        try await database.writer.read { db in try SQLiteTestRowSnapshot.fetchAll(db, sql: sql) }
    }

    private func xp(_ database: IronroadDatabase, _ workoutID: String) async throws -> [String: Double] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT skill, xp FROM xp_event WHERE user_id = 'owner' AND workout_id = ? AND kind = 'earned'",
                             arguments: [workoutID])
                .reduce(into: [:]) { $0[$1["skill"] as String] = $1["xp"] as Double }
        }
    }

    private func outcome(_ database: IronroadDatabase, _ workoutID: String) async throws -> WorkoutOutcomePayload? {
        try await database.writer.read { db in
            guard let id = try String.fetchOne(db, sql: "SELECT event_id FROM game_event WHERE source_workout_id = ? AND state = 'terminal'",
                                               arguments: [workoutID]) else { return nil }
            return try readStoredWorkoutOutcome(eventID: id, for: .owner, from: db)
        }
    }

    private func replay(_ database: IronroadDatabase) async throws {
        _ = try await database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: now, in: db, for: .owner, bodyMassResolver: { _, _, _ in 80 })
        }
    }

    private func bench(_ id: String, after days: Double = 0, reps: Double = 5) -> HevyWorkout {
        let end = date.addingTimeInterval(days * 86_400)
        let formatter = ISO8601DateFormatter()
        return HevyWorkout(id: id, title: "Fixture", startTime: formatter.string(from: end.addingTimeInterval(-3_600)),
                           endTime: formatter.string(from: end), exercises: [
            HevyExercise(title: "Barbell Bench Press", exerciseTemplateID: "bench",
                         sets: [HevySet(type: .normal, weightKg: 100, reps: reps), HevySet(type: .normal, weightKg: 90, reps: reps)])
        ])
    }

    /// Version 1 has no level multiplier, so a bonus changes no later award.
    private func processor(_ database: IronroadDatabase, _ workout: HevyWorkout, store: SQLiteWorkoutScoreStore? = nil) -> ScoringWorkoutProcessor {
        ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout }, templates: BenchTemplate(),
            scoreStore: store ?? SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 }, now: { now }, user: .owner,
                                                         mixingEnabled: true, pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: .v1,
            dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, mixingEnabled: true)
    }

    private func score(_ database: IronroadDatabase, _ workout: HevyWorkout) async throws {
        try await processor(database, workout).process(workoutID: try #require(workout.id))
    }
}

private struct BenchTemplate: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        guard ids.contains("bench") else { return [:] }
        return ["bench": HevyExerciseTemplate(id: "bench", title: "Barbell Bench Press", type: "weight_reps",
                                              primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)]
    }
}
