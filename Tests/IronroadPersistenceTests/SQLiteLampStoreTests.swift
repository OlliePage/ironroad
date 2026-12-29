import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("SQLite lamp store")
struct SQLiteLampStoreTests {
    private static let now = Date(timeIntervalSince1970: 1_788_270_000)
    private static let requestID = "lamp-11111111-1111-4111-8111-111111111111"

    private static func start(of level: Int) -> Double { Double(LevelCurve.xp(forLevel: level)) }
    private static func cost(after level: Int) -> Int {
        LevelCurve.xp(forLevel: level + 1) - LevelCurve.xp(forLevel: level)
    }
    /// `perMille` of `cost`, rounded up to whole XP as `LampSpend` pays it.
    private static func share(_ cost: Int, _ perMille: Int) -> Int { (cost * perMille + 999) / 1_000 }

    private func seedBag(_ database: IronroadDatabase, user: UserID = .owner, itemID: String, quantity: Int) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                    VALUES (?, ?, ?, NULL, ?)
                    """,
                arguments: [user.rawValue, itemID, quantity, Self.now.timeIntervalSince1970]
            )
        }
    }

    /// Puts `xp` on `skill` as an earlier grant, so the skill sits at a known
    /// level without needing a scored workout behind it.
    private func seedGranted(_ database: IronroadDatabase, user: UserID = .owner, skill: Skill = .chest, xp: Double,
                             at occurredAt: Date = now.addingTimeInterval(-86_400)) async throws {
        try await SQLiteSkillXPStore(database: database).append(
            workoutID: "seed-\(user.rawValue)-\(skill.rawValue)", xpBySkill: [skill: xp], kind: .granted,
            occurredAt: occurredAt, for: user
        )
    }

    private func held(_ database: IronroadDatabase, user: UserID = .owner, itemID: String) async throws -> Int {
        try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                             arguments: [user.rawValue, itemID]) ?? 0
        }
    }

    private func totals(_ database: IronroadDatabase, user: UserID = .owner, skill: Skill = .chest) async throws -> SkillTotals {
        try #require(try await SQLiteSkillXPStore(database: database).totals(for: user).first { $0.skill == skill })
    }

    private func count(_ database: IronroadDatabase, _ sql: String) async throws -> Int {
        try await database.writer.read { db in try Int.fetchOne(db, sql: sql) ?? 0 }
    }

    private func request(
        _ id: String = requestID, itemID: String = "lamp_standard", skill: Skill = .chest, quantity: Int = 1
    ) -> LampSpendRequest {
        LampSpendRequest(requestID: id, itemID: itemID, skill: skill, quantity: quantity)
    }

    @Test("Rubbing lamps removes them from the bag and pays granted XP, one award per lamp")
    func spendRemovesLampsAndPaysGrantedXP() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "lamp_standard", quantity: 3)
        try await seedGranted(database, xp: Self.start(of: 94))
        let before = try await totals(database)

        let result = try await SQLiteLampStore(database: database).spend(request(quantity: 2), at: Self.now, for: .owner)

        guard case .recorded(let response) = result else {
            Issue.record("Expected .recorded, got \(result)")
            return
        }
        #expect(response.xpByLamp == [41_348, 41_348])
        #expect(response.xp == 82_696)
        #expect(response.levelBefore == 94 && response.levelAfter == 94)
        #expect(response.duplicate == false)
        #expect(response.bag.stacks.contains(ItemStack(itemID: "lamp_standard", quantity: 1)))
        #expect(try await held(database, itemID: "lamp_standard") == 1)

        let after = try await totals(database)
        #expect(after.earned == before.earned)
        #expect(after.granted == before.granted + 82_696)

        let awards = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: """
                SELECT award.workout_id, award.kind, event.skill, event.xp
                FROM xp_award award JOIN xp_event event
                  ON event.workout_id = award.workout_id AND event.kind = award.kind
                WHERE award.workout_id LIKE 'lamp_%' ORDER BY award.workout_id
                """)
        }
        #expect(awards.count == 2)
        #expect(awards.allSatisfy { ($0["kind"] as String) == "granted" && ($0["skill"] as String) == "chest" })
        #expect(awards.map { LampSpend.grade(fromAwardID: $0["workout_id"]) } == [.standard, .standard])
        #expect(try await count(database, "SELECT COUNT(*) FROM lamp_spend") == 1)
    }

    @Test("A batch crossing a level pays each lamp at the level it was rubbed at")
    func batchCrossesALevel() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "lamp_radiant", quantity: 2)
        try await seedGranted(database, xp: Self.start(of: 95) - 1_000)

        let result = try await SQLiteLampStore(database: database)
            .spend(request(itemID: "lamp_radiant", quantity: 2), at: Self.now, for: .owner)

        guard case .recorded(let response) = result else {
            Issue.record("Expected .recorded, got \(result)")
            return
        }
        #expect(response.xpByLamp == [206_736, Self.share(Self.cost(after: 95), 250)])
        #expect(response.levelBefore == 94 && response.levelAfter >= 95)
        #expect(try await held(database, itemID: "lamp_radiant") == 0)
    }

    @Test("Lamp XP is granted: priced at the decayed level, with no muscle-memory bonus below the peak")
    func grantedNotEarned() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(
            workoutID: "earned-chest", xpBySkill: [.chest: Self.start(of: 60)], kind: .earned,
            occurredAt: Self.now.addingTimeInterval(-90 * 86_400), for: .owner
        )
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
                VALUES ('owner', 'chest', '2026-08-01', ?, ?)
                """, arguments: [Self.start(of: 60) - Self.start(of: 55) - 10, Self.now.timeIntervalSince1970])
        }
        let before = try await totals(database)
        #expect(before.level == 55 && before.peakLevel == 60)
        let bonusRowsBefore = try await count(database, "SELECT COUNT(*) FROM muscle_memory_event")
        try await seedBag(database, itemID: "lamp_greater", quantity: 1)

        let result = try await SQLiteLampStore(database: database)
            .spend(request(itemID: "lamp_greater"), at: Self.now, for: .owner)

        guard case .recorded(let response) = result else {
            Issue.record("Expected .recorded, got \(result)")
            return
        }
        #expect(response.xp == Self.share(Self.cost(after: 55), 100))
        #expect(response.bestLevelBefore == 60)
        #expect(try await count(database, "SELECT COUNT(*) FROM muscle_memory_event") == bonusRowsBefore)
        let after = try await totals(database)
        #expect(after.earned == before.earned)
        #expect(after.granted == Double(response.xp))
        #expect(abs(after.total - before.total - Double(response.xp)) < 1e-6)
    }

    @Test("An identical retry replays the first answer and writes nothing twice")
    func identicalRetryIsDuplicate() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "lamp_standard", quantity: 3)
        try await seedGranted(database, xp: Self.start(of: 94))
        let store = SQLiteLampStore(database: database)

        guard case .recorded(let first) = try await store.spend(request(quantity: 2), at: Self.now, for: .owner) else {
            Issue.record("The first spend should record")
            return
        }
        let retry = try await store.spend(request(quantity: 2), at: Self.now.addingTimeInterval(5), for: .owner)

        guard case .duplicate(let replayed) = retry else {
            Issue.record("Expected .duplicate, got \(retry)")
            return
        }
        #expect(replayed.duplicate)
        #expect(replayed.xpByLamp == first.xpByLamp)
        #expect(replayed.levelBefore == first.levelBefore && replayed.levelAfter == first.levelAfter)
        #expect(try await held(database, itemID: "lamp_standard") == 1)
        #expect(try await count(database, "SELECT COUNT(*) FROM xp_award WHERE workout_id LIKE 'lamp_%'") == 2)
        #expect(try await count(database, "SELECT COUNT(*) FROM lamp_spend") == 1)
    }

    @Test("Restart replay after the final lamp was consumed returns the original award without spending again")
    func zeroStockRestartReplay() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "lamp_standard", quantity: 1)
        let intent = request(quantity: 1)
        guard case .recorded(let first) = try await SQLiteLampStore(database: database)
            .spend(intent, at: Self.now, for: .owner) else {
            Issue.record("The first spend should commit")
            return
        }
        #expect(try await held(database, itemID: "lamp_standard") == 0)
        let beforeRetry = try await totals(database)
        // Recreate the service as after a restart; discard the first reply.
        guard case .duplicate(let replay) = try await SQLiteLampStore(database: database)
            .spend(intent, at: Self.now.addingTimeInterval(60), for: .owner) else {
            Issue.record("The last lamp's original intent must remain replayable")
            return
        }
        #expect(replay.requestID == first.requestID && replay.xpByLamp == first.xpByLamp)
        #expect(try await held(database, itemID: "lamp_standard") == 0)
        #expect(try await totals(database) == beforeRetry)
        #expect(try await count(database, "SELECT COUNT(*) FROM lamp_spend") == 1)
        #expect(try await count(database, "SELECT COUNT(*) FROM xp_award WHERE workout_id LIKE 'lamp_%'") == 1)
    }

    @Test("The same request id with a different body is a conflict and writes nothing", arguments: [
        (skill: Skill.chest, quantity: 1, itemID: "lamp_standard"),
        (skill: Skill.back, quantity: 2, itemID: "lamp_standard"),
        (skill: Skill.chest, quantity: 2, itemID: "lamp_lesser")
    ])
    func changedBodyIsConflict(changed: (skill: Skill, quantity: Int, itemID: String)) async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "lamp_standard", quantity: 3)
        try await seedBag(database, itemID: "lamp_lesser", quantity: 3)
        let store = SQLiteLampStore(database: database)
        _ = try await store.spend(request(quantity: 2), at: Self.now, for: .owner)

        let result = try await store.spend(
            request(itemID: changed.itemID, skill: changed.skill, quantity: changed.quantity), at: Self.now, for: .owner
        )

        #expect(result == .conflict)
        #expect(try await held(database, itemID: "lamp_standard") == 1)
        #expect(try await held(database, itemID: "lamp_lesser") == 3)
        #expect(try await count(database, "SELECT COUNT(*) FROM lamp_spend") == 1)
    }

    @Test("Rubbing more lamps than are held is refused, leaving everything untouched")
    func insufficientHeld() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "lamp_standard", quantity: 1)
        let store = SQLiteLampStore(database: database)

        #expect(try await store.spend(request(quantity: 2), at: Self.now, for: .owner) == .refused(.insufficientHeld))
        #expect(try await store.spend(request(itemID: "lamp_radiant"), at: Self.now, for: .owner)
            == .refused(.insufficientHeld))
        #expect(try await held(database, itemID: "lamp_standard") == 1)
        #expect(try await count(database, "SELECT COUNT(*) FROM xp_award") == 0)
        #expect(try await count(database, "SELECT COUNT(*) FROM lamp_spend") == 0)
    }

    @Test("A skill at 99, or a batch that would rub a lamp at 99, is refused without spending a lamp")
    func refusedAtMaximumLevel() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "lamp_radiant", quantity: 2)
        try await seedGranted(database, skill: .chest, xp: Self.start(of: 99))
        try await seedGranted(database, skill: .back, xp: Self.start(of: 99) - 100)
        let store = SQLiteLampStore(database: database)

        #expect(try await store.spend(request(itemID: "lamp_radiant"), at: Self.now, for: .owner)
            == .refused(.skillAtMaximumLevel))
        #expect(try await store.spend(request(itemID: "lamp_radiant", skill: .back, quantity: 2), at: Self.now, for: .owner)
            == .refused(.skillAtMaximumLevel))
        #expect(try await held(database, itemID: "lamp_radiant") == 2)
        #expect(try await count(database, "SELECT COUNT(*) FROM xp_award WHERE workout_id LIKE 'lamp_%'") == 0)
        #expect(try await count(database, "SELECT COUNT(*) FROM lamp_spend") == 0)
    }

    @Test("An item that is not a lamp, or a quantity outside the bounds, is refused")
    func notALampOrBadQuantity() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "bread", quantity: 3)
        try await seedBag(database, itemID: "lamp_lesser", quantity: 3)
        let store = SQLiteLampStore(database: database)

        #expect(try await store.spend(request(itemID: "bread"), at: Self.now, for: .owner) == .refused(.notALamp))
        #expect(try await store.spend(request(itemID: "no_such_item"), at: Self.now, for: .owner) == .refused(.notALamp))
        #expect(try await store.spend(request(itemID: "lamp_lesser", quantity: 0), at: Self.now, for: .owner)
            == .refused(.invalidQuantity))
        #expect(try await store.spend(
            request(itemID: "lamp_lesser", quantity: LampSpendConstants.maximumQuantity + 1), at: Self.now, for: .owner
        ) == .refused(.invalidQuantity))
        #expect(try await held(database, itemID: "bread") == 3)
        #expect(try await held(database, itemID: "lamp_lesser") == 3)
    }

    @Test("The store pays under its configured shares")
    func configuredRules() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "lamp_standard", quantity: 1)
        try await seedGranted(database, xp: Self.start(of: 94))
        let rules = LampRules(lesserPerMille: 20, standardPerMille: 80, greaterPerMille: 100, radiantPerMille: 250)

        guard case .recorded(let response) = try await SQLiteLampStore(database: database, rules: rules)
            .spend(request(), at: Self.now, for: .owner) else {
            Issue.record("Expected .recorded")
            return
        }
        #expect(response.xpByLamp == [Self.share(826_944, 80)])
    }

    @Test("Two accounts reusing one request id each spend their own lamps")
    func requestIDsArePerAccount() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("second-user")
        try await seedBag(database, itemID: "lamp_lesser", quantity: 1)
        try await seedBag(database, user: other, itemID: "lamp_lesser", quantity: 1)
        let store = SQLiteLampStore(database: database)

        let first = try await store.spend(request(itemID: "lamp_lesser"), at: Self.now, for: .owner)
        let second = try await store.spend(request(itemID: "lamp_lesser"), at: Self.now, for: other)

        guard case .recorded = first, case .recorded = second else {
            Issue.record("Both accounts should record: \(first), \(second)")
            return
        }
        #expect(try await held(database, itemID: "lamp_lesser") == 0)
        #expect(try await held(database, user: other, itemID: "lamp_lesser") == 0)
        #expect(try await totals(database, user: other).granted == Double(Self.share(83, 20)))
    }

    @Test("A rubbed lamp's row in the skill ledger is titled with the lamp, other grants stay \"Granted XP\"")
    func ledgerNamesTheLamp() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedBag(database, itemID: "lamp_greater", quantity: 1)
        try await seedGranted(database, xp: Self.start(of: 30))
        _ = try await SQLiteLampStore(database: database)
            .spend(request(itemID: "lamp_greater"), at: Self.now, for: .owner)

        let page = try await SQLiteSkillLedgerStore(database: database).entries(for: .chest, awardLimit: 10, user: .owner)

        #expect(page.entries.map(\.workoutTitle) == ["Greater Lamp", "Granted XP"])
        #expect(page.entries.allSatisfy { $0.kind == XPKind.granted.rawValue && !$0.detailsAvailable })
    }

    @Test("The price reads the level GET /skills shows: live decay with the forecast on, nightly rows with it off",
          arguments: [false, true])
    func pricesTheLevelThePhoneIsShown(liveDecay: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(
            workoutID: "earned-chest", xpBySkill: [.chest: Self.start(of: 60)], kind: .earned,
            occurredAt: Self.now.addingTimeInterval(-120 * 86_400), for: .owner
        )
        try await seedBag(database, itemID: "lamp_greater", quantity: 1)
        let forecast = try await SQLiteDecayDigestStore(database: database, enabled: true).skillsSnapshot(at: Self.now, for: .owner)
        let liveLevel = try #require(forecast?.totals.first { $0.skill == .chest }).level
        let nightlyLevel = try await totals(database).level
        // Four months untrained: decay is due, but no nightly row has been written.
        #expect(liveLevel < nightlyLevel)

        let result = try await SQLiteLampStore(database: database, liveDecay: liveDecay)
            .spend(request(itemID: "lamp_greater"), at: Self.now, for: .owner)

        guard case .recorded(let response) = result else {
            Issue.record("Expected .recorded, got \(result)")
            return
        }
        let shown = liveDecay ? liveLevel : nightlyLevel
        #expect(response.levelBefore == shown && response.bestLevelBefore == 60)
        #expect(response.xp == Self.share(Self.cost(after: shown), 100))
    }

    @Test("A replay keeps every lamp award, and scores the workout after the lamps at the level they raised")
    func replayPreservesLampXP() async throws {
        let database = try IronroadDatabase.inMemory()
        let spentAt = Self.now.addingTimeInterval(-86_400)
        try await seedGranted(database, xp: Self.start(of: 30), at: Self.now.addingTimeInterval(-10 * 86_400))
        try await score(database, workoutID: "before-lamps", at: spentAt.addingTimeInterval(-86_400))
        try await seedBag(database, itemID: "lamp_radiant", quantity: 4)
        guard case .recorded(let spend) = try await SQLiteLampStore(database: database)
            .spend(request(itemID: "lamp_radiant", quantity: 4), at: spentAt, for: .owner) else {
            Issue.record("The spend should record")
            return
        }
        #expect(spend.levelAfter > spend.levelBefore)
        try await score(database, workoutID: "after-lamps", at: Self.now)

        let ledger = { () async throws -> [String: Double] in
            try await database.writer.read { db in
                try Dictionary(uniqueKeysWithValues: Row.fetchAll(db, sql: """
                    SELECT workout_id, skill, kind, xp FROM xp_event WHERE user_id = 'owner'
                    """).map { ("\($0["workout_id"] as String)/\($0["skill"] as String)/\($0["kind"] as String)", $0["xp"] as Double) })
            }
        }
        let lampRows = { () async throws -> [SQLiteTestRowSnapshot] in
            try await database.writer.read { db in
                try SQLiteTestRowSnapshot.fetchAll(db, sql: """
                    SELECT event.workout_id, event.skill, event.xp, event.kind, event.occurred_at, award.occurred_at AS awarded
                    FROM xp_event event JOIN xp_award award
                      ON award.workout_id = event.workout_id AND award.kind = event.kind
                    WHERE event.kind = 'granted' ORDER BY event.workout_id
                    """)
            }
        }
        let spendRows = { () async throws -> [SQLiteTestRowSnapshot] in
            try await database.writer.read { db in try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM lamp_spend") }
        }
        let ledgerBefore = try await ledger()
        let rowsBefore = try await lampRows()
        let spendsBefore = try await spendRows()
        let totalsBefore = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(rowsBefore.count == 5)
        #expect(ledgerBefore["before-lamps/chest/earned"] != nil && ledgerBefore["after-lamps/chest/earned"] != nil)

        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 }).replay(
            fromDate: nil, reason: .devReplay, now: Self.now.addingTimeInterval(60), for: .owner
        )

        #expect(try await lampRows() == rowsBefore)
        #expect(try await spendRows() == spendsBefore)
        let ledgerAfter = try await ledger()
        #expect(ledgerAfter.keys.sorted() == ledgerBefore.keys.sorted())
        for (key, xp) in ledgerBefore {
            #expect(abs(xp - (ledgerAfter[key] ?? -1)) < 1e-9, "\(key)")
        }
        let totalsAfter = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        for (before, after) in zip(totalsBefore, totalsAfter) {
            #expect(before.skill == after.skill && abs(before.total - after.total) < 1e-9, "\(before.skill)")
            #expect(before.granted == after.granted)
        }
    }

    /// Scores one chest workout through the real processor, so the replay
    /// has a recomputable workout to regrade on each side of the lamps.
    private func score(_ database: IronroadDatabase, workoutID: String, at endedAt: Date) async throws {
        let formatter = ISO8601DateFormatter()
        let workout = HevyWorkout(
            id: workoutID, title: "Lamp replay fixture",
            startTime: formatter.string(from: endedAt.addingTimeInterval(-1_800)), endTime: formatter.string(from: endedAt),
            exercises: [HevyExercise(title: "Bench press", exerciseTemplateID: "bench", sets: [
                HevySet(type: .normal, weightKg: 80, reps: 8, durationSeconds: nil)
            ])]
        )
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: LampReplayTemplates(),
            scoreStore: SQLiteWorkoutScoreStore(
                database: database, bodyMassResolver: { _, _, _ in 80 }, workoutXPFinalizationPolicy: .immediateNeutral,
                now: { endedAt }, user: .owner,
                pilotDropRoll: { 0.999 }
            ),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: .current,
            dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
        ).process(workoutID: workoutID)
    }
}

private struct LampReplayTemplates: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        ["bench": HevyExerciseTemplate(id: "bench", title: "Bench press", type: "weight_reps",
                                       primaryMuscleGroup: .chest, secondaryMuscleGroups: [], isCustom: false)]
            .filter { ids.contains($0.key) }
    }
}
