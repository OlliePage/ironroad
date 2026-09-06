import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

@Suite("SQLite clue scrolls")
struct SQLiteClueScrollTests {
    private static let occurredAt = Date(timeIntervalSince1970: 1_788_270_000)

    // MARK: - Fixtures

    /// A workout attributing `xp` to `skill` (and, when `secondarySkill` is
    /// given, half again as much to it too — the same 2-skill shape a real
    /// exercise's primary/secondary attribution produces), one exercise, one
    /// scored set. `weightKilograms`/`repetitions` control the set's volume.
    private static func workout(
        id: String,
        skill: Skill,
        secondarySkill: Skill? = nil,
        weightKilograms: Double = 100,
        repetitions: Double = 5,
        at occurredAt: Date
    ) -> WorkoutDetailPayload {
        var attributions = [WorkoutXPAttributionPayload(skill: skill, xp: weightKilograms * repetitions)]
        if let secondarySkill {
            attributions.append(WorkoutXPAttributionPayload(skill: secondarySkill, xp: weightKilograms))
        }
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: id,
            startedAt: occurredAt.addingTimeInterval(-3_600),
            occurredAt: occurredAt,
            title: "Session",
            cost: 20,
            formulaVersion: 1
        )
        return WorkoutDetailPayload(
            id: id,
            title: "Session",
            startedAt: occurredAt.addingTimeInterval(-3_600),
            endedAt: occurredAt,
            attributions: attributions,
            exercises: [
                WorkoutExercisePayload(
                    index: 0,
                    title: "Exercise",
                    templateID: "template",
                    sets: [WorkoutSetPayload(
                        index: 0,
                        type: "normal",
                        weightKilograms: weightKilograms,
                        repetitions: repetitions,
                        distanceMetres: nil,
                        durationSeconds: nil,
                        rpe: nil,
                        attributions: attributions,
                        isScored: true,
                        message: nil
                    )]
                )
            ],
            detailsAvailable: true,
            detailMessage: nil,
            recoveryEnergyDebit: debit
        )
    }

    private static func xpBySkill(_ workout: WorkoutDetailPayload) -> [Skill: Double] {
        workout.attributions.reduce(into: [:]) { totals, attribution in
            if let skill = Skill(rawValue: attribution.skill) { totals[skill] = attribution.xp }
        }
    }

    @discardableResult
    private static func commit(
        _ store: SQLiteWorkoutScoreStore,
        workout: WorkoutDetailPayload,
        at occurredAt: Date,
        clueScrollRoll: Double?,
        sessionDrops: [SessionDropRoll] = []
    ) async throws -> [Skill] {
        try await store.commit(
            workoutID: workout.id,
            xpBySkill: xpBySkill(workout),
            kind: .earned,
            occurredAt: occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrop: nil,
            petRolls: [:],
            sessionDrops: sessionDrops,
            clueScrollRoll: clueScrollRoll
        )
    }

    /// Finds a `sourceRef` such that `ClueScrollGenerator.generate` — run
    /// with exactly the seed and (blank, first-ever-session) history a real
    /// issue would use for `user` — produces `templateID` with a target no
    /// larger than `maximumTarget`. Pure and deterministic: no database
    /// involved, so the discovered ref reproduces the exact same scroll when
    /// later handed to `grant` or a real commit.
    private static func findSourceRef(
        for user: UserID,
        templateID: ClueScrollTemplateID,
        maximumTarget: Int = 4,
        history: ClueScrollHistory = ClueScrollHistory(
            liftingSkills: [], trainedRecentlySkills: [], sessionCount: 0
        )
    ) throws -> (ref: String, generated: GeneratedClueScroll) {
        let seed = FNV1a64.hash(user.rawValue.utf8)
        for index in 0..<1_000 {
            let ref = "probe-\(index)"
            if let generated = ClueScrollGenerator.generate(
                seed: seed, sourceRef: ref, history: history, rules: .default
            ), generated.templateID == templateID, generated.target <= maximumTarget {
                return (ref, generated)
            }
        }
        Issue.record("No source ref found generating \(templateID) within \(maximumTarget)")
        throw SQLiteClueScrollStoreError.invalidDate
    }

    private static func activeCount(_ database: IronroadDatabase, for user: UserID) async throws -> Int {
        try await database.writer.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM clue_scroll WHERE user_id = ? AND completed_at IS NULL",
                arguments: [user.rawValue]
            ) ?? 0
        }
    }

    private static func rowCount(_ database: IronroadDatabase) async throws -> Int {
        try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM clue_scroll") ?? 0
        }
    }

    // MARK: - Issue

    @Test("A winning session roll issues a scroll referencing the workout; a losing roll issues none")
    func issueOnWinNotOnLoss() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner)

        let losing = Self.workout(id: "w-lose", skill: .chest, at: Self.occurredAt)
        try await Self.commit(store, workout: losing, at: Self.occurredAt, clueScrollRoll: nil)
        #expect(try await Self.rowCount(database) == 0)

        let winning = Self.workout(id: "w-win", skill: .chest, at: Self.occurredAt.addingTimeInterval(1))
        try await Self.commit(
            store, workout: winning, at: Self.occurredAt.addingTimeInterval(1), clueScrollRoll: 0.01
        )
        let row: Row? = try await database.writer.read { db in
            try Row.fetchOne(
                db, sql: "SELECT source, source_ref FROM clue_scroll WHERE user_id = 'owner'"
            )
        }
        #expect(row?["source"] == "session")
        #expect(row?["source_ref"] == "w-win")
    }

    @Test("A retried ingest of the same workout writes no second clue_scroll row")
    func retryWritesOneRow() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner)
        let workout = Self.workout(id: "w1", skill: .chest, at: Self.occurredAt)

        try await Self.commit(store, workout: workout, at: Self.occurredAt, clueScrollRoll: 0.01)
        #expect(try await Self.rowCount(database) == 1)

        // `claimAward` throws before the clue-scroll step is ever reached on
        // a retry, so this proves the same thing `SQLiteSessionDropTests`
        // proves for `session_drop`: the store's own duplicate-award guard,
        // not a second roll being somehow skipped.
        await #expect(throws: DuplicateXPAppend.self) {
            try await Self.commit(store, workout: workout, at: Self.occurredAt, clueScrollRoll: 0.01)
        }
        #expect(try await Self.rowCount(database) == 1)
    }

    @Test("grant is idempotent for the same (user, source, sourceRef)")
    func grantIsIdempotent() async throws {
        let database = try IronroadDatabase.inMemory()
        let first = try await database.writer.write { db in
            try SQLiteClueScrollStore.grant(
                db: db, user: .owner, at: Self.occurredAt, source: .event, sourceRef: "moor:0"
            )
        }
        let second = try await database.writer.write { db in
            try SQLiteClueScrollStore.grant(
                db: db, user: .owner, at: Self.occurredAt, source: .event, sourceRef: "moor:0"
            )
        }
        #expect(first?.id == second?.id)
        #expect(try await Self.rowCount(database) == 1)
    }

    @Test("grant refuses once the user already holds maximumActiveScrolls unexpired, uncompleted scrolls")
    func grantAppliesTheCap() async throws {
        let database = try IronroadDatabase.inMemory()
        var issued: [ClueScrollRecord?] = []
        for leg in 0..<(ClueScrollRules.default.maximumActiveScrolls + 1) {
            let record = try await database.writer.write { db in
                try SQLiteClueScrollStore.grant(
                    db: db, user: .owner, at: Self.occurredAt, source: .event, sourceRef: "moor:\(leg)"
                )
            }
            issued.append(record)
        }
        #expect(issued.prefix(ClueScrollRules.default.maximumActiveScrolls).allSatisfy { $0 != nil })
        #expect(issued.last! == nil)
        #expect(try await Self.activeCount(database, for: .owner) == ClueScrollRules.default.maximumActiveScrolls)
    }

    @Test("grant runs inside the caller's own transaction: a later failure rolls the grant back too")
    func grantIsTransactional() async throws {
        struct Boom: Error {}
        let database = try IronroadDatabase.inMemory()
        await #expect(throws: Boom.self) {
            try await database.writer.write { db in
                _ = try SQLiteClueScrollStore.grant(
                    db: db, user: .owner, at: Self.occurredAt, source: .event, sourceRef: "moor:0"
                )
                throw Boom()
            }
        }
        #expect(try await Self.rowCount(database) == 0)
    }

    @Test("clueScrollRoll and clueScrollChance persist on the issued row, and the store re-validates roll < chance before the transaction (fixer pass M4)")
    func clueScrollRollAndChancePersistAndValidate() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner)
        let workout = Self.workout(id: "w-chance", skill: .chest, at: Self.occurredAt)

        let result = try await store.commit(
            workoutID: workout.id,
            xpBySkill: Self.xpBySkill(workout),
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrop: nil,
            petRolls: [:],
            sessionDrops: [],
            clueScrollRoll: 0.02,
            clueScrollChance: 0.1
        )
        #expect(result.clueScrollOutcome == .issued(ref: "w-chance"))

        let row: Row? = try await database.writer.read { db in
            try Row.fetchOne(
                db, sql: "SELECT roll, chance FROM clue_scroll WHERE source_ref = 'w-chance'"
            )
        }
        #expect(row?["roll"] as Double? == 0.02)
        #expect(row?["chance"] as Double? == 0.1)

        // A roll that does not actually beat the chance it claims to is
        // refused before the transaction opens (the pet-roll pattern): no
        // row, and no XP, is written at all.
        let losingWorkout = Self.workout(
            id: "w-bad-chance", skill: .chest, at: Self.occurredAt.addingTimeInterval(1)
        )
        await #expect(throws: SQLiteStoreValidationError.invalidClueScrollRoll) {
            _ = try await store.commit(
                workoutID: losingWorkout.id,
                xpBySkill: Self.xpBySkill(losingWorkout),
                kind: .earned,
                occurredAt: Self.occurredAt.addingTimeInterval(1),
                rollingBests: [:],
                workout: losingWorkout,
                recoveryEnergyDebit: try #require(losingWorkout.recoveryEnergyDebit),
                equipmentDrop: nil,
                petRolls: [:],
                sessionDrops: [],
                clueScrollRoll: 0.5,
                clueScrollChance: 0.1
            )
        }
        let refusedCount = try await database.writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM xp_award WHERE workout_id = ?",
                arguments: ["w-bad-chance"]
            )
        }
        #expect(refusedCount == 0)
    }

    @Test("A capped clue-scroll win is reported as .capped by the store's own return value (fixer pass L2)")
    func cappedWinReturnsCappedOutcome() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner)
        for leg in 0..<ClueScrollRules.default.maximumActiveScrolls {
            _ = try await database.writer.write { db in
                try SQLiteClueScrollStore.grant(
                    db: db, user: .owner, at: Self.occurredAt, source: .event, sourceRef: "cap:\(leg)"
                )
            }
        }
        let workout = Self.workout(id: "w-capped", skill: .chest, at: Self.occurredAt.addingTimeInterval(10))
        let result = try await store.commit(
            workoutID: workout.id,
            xpBySkill: Self.xpBySkill(workout),
            kind: .earned,
            occurredAt: Self.occurredAt.addingTimeInterval(10),
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrop: nil,
            petRolls: [:],
            sessionDrops: [],
            clueScrollRoll: 0.01,
            clueScrollChance: 0.1
        )
        #expect(result.clueScrollOutcome == .capped)
        #expect(try await Self.activeCount(database, for: .owner) == ClueScrollRules.default.maximumActiveScrolls)
    }

    // MARK: - Judge

    @Test("A scroll is judged complete by a later workout, and the reward sums into an existing session_drop row")
    func judgeCompletesAndSumsReward() async throws {
        let database = try IronroadDatabase.inMemory()
        let (ref, generated) = try Self.findSourceRef(for: .owner, templateID: .sessionsInWindow)
        let target = generated.target

        _ = try await database.writer.write { db in
            try SQLiteClueScrollStore.grant(
                db: db, user: .owner, at: Self.occurredAt, source: .event, sourceRef: ref
            )
        }

        let store = SQLiteWorkoutScoreStore(database: database, user: .owner)
        var lastWorkoutID = ""
        for session in 0..<target {
            let workout = Self.workout(
                id: "w\(session)", skill: .chest, at: Self.occurredAt.addingTimeInterval(Double(session) * 10)
            )
            lastWorkoutID = workout.id
            let dropsForThisWorkout: [SessionDropRoll] = session == target - 1
                ? [SessionDropRoll(itemID: generated.rewardItemID, quantity: 3, roll: 0, chance: 1)]
                : []
            try await Self.commit(
                store, workout: workout, at: Self.occurredAt.addingTimeInterval(Double(session) * 10),
                clueScrollRoll: nil, sessionDrops: dropsForThisWorkout
            )
        }

        let scroll: Row? = try await database.writer.read { db in
            try Row.fetchOne(
                db,
                sql: """
                    SELECT completed_at, completed_workout_id FROM clue_scroll
                    WHERE user_id = 'owner' AND source = 'event' AND source_ref = ?
                    """,
                arguments: [ref]
            )
        }
        #expect((scroll?["completed_at"] as Double?) != nil)
        #expect(scroll?["completed_workout_id"] == lastWorkoutID)

        // The pre-existing session-drop roll of 3 and the reward's own
        // `rewardFragments` (2) must be summed into one row, not two.
        let completingWorkoutID = lastWorkoutID
        let dropRow: Row? = try await database.writer.read { db in
            try Row.fetchOne(
                db,
                sql: "SELECT quantity, roll, chance FROM session_drop WHERE workout_id = ? AND item_id = ?",
                arguments: [completingWorkoutID, generated.rewardItemID.rawValue]
            )
        }
        #expect(dropRow?["quantity"] == 3 + ClueScrollRules.default.rewardFragments)
    }

    @Test("A scroll issued by this very workout is not judged by it")
    func selfIssuedScrollNotSelfJudged() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner)

        // Fixer pass L6: `untrained_skills` is no longer eligible for a
        // brand-new account with zero lifting history at all, so this test
        // first establishes real (committed) history — one prior session
        // touching only Chest, close enough to `Self.occurredAt` to count as
        // "trained recently" — matched below by the simulated history
        // `findSourceRef` probes against, so the discovered `ref`'s
        // generated scroll matches what the real commit will actually issue.
        let seedAt = Self.occurredAt.addingTimeInterval(-100)
        let seedWorkout = Self.workout(
            id: "seed", skill: .chest, weightKilograms: 20, repetitions: 1, at: seedAt
        )
        try await Self.commit(store, workout: seedWorkout, at: seedAt, clueScrollRoll: nil)

        let seededHistory = ClueScrollHistory(
            liftingSkills: [
                ClueScrollHistory.SkillHistory(skill: .chest, bestSessionSetCount: 1, bestSessionVolume: 20)
            ],
            trainedRecentlySkills: [.chest],
            sessionCount: 1
        )
        // `untrained_skills` with target <= 2, satisfiable by one session
        // that touches two of its candidate skills (primary + secondary
        // attribution). `params.skills` is now the FULL candidate set (fixer
        // pass H2), not merely the drawn `target`-many, so it comfortably
        // holds at least two entries to pick from.
        let (ref, generated) = try Self.findSourceRef(
            for: .owner, templateID: .untrainedSkills, maximumTarget: 2, history: seededHistory
        )
        #expect(generated.params.skills.count >= 2)
        let (skillA, skillB) = (generated.params.skills[0], generated.params.skills[1])

        let workout = Self.workout(id: ref, skill: skillA, secondarySkill: skillB, at: Self.occurredAt)
        try await Self.commit(store, workout: workout, at: Self.occurredAt, clueScrollRoll: 0.01)

        let scroll: Row? = try await database.writer.read { db in
            try Row.fetchOne(
                db,
                sql: """
                    SELECT completed_at FROM clue_scroll
                    WHERE user_id = 'owner' AND source = 'session' AND source_ref = ?
                    """,
                arguments: [ref]
            )
        }
        #expect(scroll != nil, "the scroll must actually have been issued for this test to prove anything")
        #expect((scroll?["completed_at"] as Double?) == nil)
    }

    @Test("Expiry is open at the end everywhere: exactly at expiry is inactive, uncompleted and unblocking (fixer pass L1)")
    func expiryBoundaryIsOpenAtTheEndEverywhere() async throws {
        let database = try IronroadDatabase.inMemory()
        let issuedAt = Self.occurredAt
        let expiresAt = issuedAt.addingTimeInterval(7 * 86_400)
        // `sets_on_skill` needs only the incoming session's own facts, not a
        // second query against `xp_award` — the cleanest template for
        // isolating the expiry boundary itself from any other machinery.
        let satisfyingSession = ClueScrollSession(
            scoredSetCountBySkill: [.chest: 10], volumeBySkill: [:]
        )

        // Site 1 — read: a scroll exactly at its own `expiresAt` reads as
        // perished, never active, "now" being that same instant.
        try await Self.insertRawScroll(
            database, id: 101, sourceRef: "boundary", template: .sessionsInWindow, target: 3,
            issuedAt: issuedAt, expiresAt: expiresAt
        )
        let clueScrolls = SQLiteClueScrollStore(database: database)
        let atExpiry = try await clueScrolls.quests(at: expiresAt, for: .owner)
        #expect(atExpiry.active.isEmpty)
        #expect(atExpiry.perished.map(\.id) == ["101"])

        // Site 2 — cap: that same scroll, exactly at its own expiry, does
        // not count against `maximumActiveScrolls` — a fresh `grant` at
        // that exact instant still succeeds even though one row exists.
        let granted = try await database.writer.write { db in
            try SQLiteClueScrollStore.grant(
                db: db, user: .owner, at: expiresAt, source: .event, sourceRef: "boundary-cap"
            )
        }
        #expect(granted != nil)

        // Site 3 — judge: a satisfying workout landing exactly at expiry
        // never completes the scroll; one landing a moment earlier still
        // does.
        try await Self.insertRawScroll(
            database, id: 103, sourceRef: "judge-exact", template: .setsOnSkill, target: 10,
            skill: .chest, issuedAt: issuedAt, expiresAt: expiresAt
        )
        // The reward write's `session_drop` row needs `workout_log`'s FK
        // target to already exist, exactly as a real score commit would
        // have provided it before reaching the judge step.
        try await Self.insertWorkoutLogRow(database, workoutID: "w-exact", endedAt: expiresAt)
        try await database.writer.write { db in
            try judgeClueScrolls(
                db: db, workoutID: "w-exact", occurredAt: expiresAt, session: satisfyingSession, for: .owner
            )
        }
        let exactRow: Row? = try await database.writer.read { db in
            try Row.fetchOne(db, sql: "SELECT completed_at FROM clue_scroll WHERE id = 103")
        }
        #expect((exactRow?["completed_at"] as Double?) == nil)

        try await Self.insertRawScroll(
            database, id: 104, sourceRef: "judge-before", template: .setsOnSkill, target: 10,
            skill: .chest, issuedAt: issuedAt, expiresAt: expiresAt
        )
        try await Self.insertWorkoutLogRow(
            database, workoutID: "w-before", endedAt: expiresAt.addingTimeInterval(-1)
        )
        try await database.writer.write { db in
            try judgeClueScrolls(
                db: db, workoutID: "w-before", occurredAt: expiresAt.addingTimeInterval(-1),
                session: satisfyingSession, for: .owner
            )
        }
        let beforeRow: Row? = try await database.writer.read { db in
            try Row.fetchOne(db, sql: "SELECT completed_at FROM clue_scroll WHERE id = 104")
        }
        #expect((beforeRow?["completed_at"] as Double?) != nil)
    }

    // MARK: - Read

    @Test("Perished scrolls are uncompleted and past expiry, and never show as active")
    func perishedProjection() async throws {
        let database = try IronroadDatabase.inMemory()
        let now = Self.occurredAt
        try await Self.insertRawScroll(
            database, id: 1, sourceRef: "old", template: .sessionsInWindow, target: 3,
            issuedAt: now.addingTimeInterval(-10 * 86_400), expiresAt: now.addingTimeInterval(-3 * 86_400)
        )
        try await Self.insertRawScroll(
            database, id: 2, sourceRef: "fresh", template: .sessionsInWindow, target: 3,
            issuedAt: now, expiresAt: now.addingTimeInterval(7 * 86_400)
        )

        let clueScrolls = SQLiteClueScrollStore(database: database)
        let quests = try await clueScrolls.quests(at: now, for: .owner)
        #expect(quests.perished.map(\.id) == ["1"])
        #expect(quests.active.map(\.id) == ["2"])
        #expect(quests.completed.isEmpty)
    }

    @Test("Progress for sets_on_skill, volume_on_skill and untrained_skills reads the best session in the window")
    func progressPerTemplate() async throws {
        let database = try IronroadDatabase.inMemory()
        let issuedAt = Self.occurredAt

        try await Self.insertRawScroll(
            database, id: 1, sourceRef: "s1", template: .setsOnSkill, target: 10,
            skill: .chest, issuedAt: issuedAt, expiresAt: issuedAt.addingTimeInterval(7 * 86_400)
        )
        try await Self.insertRawScroll(
            database, id: 2, sourceRef: "s2", template: .volumeOnSkill, target: 1_000,
            skill: .back, issuedAt: issuedAt, expiresAt: issuedAt.addingTimeInterval(7 * 86_400)
        )
        try await Self.insertRawScroll(
            database, id: 3, sourceRef: "s3", template: .untrainedSkills, target: 2,
            params: ClueScrollParameters(skills: [.quads, .glutes], target: 2, windowDays: 30),
            issuedAt: issuedAt, expiresAt: issuedAt.addingTimeInterval(7 * 86_400)
        )

        // A session inside the window: 6 scored chest sets, 500kg back
        // volume, and both quads and glutes touched.
        try await Self.insertScoredSet(
            database, workoutID: "session-in-window", exerciseIndex: 0, setIndex: 0,
            skill: .chest, weightKilograms: 20, repetitions: 1, endedAt: issuedAt.addingTimeInterval(60)
        )
        for setIndex in 1..<6 {
            try await Self.insertScoredSet(
                database, workoutID: "session-in-window", exerciseIndex: 0, setIndex: setIndex,
                skill: .chest, weightKilograms: 20, repetitions: 1, endedAt: issuedAt.addingTimeInterval(60)
            )
        }
        try await Self.insertScoredSet(
            database, workoutID: "session-in-window", exerciseIndex: 1, setIndex: 0,
            skill: .back, weightKilograms: 100, repetitions: 5, endedAt: issuedAt.addingTimeInterval(60)
        )
        try await Self.insertScoredSet(
            database, workoutID: "session-in-window", exerciseIndex: 2, setIndex: 0,
            skill: .quads, weightKilograms: 50, repetitions: 5, endedAt: issuedAt.addingTimeInterval(60)
        )
        try await Self.insertScoredSet(
            database, workoutID: "session-in-window", exerciseIndex: 3, setIndex: 0,
            skill: .glutes, weightKilograms: 50, repetitions: 5, endedAt: issuedAt.addingTimeInterval(60)
        )

        let clueScrolls = SQLiteClueScrollStore(database: database)
        let quests = try await clueScrolls.quests(
            at: issuedAt.addingTimeInterval(120), for: .owner
        )
        let byID = Dictionary(uniqueKeysWithValues: quests.active.map { ($0.id, $0) })
        #expect(byID["1"]?.progress == 6)
        #expect(byID["2"]?.progress == 500)
        #expect(byID["3"]?.progress == 2)
        // The candidate set's display names ride along on the payload
        // (fixer pass H2), for every template but `untrained_skills`, nil.
        #expect(byID["3"]?.skills == [Skill.quads.displayName, Skill.glutes.displayName])
        #expect(byID["1"]?.skills == nil)
        #expect(byID["2"]?.skills == nil)
    }

    @Test("quests(at:for:) shows no live progress from a scroll's own issuing workout (fixer pass H1)")
    func selfIssuedScrollShowsNoLiveProgressRightAfterIssue() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner)

        // Same seeded-history shape as `selfIssuedScrollNotSelfJudged`: real
        // committed history, so `untrained_skills` (fixer pass L6) is
        // actually eligible, and `findSourceRef`'s simulated history matches
        // what the real commit will compute.
        let seedAt = Self.occurredAt.addingTimeInterval(-100)
        let seedWorkout = Self.workout(
            id: "seed", skill: .chest, weightKilograms: 20, repetitions: 1, at: seedAt
        )
        try await Self.commit(store, workout: seedWorkout, at: seedAt, clueScrollRoll: nil)

        let seededHistory = ClueScrollHistory(
            liftingSkills: [
                ClueScrollHistory.SkillHistory(skill: .chest, bestSessionSetCount: 1, bestSessionVolume: 20)
            ],
            trainedRecentlySkills: [.chest],
            sessionCount: 1
        )
        let (ref, generated) = try Self.findSourceRef(
            for: .owner, templateID: .untrainedSkills, maximumTarget: 2, history: seededHistory
        )
        #expect(generated.params.skills.count >= 2)
        let (skillA, skillB) = (generated.params.skills[0], generated.params.skills[1])

        // This workout both issues the scroll (its own winning roll) and, by
        // touching exactly two of the scroll's candidate skills, would
        // satisfy `untrained_skills`' target on its own trace alone — but
        // `issued_at` equals this very workout's own `ended_at`, and the
        // judge (Decision 3) already excludes this workout from ever
        // completing the scroll it issues. Before fixer pass H1, the live
        // progress read disagreed: it would show `progress >= target`
        // immediately after issue, for a scroll that can now never actually
        // complete.
        let workout = Self.workout(id: ref, skill: skillA, secondarySkill: skillB, at: Self.occurredAt)
        try await Self.commit(store, workout: workout, at: Self.occurredAt, clueScrollRoll: 0.01)

        let clueScrolls = SQLiteClueScrollStore(database: database)
        let quests = try await clueScrolls.quests(at: Self.occurredAt, for: .owner)
        let scroll = try #require(
            quests.active.first { $0.template == ClueScrollTemplateID.untrainedSkills.rawValue }
        )
        #expect(scroll.progress == 0)
    }

    @Test("Another user's scrolls are invisible")
    func otherUserInvisible() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("otheruser")
        _ = try await database.writer.write { db in
            try SQLiteClueScrollStore.grant(
                db: db, user: other, at: Self.occurredAt, source: .event, sourceRef: "moor:0"
            )
        }
        let clueScrolls = SQLiteClueScrollStore(database: database)
        let ownerQuests = try await clueScrolls.quests(at: Self.occurredAt, for: .owner)
        #expect(ownerQuests.active.isEmpty)
        let otherQuests = try await clueScrolls.quests(at: Self.occurredAt, for: other)
        #expect(otherQuests.active.count == 1)
    }

    // MARK: - Raw fixture helpers

    private static func insertRawScroll(
        _ database: IronroadDatabase,
        id: Int64,
        sourceRef: String,
        template: ClueScrollTemplateID,
        target: Int,
        skill: Skill? = nil,
        params: ClueScrollParameters? = nil,
        issuedAt: Date,
        expiresAt: Date
    ) async throws {
        let resolvedParams = params ?? ClueScrollParameters(skill: skill, target: target)
        let paramsJSON = String(decoding: try APIJSONCoding.encode(resolvedParams), as: UTF8.self)
        let rewardJSON = String(
            decoding: try APIJSONCoding.encode([
                SessionDropItemPayload(itemID: FragmentSets.ironFrame.itemID.rawValue, quantity: 2)
            ]),
            as: UTF8.self
        )
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO clue_scroll (
                        id, user_id, source, source_ref, template, params_json, condition_text,
                        skill, target, issued_at, expires_at, reward_json
                    ) VALUES (?, 'owner', 'event', ?, ?, ?, 'test condition', ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    id, sourceRef, template.rawValue, paramsJSON, skill?.rawValue, target,
                    issuedAt.timeIntervalSince1970, expiresAt.timeIntervalSince1970, rewardJSON
                ]
            )
        }
    }

    /// Just enough of `xp_award`/`workout_log` for `session_drop`'s FK to
    /// resolve, for tests that call `judgeClueScrolls` directly rather than
    /// through a full score commit.
    private static func insertWorkoutLogRow(
        _ database: IronroadDatabase, workoutID: String, endedAt: Date
    ) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO xp_award (workout_id, kind, occurred_at, user_id)
                    VALUES (?, 'earned', ?, 'owner')
                    """,
                arguments: [workoutID, endedAt.timeIntervalSince1970]
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_log (workout_id, title, started_at, ended_at, user_id)
                    VALUES (?, 'Session', ?, ?, 'owner')
                    """,
                arguments: [workoutID, endedAt.timeIntervalSince1970, endedAt.timeIntervalSince1970]
            )
        }
    }

    private static func insertScoredSet(
        _ database: IronroadDatabase,
        workoutID: String,
        exerciseIndex: Int,
        setIndex: Int,
        skill: Skill,
        weightKilograms: Double,
        repetitions: Double,
        endedAt: Date
    ) async throws {
        try await database.writer.write { db in
            let workoutExists = try Bool.fetchOne(
                db, sql: "SELECT EXISTS(SELECT 1 FROM workout_log WHERE workout_id = ?)",
                arguments: [workoutID]
            ) ?? false
            if !workoutExists {
                try db.execute(
                    sql: """
                        INSERT INTO xp_award (workout_id, kind, occurred_at, user_id)
                        VALUES (?, 'earned', ?, 'owner')
                        """,
                    arguments: [workoutID, endedAt.timeIntervalSince1970]
                )
                try db.execute(
                    sql: """
                        INSERT INTO workout_log (workout_id, title, started_at, ended_at, user_id)
                        VALUES (?, 'Session', ?, ?, 'owner')
                        """,
                    arguments: [workoutID, endedAt.timeIntervalSince1970, endedAt.timeIntervalSince1970]
                )
            }
            let exerciseExists = try Bool.fetchOne(
                db,
                sql: "SELECT EXISTS(SELECT 1 FROM workout_exercise WHERE workout_id = ? AND exercise_index = ?)",
                arguments: [workoutID, exerciseIndex]
            ) ?? false
            if !exerciseExists {
                try db.execute(
                    sql: """
                        INSERT INTO workout_exercise (workout_id, exercise_index, title, template_id, user_id)
                        VALUES (?, ?, 'Exercise', 'template', 'owner')
                        """,
                    arguments: [workoutID, exerciseIndex]
                )
            }
            try db.execute(
                sql: """
                    INSERT INTO workout_set (
                        workout_id, exercise_index, set_index, set_type, weight_kg, repetitions,
                        is_scored, user_id
                    ) VALUES (?, ?, ?, 'normal', ?, ?, 1, 'owner')
                    """,
                arguments: [workoutID, exerciseIndex, setIndex, weightKilograms, repetitions]
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_set_xp (workout_id, exercise_index, set_index, skill, xp, user_id)
                    VALUES (?, ?, ?, ?, ?, 'owner')
                    """,
                arguments: [workoutID, exerciseIndex, setIndex, skill.rawValue, weightKilograms * repetitions]
            )
        }
    }
}
