import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

private let skillLedgerDate = Date(timeIntervalSince1970: 1_788_270_000)

private func detailedSkillLedgerWorkout(
    id: String,
    endedAt: Date = skillLedgerDate
) -> WorkoutDetailPayload {
    WorkoutDetailPayload(
        id: id,
        title: "Arms Day",
        startedAt: endedAt.addingTimeInterval(-2_700),
        endedAt: endedAt,
        attributions: [
            .init(skill: .biceps, xp: 150),
            .init(skill: .forearms, xp: 30)
        ],
        exercises: [
            WorkoutExercisePayload(
                index: 0,
                title: "Barbell Curl",
                templateID: "barbell-curl",
                sets: [
                    WorkoutSetPayload(
                        index: 0,
                        type: "normal",
                        weightKilograms: 40,
                        repetitions: 8,
                        distanceMetres: nil,
                        durationSeconds: nil,
                        rpe: 8,
                        attributions: [
                            .init(skill: .biceps, xp: 40),
                            .init(skill: .forearms, xp: 10)
                        ],
                        isScored: true,
                        message: nil
                    ),
                    WorkoutSetPayload(
                        index: 1,
                        type: "normal",
                        weightKilograms: 35,
                        repetitions: 10,
                        distanceMetres: nil,
                        durationSeconds: nil,
                        rpe: 9,
                        attributions: [.init(skill: .biceps, xp: 60)],
                        isScored: true,
                        message: nil
                    )
                ]
            ),
            WorkoutExercisePayload(
                index: 1,
                title: "Hammer Curl",
                templateID: "hammer-curl",
                sets: [WorkoutSetPayload(
                    index: 0,
                    type: "normal",
                    weightKilograms: 18,
                    repetitions: 10,
                    distanceMetres: nil,
                    durationSeconds: nil,
                    rpe: nil,
                    attributions: [
                        .init(skill: .biceps, xp: 50),
                        .init(skill: .forearms, xp: 20)
                    ],
                    isScored: true,
                    message: nil
                )]
            )
        ],
        detailsAvailable: true,
        detailMessage: nil
    )
}

private func lazySkillLedgerWorkout(id: String) -> WorkoutDetailPayload {
    WorkoutDetailPayload(
        id: id,
        title: "Repeated Curls",
        startedAt: skillLedgerDate.addingTimeInterval(-1_800),
        endedAt: skillLedgerDate,
        attributions: [
            .init(skill: .biceps, xp: 150),
            .init(skill: .forearms, xp: 30)
        ],
        exercises: [
            WorkoutExercisePayload(
                index: 2,
                title: "Cable Curl",
                templateID: "cable-curl",
                sets: [
                    WorkoutSetPayload(
                        index: 4,
                        type: "normal",
                        weightKilograms: 20,
                        repetitions: 12,
                        distanceMetres: nil,
                        durationSeconds: nil,
                        rpe: 8,
                        attributions: [.init(skill: .biceps, xp: 0)],
                        isScored: true,
                        message: nil
                    ),
                    WorkoutSetPayload(
                        index: 1,
                        type: "normal",
                        weightKilograms: 25,
                        repetitions: 10,
                        distanceMetres: nil,
                        durationSeconds: nil,
                        rpe: 9,
                        attributions: [
                            .init(skill: .biceps, xp: 40),
                            .init(skill: .forearms, xp: 10)
                        ],
                        isScored: true,
                        message: nil
                    )
                ]
            ),
            WorkoutExercisePayload(
                index: 9,
                title: "Cable Curl",
                templateID: "cable-curl",
                sets: [
                    WorkoutSetPayload(
                        index: 8,
                        type: "unknown",
                        weightKilograms: nil,
                        repetitions: nil,
                        distanceMetres: nil,
                        durationSeconds: nil,
                        rpe: nil,
                        attributions: [],
                        isScored: false,
                        message: "Unsupported set type."
                    ),
                    WorkoutSetPayload(
                        index: 3,
                        type: "failure",
                        weightKilograms: 18,
                        repetitions: 15,
                        distanceMetres: nil,
                        durationSeconds: nil,
                        rpe: 10,
                        attributions: [
                            .init(skill: .biceps, xp: 110),
                            .init(skill: .forearms, xp: 20)
                        ],
                        isScored: true,
                        message: nil
                    )
                ]
            )
        ],
        detailsAvailable: true,
        detailMessage: nil
    )
}

@Suite("SQLite skill ledger")
struct SQLiteSkillLedgerStoreTests {
    @Test("An earned award is returned as exact exercise occurrences")
    func exactExerciseRows() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        try await scoreStore.commit(
            workoutID: "arms-1",
            xpBySkill: [.biceps: 150, .forearms: 30],
            kind: .earned,
            occurredAt: skillLedgerDate,
            rollingBests: [:],
            workout: detailedSkillLedgerWorkout(id: "arms-1")
        )

        let page = try await SQLiteSkillLedgerStore(database: database).entries(
            for: .biceps,
            awardLimit: 50,
                user: .owner
        )

        #expect(page.hasMore == false)
        #expect(page.entries.map(\.exerciseIndex) == [0, 1])
        #expect(page.entries.map(\.exerciseTitle) == ["Barbell Curl", "Hammer Curl"])
        // The template ID is what the apps key an exercise's picture on.
        #expect(page.entries.map(\.exerciseTemplateID) == ["barbell-curl", "hammer-curl"])
        #expect(page.entries.map(\.setCount) == [2, 1])
        #expect(page.entries.map(\.xp) == [100, 50])
        #expect(page.entries.allSatisfy { $0.kind == XPKind.earned.rawValue })
        #expect(page.entries.allSatisfy { $0.detailsAvailable })
        #expect(page.entries.allSatisfy { $0.workoutID == "arms-1" })
        #expect(page.entries.allSatisfy { $0.workoutTitle == "Arms Day" })
        #expect(page.entries.allSatisfy { $0.occurredAt == skillLedgerDate })
        #expect(Set(page.entries.map(\.id)).count == 2)
    }

    @Test("Detailed rows lazily resolve to their exact stored sets")
    func detailedRowsResolveThroughWorkoutHistory() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = lazySkillLedgerWorkout(id: "repeated-curls")
        try await SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 }).commit(
            workoutID: workout.id,
            xpBySkill: [.biceps: 150, .forearms: 30],
            kind: .earned,
            occurredAt: skillLedgerDate,
            rollingBests: [:],
            workout: workout
        )

        let ledger = try await SQLiteSkillLedgerStore(database: database)
            .entries(for: .biceps, awardLimit: 50, user: .owner)
        let detail = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .workout(id: workout.id, for: .owner)
        )

        #expect(detail.id == workout.id)
        #expect(detail.detailsAvailable)
        #expect(detail.exercises.map(\.index) == [2, 9])
        #expect(ledger.entries.map(\.exerciseIndex) == [2, 9])
        #expect(ledger.entries.map(\.exerciseTitle) == ["Cable Curl", "Cable Curl"])
        #expect(ledger.entries.map(\.setCount) == [2, 1])
        #expect(ledger.entries.map(\.xp) == [40, 110])

        for entry in ledger.entries {
            #expect(entry.kind == XPKind.earned.rawValue)
            #expect(entry.detailsAvailable)
            #expect(entry.workoutID == detail.id)
            let exerciseIndex = try #require(entry.exerciseIndex)
            let exercise = try #require(
                detail.exercises.first { $0.index == exerciseIndex }
            )
            let contributingSets = exercise.sets.filter { set in
                set.attributions.contains { $0.skill == Skill.biceps.rawValue }
            }
            let selectedSkillXP = contributingSets.reduce(0.0) { total, set in
                total + (set.attributions.first {
                    $0.skill == Skill.biceps.rawValue
                }?.xp ?? 0)
            }

            #expect(exercise.title == entry.exerciseTitle)
            #expect(contributingSets.count == entry.setCount)
            #expect(WorkoutHistoryConstants.default.reconciles(
                selectedSkillXP,
                entry.xp
            ))
        }

        let firstOccurrence = try #require(
            detail.exercises.first { $0.index == 2 }
        )
        #expect(firstOccurrence.sets.map(\.index) == [1, 4])
        #expect(firstOccurrence.sets[0].totalXP == 50)
        #expect(firstOccurrence.sets[0].attributions.first {
            $0.skill == Skill.biceps.rawValue
        }?.xp == 40)
        #expect(firstOccurrence.sets[1].attributions.first {
            $0.skill == Skill.biceps.rawValue
        }?.xp == 0)

        let secondOccurrence = try #require(
            detail.exercises.first { $0.index == 9 }
        )
        #expect(secondOccurrence.sets.map(\.index) == [3, 8])
        #expect(secondOccurrence.sets[1].isScored == false)
        #expect(secondOccurrence.sets[1].attributions.isEmpty)
    }

    @Test("The bound counts awards and never cuts an exercise trace in half")
    func boundedByAward() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let xpStore = SQLiteSkillXPStore(database: database)
        try await xpStore.append(
            workoutID: "legacy",
            xpBySkill: [.biceps: 25],
            kind: .earned,
            occurredAt: skillLedgerDate.addingTimeInterval(-60),
            for: .owner
        )
        try await scoreStore.commit(
            workoutID: "arms-1",
            xpBySkill: [.biceps: 150, .forearms: 30],
            kind: .earned,
            occurredAt: skillLedgerDate,
            rollingBests: [:],
            workout: detailedSkillLedgerWorkout(id: "arms-1")
        )

        let store = SQLiteSkillLedgerStore(database: database)
        let recent = try await store.entries(for: .biceps, awardLimit: 1, user: .owner)
        #expect(recent.hasMore)
        #expect(recent.entries.count == 2)
        #expect(recent.entries.allSatisfy { $0.workoutID == "arms-1" })

        let complete = try await store.entries(for: .biceps, awardLimit: 50, user: .owner)
        #expect(complete.hasMore == false)
        #expect(complete.entries.count == 3)
        let legacy = try #require(complete.entries.last)
        #expect(legacy.workoutID == "legacy")
        #expect(legacy.workoutTitle == "Workout")
        #expect(legacy.exerciseIndex == nil)
        #expect(legacy.exerciseTitle == nil)
        #expect(legacy.exerciseTemplateID == nil)
        #expect(legacy.setCount == 0)
        #expect(legacy.xp == 25)
        #expect(legacy.detailsAvailable == false)
    }

    @Test("Granted XP remains an aggregate even when its workout has a trace")
    func grantedFallback() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let xpStore = SQLiteSkillXPStore(database: database)
        try await scoreStore.commit(
            workoutID: "arms-1",
            xpBySkill: [.biceps: 150, .forearms: 30],
            kind: .earned,
            occurredAt: skillLedgerDate,
            rollingBests: [:],
            workout: detailedSkillLedgerWorkout(id: "arms-1")
        )
        try await xpStore.append(
            workoutID: "arms-1",
            xpBySkill: [.biceps: 75],
            kind: .granted,
            occurredAt: skillLedgerDate.addingTimeInterval(1),
            for: .owner
        )

        let page = try await SQLiteSkillLedgerStore(database: database).entries(
            for: .biceps,
            awardLimit: 50,
                user: .owner
        )
        let granted = try #require(page.entries.first)

        #expect(granted.kind == XPKind.granted.rawValue)
        #expect(granted.workoutTitle == "Arms Day")
        #expect(granted.xp == 75)
        #expect(granted.exerciseIndex == nil)
        #expect(granted.exerciseTitle == nil)
        #expect(granted.setCount == 0)
        #expect(granted.detailsAvailable == false)
    }

    @Test("The selected skill excludes other attributions and reconciles every award kind")
    func selectedSkillReconcilesToTotals() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let xpStore = SQLiteSkillXPStore(database: database)
        try await xpStore.append(
            workoutID: "legacy",
            xpBySkill: [.biceps: 25, .forearms: 5],
            kind: .earned,
            occurredAt: skillLedgerDate.addingTimeInterval(-1),
            for: .owner
        )
        try await scoreStore.commit(
            workoutID: "arms-1",
            xpBySkill: [.biceps: 150, .forearms: 30],
            kind: .earned,
            occurredAt: skillLedgerDate,
            rollingBests: [:],
            workout: detailedSkillLedgerWorkout(id: "arms-1")
        )
        try await xpStore.append(
            workoutID: "lamp-1",
            xpBySkill: [.biceps: 75, .forearms: 7],
            kind: .granted,
            occurredAt: skillLedgerDate.addingTimeInterval(1),
            for: .owner
        )

        let ledger = SQLiteSkillLedgerStore(database: database)
        let biceps = try await ledger.entries(for: .biceps, awardLimit: 50, user: .owner)
        let forearms = try await ledger.entries(for: .forearms, awardLimit: 50, user: .owner)
        let totals = try await xpStore.totals(for: .owner)
        let bicepsTotal = try #require(totals.first { $0.skill == .biceps })
        let forearmsTotal = try #require(totals.first { $0.skill == .forearms })

        #expect(biceps.entries.map(\.xp) == [75, 100, 50, 25])
        #expect(forearms.entries.map(\.xp) == [7, 10, 20, 5])
        #expect(biceps.entries.reduce(0) { $0 + $1.xp } == bicepsTotal.total)
        #expect(forearms.entries.reduce(0) { $0 + $1.xp } == forearmsTotal.total)

        let empty = try await ledger.entries(for: .prayer, awardLimit: 50, user: .owner)
        #expect(empty.entries.isEmpty)
        #expect(empty.hasMore == false)
    }

    @Test("Atrophy rows merge into the ledger in date order and reconcile to SkillTotals.total (nt-decay-warning-ux, D3)")
    func decayRowsMergeAndReconcile() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner)
        try await scoreStore.commit(
            workoutID: "arms-1",
            xpBySkill: [.biceps: 150, .forearms: 30],
            kind: .earned,
            occurredAt: skillLedgerDate,
            rollingBests: [:],
            workout: detailedSkillLedgerWorkout(id: "arms-1")
        )
        // Two nightly decay events, inserted directly: `SQLiteSkillDecayStore`'s
        // own grace/timing rules are exercised elsewhere; only the ledger
        // read's merge is under test here. The later night sits between the
        // two "arms-1" exercise rows' shared timestamp and now, proving the
        // merge is by date, not appended to either end.
        let olderNight = skillLedgerDate.addingTimeInterval(-3_600)
        let newerNight = skillLedgerDate.addingTimeInterval(3_600)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
                VALUES (?, 'biceps', '2026-09-22', 4, ?)
                """, arguments: [UserID.owner.rawValue, olderNight.timeIntervalSince1970])
            try db.execute(sql: """
                INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
                VALUES (?, 'biceps', '2026-09-24', 13, ?)
                """, arguments: [UserID.owner.rawValue, newerNight.timeIntervalSince1970])
        }

        let ledger = SQLiteSkillLedgerStore(database: database)
        let page = try await ledger.entries(for: .biceps, awardLimit: 50, user: .owner)
        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        let bicepsTotal = try #require(totals.first { $0.skill == .biceps })

        // Newest first: the 09-24 decay row, then the two "arms-1" exercise
        // rows (a shared timestamp, so index order breaks the tie), then the
        // older 09-22 decay row.
        #expect(page.entries.map(\.kind) == ["decay", "earned", "earned", "decay"])
        #expect(page.entries.map(\.xp) == [-13, 100, 50, -4])
        #expect(page.entries[0].workoutTitle == "Nightly atrophy")
        #expect(page.entries[0].detailsAvailable == false)
        #expect(page.entries[0].exerciseIndex == nil)
        #expect(page.entries[0].occurredAt == newerNight)
        #expect(bicepsTotal.decayed == 17)
        #expect(page.entries.reduce(0) { $0 + $1.xp } == bicepsTotal.total)
        #expect(bicepsTotal.total == 150 - 17)

        // The other skill on the same workout never sees biceps' decay.
        let forearms = try await ledger.entries(for: .forearms, awardLimit: 50, user: .owner)
        #expect(forearms.entries.allSatisfy { $0.kind != "decay" })
    }

    @Test("The decay bound counts events, not exercise-split award rows (nt-decay-warning-ux, D3)")
    func decayBoundedByEventCount() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            for day in ["2026-09-20", "2026-09-21", "2026-09-22"] {
                try db.execute(sql: """
                    INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
                    VALUES (?, 'prayer', ?, 1, ?)
                    """, arguments: [UserID.owner.rawValue, day, skillLedgerDate.timeIntervalSince1970])
            }
        }

        let ledger = SQLiteSkillLedgerStore(database: database)
        let bounded = try await ledger.entries(for: .prayer, awardLimit: 2, user: .owner)
        #expect(bounded.hasMore)
        #expect(bounded.entries.count == 2)

        let complete = try await ledger.entries(for: .prayer, awardLimit: 50, user: .owner)
        #expect(complete.hasMore == false)
        #expect(complete.entries.count == 3)
    }

    @Test("A paused night mid-decay writes a skill_decay_event row, but it never shows as a zero-XP Atrophy row (nt-decay-warning-ux, should-fix, third review)")
    func pausedNightsNeverShowAsZeroXPAtrophy() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        try await xpStore.append(
            workoutID: "peak", xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: 50))],
            kind: .earned, occurredAt: skillLedgerDate, for: .owner
        )

        // A five-day pause starting ten days past chest's 21-day grace —
        // the same shape `SQLiteSkillDecayStoreTests.pauseInTheMiddleDelaysTheTotal`
        // uses. Every night inside it is still past grace, so the evaluator
        // still appends one `skill_decay_event` row per night to advance
        // `lastEvaluatedDay`; each of those rows removes 0 XP, because the
        // pause holds the projection's target still.
        let pauseStart = skillLedgerDate.addingTimeInterval(31 * 86_400)
        let pauseEnd = pauseStart.addingTimeInterval(5 * 86_400)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO decay_pause (user_id, pause_id, started_at, ended_at, created_at)
                VALUES (?, ?, ?, ?, ?)
                """, arguments: [
                    UserID.owner.rawValue, "p1", pauseStart.timeIntervalSince1970,
                    pauseEnd.timeIntervalSince1970, pauseStart.timeIntervalSince1970
                ])
        }

        let decayStore = SQLiteSkillDecayStore(database: database)
        let checkpoint = skillLedgerDate.addingTimeInterval(60 * 86_400)
        _ = try await decayStore.evaluate(at: checkpoint, for: .owner)

        // Confirms the scenario actually produces zero-XP rows in the
        // canonical table — otherwise this test would pass for the wrong
        // reason (nothing to filter).
        let zeroRows = try await database.writer.read { db in
            try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM skill_decay_event
                WHERE user_id = ? AND skill = 'chest' AND xp_removed = 0
                """, arguments: [UserID.owner.rawValue])
        }
        #expect((zeroRows ?? 0) > 0, "the scenario must actually produce paused zero-XP rows for this test to mean anything")

        let ledger = SQLiteSkillLedgerStore(database: database)
        let page = try await ledger.entries(for: .chest, awardLimit: 1_000, user: .owner)
        let decayRows = page.entries.filter { $0.kind == SkillLedgerEntryKind.decay }
        #expect(!decayRows.isEmpty, "the non-paused nights must still show as Atrophy rows")
        #expect(decayRows.allSatisfy { $0.xp < 0 }, "a night that removed no XP must never appear as an Atrophy row")
    }

    @Test("A request without the capability flag gets no Atrophy rows at all (nt-decay-warning-ux, blocker fix)")
    func decayEventsExcludedWithoutCapabilityFlag() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner)
        try await scoreStore.commit(
            workoutID: "arms-1",
            xpBySkill: [.biceps: 150, .forearms: 30],
            kind: .earned,
            occurredAt: skillLedgerDate,
            rollingBests: [:],
            workout: detailedSkillLedgerWorkout(id: "arms-1")
        )
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
                VALUES (?, 'biceps', '2026-09-24', 13, ?)
                """, arguments: [
                    UserID.owner.rawValue,
                    skillLedgerDate.addingTimeInterval(3_600).timeIntervalSince1970
                ])
        }

        let ledger = SQLiteSkillLedgerStore(database: database)
        let gated = try await ledger.entries(
            for: .biceps, awardLimit: 50, includeDecayEvents: false, user: .owner
        )
        #expect(gated.entries.allSatisfy { $0.kind != SkillLedgerEntryKind.decay })
        #expect(gated.entries.map(\.xp) == [100, 50])
        #expect(gated.hasMore == false)

        // The default (an older call site that never names the parameter)
        // still opts in, the same behaviour every prior test above relies on.
        let defaulted = try await ledger.entries(for: .biceps, awardLimit: 50, user: .owner)
        #expect(defaulted.entries.contains { $0.kind == SkillLedgerEntryKind.decay })

        let opted = try await ledger.entries(
            for: .biceps, awardLimit: 50, includeDecayEvents: true, user: .owner
        )
        #expect(opted.entries.contains { $0.kind == SkillLedgerEntryKind.decay })
    }

    @Test("A corrupt exercise split is rejected instead of being reconstructed")
    func mismatchIsRejected() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 }).commit(
            workoutID: "arms-1",
            xpBySkill: [.biceps: 150, .forearms: 30],
            kind: .earned,
            occurredAt: skillLedgerDate,
            rollingBests: [:],
            workout: detailedSkillLedgerWorkout(id: "arms-1")
        )
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE workout_set_xp
                    SET xp = 1
                    WHERE workout_id = 'arms-1'
                      AND exercise_index = 0
                      AND set_index = 0
                      AND skill = 'biceps'
                    """
            )
        }

        await #expect(throws: SQLiteSkillLedgerError.attributionMismatch(
            workoutID: "arms-1",
            skill: .biceps
        )) {
            try await SQLiteSkillLedgerStore(database: database).entries(
                for: .biceps,
                awardLimit: 50,
                user: .owner
            )
        }
    }

    @Test(
        "A Hevy-shaped workout (no `derived-` prefix) with a title, earned XP and no trace rows still throws attributionMismatch, rather than being mistaken for a derived award's deliberately traceless shape"
    )
    func hevyShapedZeroTraceRowsStillThrows() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 }).commit(
            workoutID: "arms-1",
            xpBySkill: [.biceps: 150, .forearms: 30],
            kind: .earned,
            occurredAt: skillLedgerDate,
            rollingBests: [:],
            workout: detailedSkillLedgerWorkout(id: "arms-1")
        )
        // Simulate the trace being lost after the fact — a titled, earned
        // Hevy workout with its exercise/set rows gone, the exact shape a
        // reconciliation bypass keyed on "no trace rows" (rather than on the
        // `derived-` prefix) would wrongly wave through.
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM workout_set_xp WHERE workout_id = 'arms-1'")
            try db.execute(sql: "DELETE FROM workout_set WHERE workout_id = 'arms-1'")
            try db.execute(sql: "DELETE FROM workout_exercise WHERE workout_id = 'arms-1'")
        }

        await #expect(throws: SQLiteSkillLedgerError.attributionMismatch(
            workoutID: "arms-1",
            skill: .biceps
        )) {
            try await SQLiteSkillLedgerStore(database: database).entries(
                for: .biceps,
                awardLimit: 50,
                user: .owner
            )
        }
    }

    @Test("A truncated award page never shows a decay row from a period it cannot vouch for — the reverse direction is not trimmed, by design (nt-decay-warning-ux, should-fix, second review; corrected third review — only one direction trims)")
    func awardTruncationTrimsTheDecayGapItLeftBehind() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        let newest = skillLedgerDate
        let middle = skillLedgerDate.addingTimeInterval(-1_800)
        let oldest = skillLedgerDate.addingTimeInterval(-3_600)
        try await xpStore.append(workoutID: "legacy-newest", xpBySkill: [.biceps: 25], kind: .earned, occurredAt: newest, for: .owner)
        try await xpStore.append(workoutID: "legacy-oldest", xpBySkill: [.biceps: 10], kind: .earned, occurredAt: oldest, for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
                VALUES (?, 'biceps', '2026-09-24', 3, ?)
                """, arguments: [UserID.owner.rawValue, middle.timeIntervalSince1970])
        }

        let ledger = SQLiteSkillLedgerStore(database: database)
        // Only the newest award fits in a page of 1: the decay row sits
        // exactly in the gap the truncated "legacy-oldest" award left behind
        // (`middle` is between `oldest` and `newest`), so pre-fix it would
        // appear floating with no sign that an older award exists there too.
        let truncated = try await ledger.entries(for: .biceps, awardLimit: 1, user: .owner)
        #expect(truncated.entries.map(\.workoutID) == ["legacy-newest"])
        #expect(truncated.hasMore)

        // Nothing is truncated at the full page: all three rows show, still
        // date-ordered, and the decay row is not trimmed here.
        let complete = try await ledger.entries(for: .biceps, awardLimit: 50, user: .owner)
        #expect(complete.entries.map(\.kind) == ["earned", "decay", "earned"])
        #expect(complete.entries.map(\.workoutID) == ["legacy-newest", "decay-2026-09-24", "legacy-oldest"])
        #expect(complete.hasMore == false)
    }

    @Test("The row sum stops reconciling once a skill has a muscle-memory bonus — a known, documented gap (nt-decay-warning-ux, should-fix, second review)")
    func rowSumDoesNotReconcileWhenMuscleMemoryContributed() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        // The spec's situation (mirrors `SQLiteMuscleMemoryTests`): a peak,
        // then well past lifting's 21-day grace, so the next award pays
        // the muscle-memory multiplier and gets its own `muscle_memory_event`
        // row — the row this ledger does not read.
        try await xpStore.append(
            workoutID: "peak", xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: 50))],
            kind: .earned, occurredAt: skillLedgerDate, for: .owner
        )
        _ = try await SQLiteSkillDecayStore(database: database).evaluate(
            at: skillLedgerDate.addingTimeInterval(120 * 86_400), for: .owner
        )
        try await xpStore.append(
            workoutID: "climb-back", xpBySkill: [.chest: 1_000],
            kind: .earned, occurredAt: skillLedgerDate.addingTimeInterval(121 * 86_400), for: .owner
        )

        let totals = try #require(try await xpStore.totals(for: .owner).first { $0.skill == .chest })
        #expect(totals.muscleMemory > 0, "the scenario must actually produce a bonus for this test to mean anything")

        // A raised store limit so this scenario's many nightly decay rows
        // (120 days past grace) are never truncated — that truncation, and
        // the resulting trim, is `awardTruncationTrimsTheDecayGapItLeftBehind`'s
        // own concern, not this test's; mixing the two here would make the row
        // sum depend on where decay's own page happens to cut off rather
        // than on the muscle-memory gap this test exists to document.
        let ledger = SQLiteSkillLedgerStore(
            database: database,
            constants: SkillLedgerConstants(defaultAwardLimit: 50, maximumAwardLimit: 1_000)
        )
        let page = try await ledger.entries(for: .chest, awardLimit: 1_000, user: .owner)
        #expect(page.hasMore == false)
        let rowSum = page.entries.reduce(0.0) { $0 + $1.xp }
        // Documents, rather than silently ships, the known gap
        // (`SkillLedgerEntryPayload`'s own doc comment): the plain sum
        // undercounts the total by exactly the untracked muscle-memory bonus.
        #expect(abs((rowSum + totals.muscleMemory) - totals.total) < 1e-6)
        #expect(abs(rowSum - totals.total) > 1e-6)
    }
}
