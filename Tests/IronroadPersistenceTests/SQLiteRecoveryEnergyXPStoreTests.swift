import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

@Suite("SQLite Energy XP finalization")
struct SQLiteRecoveryEnergyXPStoreTests {
    private let start = Date(timeIntervalSince1970: 10_000)
    private let end = Date(timeIntervalSince1970: 10_600)

    @Test("A scored workout creates one stable pending challenge")
    func pendingChallenge() async throws {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(database: database)
        let store = SQLiteRecoveryEnergyXPStore(database: database)

        let first = try await store.pendingChallenges(limit: 50, for: .owner)
        let second = try await store.pendingChallenges(limit: 50, for: .owner)
        let challenge = try #require(first.challenges.first)
        #expect(first == second)
        #expect(challenge.workoutID == "workout-1")
        #expect(challenge.debitSequence == 1)
        #expect(challenge.startedAt == start)
        #expect(challenge.formulaVersion == 1)
        #expect(challenge.energyRulesVersion == 1)
        #expect(challenge.evidenceVersion == 1)
        #expect(!challenge.challenge.isEmpty)

        // Progression waits for one terminal multiplier, so a later tired
        // result can never make the user's visible XP or level move backwards.
        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(totals.first(where: { $0.skill == .chest })?.earned == 0)
        let ledger = try await SQLiteSkillLedgerStore(database: database)
            .entries(for: .chest, awardLimit: 10, user: .owner)
        #expect(ledger.entries.isEmpty)

        // History may still explain the immutable base trace while clearly
        // carrying a pending outcome.
        let history = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .recentWorkouts(limit: 10, for: .owner).first
        )
        #expect(history.totalXP == 120)
        #expect(history.recoveryEnergyXP?.status == .pending)
        #expect(history.recoveryEnergyXP?.baseXP == 120)
    }

    @Test("Exhausted finalization projects every XP read without mutating base facts")
    func exhaustedProjection() async throws {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(database: database)
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { Date(timeIntervalSince1970: 20_000) }
        )
        let challenge = try #require(
            try await store.pendingChallenges(limit: 50, for: .owner).challenges.first
        )
        let attestation = makeAttestation(challenge: challenge, balance: 9)

        let result = try await store.apply(attestation, for: .owner)
        guard case .applied(let outcome) = result else {
            Issue.record("Expected applied; got \(result)")
            return
        }
        #expect(outcome.status == .applied)
        #expect(outcome.tier == .exhausted)
        #expect(outcome.multiplier == .init(numerator: 1, denominator: 4))
        #expect(outcome.baseXP == 120)
        #expect(outcome.awardedXP == 30)
        #expect(try await store.pendingChallenges(limit: 50, for: .owner).challenges.isEmpty)

        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(totals.first(where: { $0.skill == .chest })?.earned == 30)

        let summary = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .recentWorkouts(limit: 10, for: .owner).first
        )
        #expect(summary.totalXP == 30)
        #expect(summary.recoveryEnergyXP == outcome)

        let detail = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .workout(id: "workout-1", for: .owner)
        )
        #expect(detail.totalXP == 30)
        #expect(detail.exercises.first?.sets.first?.totalXP == 30)
        #expect(detail.recoveryEnergyXP == outcome)

        let ledger = try await SQLiteSkillLedgerStore(database: database)
            .entries(for: .chest, awardLimit: 10, user: .owner)
        #expect(ledger.entries.map(\.xp) == [30])

        let immutableBase: [Double] = try await database.writer.read { db in
            [
                try Double.fetchOne(
                    db,
                    sql: "SELECT xp FROM xp_event WHERE workout_id = 'workout-1'"
                ) ?? -1,
                try Double.fetchOne(
                    db,
                    sql: "SELECT xp FROM workout_set_xp WHERE workout_id = 'workout-1'"
                ) ?? -1
            ]
        }
        #expect(immutableBase == [120, 120])
    }

    @Test("Every Energy boundary projects one rational through all XP surfaces")
    func allTierBoundariesProjectAcrossEveryReadModel() async throws {
        let cases: [(
            balance: Int,
            tier: RecoveryEnergyXPTier,
            multiplier: RecoveryEnergyXPMultiplier
        )] = [
            (100, .freshLegs, .init(numerator: 11, denominator: 10)),
            (99, .normal, .init(numerator: 1, denominator: 1)),
            (30, .normal, .init(numerator: 1, denominator: 1)),
            (29, .lowEnergy, .init(numerator: 3, denominator: 4)),
            (10, .lowEnergy, .init(numerator: 3, denominator: 4)),
            (9, .exhausted, .init(numerator: 1, denominator: 4)),
            (0, .exhausted, .init(numerator: 1, denominator: 4))
        ]

        for testCase in cases {
            let database = try IronroadDatabase.inMemory()
            try await insertProjectionWorkout(database: database)
            let store = SQLiteRecoveryEnergyXPStore(
                database: database,
                now: { Date(timeIntervalSince1970: 20_000) }
            )
            let challenge = try #require(
                try await store.pendingChallenges(limit: 50, for: .owner).challenges.first
            )

            guard case .applied(let outcome) = try await store.apply(
                makeAttestation(
                    challenge: challenge,
                    balance: testCase.balance
                ),
                for: .owner
            ) else {
                Issue.record("Balance \(testCase.balance) did not apply")
                continue
            }

            let projected: (Double) -> Double = {
                testCase.multiplier.applying(to: $0)
            }
            #expect(outcome.tier == testCase.tier)
            #expect(outcome.multiplier == testCase.multiplier)
            #expect(isClose(outcome.baseXP, 1_321.25))
            #expect(isClose(outcome.awardedXP, projected(1_321.25)))

            let historyStore = SQLiteWorkoutHistoryStore(database: database)
            let summary = try #require(
                try await historyStore.recentWorkouts(limit: 10, for: .owner).first
            )
            let detail = try #require(
                try await historyStore.workout(id: "projection-workout", for: .owner)
            )
            #expect(summary.recoveryEnergyXP == outcome)
            #expect(detail.recoveryEnergyXP == outcome)
            assertAttributions(
                summary.attributions,
                expected: [
                    .chest: projected(1_000.5),
                    .back: projected(320.75),
                    .shoulders: projected(0)
                ]
            )
            assertAttributions(
                detail.attributions,
                expected: [
                    .chest: projected(1_000.5),
                    .back: projected(320.75),
                    .shoulders: projected(0)
                ]
            )
            #expect(isClose(summary.totalXP, projected(1_321.25)))
            #expect(isClose(detail.totalXP, projected(1_321.25)))

            let firstExercise = try #require(
                detail.exercises.first(where: { $0.index == 0 })
            )
            #expect(isClose(firstExercise.totalXP, projected(1_001)))
            assertAttributions(
                firstExercise.attributions,
                expected: [
                    .chest: projected(800.5),
                    .back: projected(200.5),
                    .shoulders: projected(0)
                ]
            )
            let firstSet = try #require(
                firstExercise.sets.first(where: { $0.index == 0 })
            )
            #expect(isClose(firstSet.totalXP, projected(800.75)))
            assertAttributions(
                firstSet.attributions,
                expected: [
                    .chest: projected(600.25),
                    .back: projected(200.5),
                    .shoulders: projected(0)
                ]
            )
            let secondSet = try #require(
                firstExercise.sets.first(where: { $0.index == 1 })
            )
            #expect(isClose(secondSet.totalXP, projected(200.25)))
            assertAttributions(
                secondSet.attributions,
                expected: [
                    .chest: projected(200.25),
                    .back: projected(0),
                    .shoulders: projected(0)
                ]
            )

            let secondExercise = try #require(
                detail.exercises.first(where: { $0.index == 1 })
            )
            #expect(isClose(secondExercise.totalXP, projected(320.25)))
            assertAttributions(
                secondExercise.attributions,
                expected: [
                    .chest: projected(200),
                    .back: projected(120.25),
                    .shoulders: projected(0)
                ]
            )

            let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
            let totalsBySkill = Dictionary(uniqueKeysWithValues: totals.map {
                ($0.skill, $0)
            })
            let expectedXP: [Skill: Double] = [
                .chest: projected(1_000.5),
                .back: projected(320.75),
                .shoulders: projected(0)
            ]
            for skill in Skill.allCases {
                let total = try #require(totalsBySkill[skill])
                let expected = expectedXP[skill] ?? 0
                #expect(isClose(total.earned, expected))
                #expect(total.granted == 0)
                #expect(total.level == expectedLevel(for: expected))
            }

            let skillsPayload = SkillsPayload(totals: totals)
            for skill in Skill.allCases {
                let payload = try #require(
                    skillsPayload.skills.first(where: {
                        $0.skill == skill.rawValue
                    })
                )
                let expected = expectedXP[skill] ?? 0
                #expect(isClose(payload.earnedXP, expected))
                #expect(isClose(payload.totalXP, expected))
                #expect(payload.level == expectedLevel(for: expected))
            }
            let expectedHeadline = Skill.allCases.reduce(0) {
                $0 + expectedLevel(for: expectedXP[$1] ?? 0)
            }
            #expect(skillsPayload.totalLevel == expectedHeadline)
            #expect(
                HeadlineNumbers.totalLevel(
                    levelsBySkill: Dictionary(uniqueKeysWithValues: totals.map {
                        ($0.skill, $0.level)
                    })
                ) == expectedHeadline
            )

            let chestLedger = try await SQLiteSkillLedgerStore(database: database)
                .entries(for: .chest, awardLimit: 10, user: .owner)
            #expect(chestLedger.entries.count == 2)
            #expect(isClose(
                chestLedger.entries.first(where: { $0.exerciseIndex == 0 })?.xp,
                projected(800.5)
            ))
            #expect(isClose(
                chestLedger.entries.first(where: { $0.exerciseIndex == 1 })?.xp,
                projected(200)
            ))
            #expect(isClose(
                chestLedger.entries.reduce(0) { $0 + $1.xp },
                projected(1_000.5)
            ))

            let backLedger = try await SQLiteSkillLedgerStore(database: database)
                .entries(for: .back, awardLimit: 10, user: .owner)
            #expect(backLedger.entries.count == 2)
            #expect(isClose(
                backLedger.entries.first(where: { $0.exerciseIndex == 0 })?.xp,
                projected(200.5)
            ))
            #expect(isClose(
                backLedger.entries.first(where: { $0.exerciseIndex == 1 })?.xp,
                projected(120.25)
            ))
            #expect(isClose(
                backLedger.entries.reduce(0) { $0 + $1.xp },
                projected(320.75)
            ))

            // A scored zero-XP attribution remains an explanatory zero in
            // workout history, but never manufactures a progression entry.
            let zeroLedger = try await SQLiteSkillLedgerStore(database: database)
                .entries(for: .shoulders, awardLimit: 10, user: .owner)
            #expect(zeroLedger.entries.isEmpty)

            let immutableBase = try await database.writer.read { db in
                let events = try SQLiteTestRowSnapshot.fetchAll(
                    db,
                    sql: """
                        SELECT skill, xp FROM xp_event
                        WHERE workout_id = 'projection-workout'
                        ORDER BY skill
                        """
                )
                let sets = try Double.fetchAll(
                    db,
                    sql: """
                        SELECT xp FROM workout_set_xp
                        WHERE workout_id = 'projection-workout'
                        ORDER BY exercise_index, set_index, skill
                        """
                )
                let rollingBest = try SQLiteTestRowSnapshot.fetchOne(
                    db,
                    sql: """
                        SELECT peak, reference_value, last_observation
                        FROM rolling_best
                        WHERE exercise_id = 'compound'
                        """
                )
                return (events, sets, rollingBest)
            }
            #expect(immutableBase.0.count == 3)
            #expect(immutableBase.1.contains(0))
            #expect(immutableBase.1.contains(600.25))
            #expect(immutableBase.2?["peak"] as Double? == 777.25)
            #expect(immutableBase.2?["reference_value"] as Double? == 765.5)
            #expect(
                immutableBase.2?["last_observation"] as Double?
                    == end.timeIntervalSince1970
            )
        }
    }

    @Test("A fault after the terminal UPDATE rolls the outcome and progression back")
    func terminalUpdateFaultRollsBack() async throws {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(database: database)
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { Date(timeIntervalSince1970: 20_000) }
        )
        let challenge = try #require(
            try await store.pendingChallenges(limit: 50, for: .owner).challenges.first
        )
        try await database.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER fail_after_energy_xp_terminal_update
                AFTER UPDATE OF status ON recovery_energy_xp_outcome
                WHEN OLD.workout_id = 'workout-1' AND NEW.status = 'applied'
                BEGIN
                    SELECT RAISE(ABORT, 'injected terminal update fault');
                END
                """)
        }

        await #expect(throws: (any Error).self) {
            try await store.apply(
                makeAttestation(challenge: challenge, balance: 100),
                for: .owner
            )
        }

        let row = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(
                db,
                sql: """
                    SELECT status, pre_workout_balance, tier,
                           multiplier_numerator, multiplier_denominator,
                           store_instance_id, finalized_at
                    FROM recovery_energy_xp_outcome
                    WHERE workout_id = 'workout-1'
                    """
            )
        }
        #expect(row?["status"] as String? == "pending")
        #expect(row?.optional("pre_workout_balance") as Int? == nil)
        #expect(row?.optional("tier") as String? == nil)
        #expect(row?["multiplier_numerator"] as Int? == 1)
        #expect(row?["multiplier_denominator"] as Int? == 1)
        #expect(row?.optional("store_instance_id") as String? == nil)
        #expect(row?.optional("finalized_at") as Double? == nil)
        #expect(try await store.pendingChallenges(limit: 50, for: .owner).challenges.count == 1)

        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(totals.first(where: { $0.skill == .chest })?.earned == 0)
        #expect(
            try await SQLiteSkillLedgerStore(database: database)
                .entries(for: .chest, awardLimit: 10, user: .owner).entries.isEmpty
        )
        let history = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .recentWorkouts(limit: 10, for: .owner).first
        )
        #expect(history.totalXP == 120)
        #expect(history.recoveryEnergyXP?.status == .pending)
    }

    @Test("An exact retry is a no-op and contradictory attestations conflict")
    func idempotenceAndConflict() async throws {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(database: database)
        let store = SQLiteRecoveryEnergyXPStore(database: database)
        let challenge = try #require(
            try await store.pendingChallenges(limit: 50, for: .owner).challenges.first
        )
        let first = makeAttestation(challenge: challenge, balance: 100)

        guard case .applied(let applied) = try await store.apply(first, for: .owner) else {
            Issue.record("First attestation did not apply")
            return
        }
        guard case .duplicate(let duplicate) = try await store.apply(first, for: .owner) else {
            Issue.record("Exact retry was not a duplicate")
            return
        }
        #expect(applied == duplicate)
        #expect(applied.awardedXP == 132)

        let changed = makeAttestation(challenge: challenge, balance: 99)
        #expect(try await store.apply(changed, for: .owner) == .conflict)
        let changedFormula = copyAttestation(first, formulaVersion: 2)
        #expect(try await store.apply(changedFormula, for: .owner) == .conflict)
        let changedEvidence = copyAttestation(first, evidenceVersion: 2)
        #expect(try await store.apply(changedEvidence, for: .owner) == .conflict)
        var wrongChallenge = first
        wrongChallenge = RecoveryEnergyXPAttestationPayload(
            workoutID: wrongChallenge.workoutID,
            challenge: "wrong",
            preWorkoutBalance: wrongChallenge.preWorkoutBalance,
            energyRulesVersion: wrongChallenge.energyRulesVersion,
            storeInstanceID: wrongChallenge.storeInstanceID,
            ledgerRevision: wrongChallenge.ledgerRevision,
            workoutCursor: wrongChallenge.workoutCursor,
            computedAt: wrongChallenge.computedAt,
            evidenceStatus: wrongChallenge.evidenceStatus
        )
        #expect(try await store.apply(wrongChallenge, for: .owner) == .conflict)

        try await insertBareWorkoutDebit(
            database: database,
            workoutID: "later-workout",
            startedAt: Date(timeIntervalSince1970: 30_000),
            endedAt: Date(timeIntervalSince1970: 30_600),
            deadlineAt: Date().addingTimeInterval(86_400)
        )
        guard case .duplicate(let afterHighWaterAdvanced) = try await store.apply(first, for: .owner) else {
            Issue.record("Exact terminal retry was revalidated as a pending claim")
            return
        }
        #expect(afterHighWaterAdvanced == applied)
    }

    @Test("Unavailable recovery evidence stays pending before the deadline")
    func unavailableStaysPending() async throws {
        let database = try IronroadDatabase.inMemory()
        let committedAt = Date(timeIntervalSince1970: 100_000)
        try await insertWorkout(
            database: database,
            serverCommittedAt: committedAt
        )
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { committedAt.addingTimeInterval(60) }
        )
        let challenge = try #require(
            try await store.pendingChallenges(limit: 50, for: .owner).challenges.first
        )
        let attestation = RecoveryEnergyXPAttestationPayload(
            workoutID: challenge.workoutID,
            challenge: challenge.challenge,
            preWorkoutBalance: nil,
            energyRulesVersion: 1,
            storeInstanceID: "store-1",
            ledgerRevision: 4,
            workoutCursor: 1,
            computedAt: Date(timeIntervalSince1970: 11_000),
            evidenceStatus: .recoveryUnavailable
        )

        guard case .pending(let outcome) = try await store.apply(attestation, for: .owner) else {
            Issue.record("Unavailable attestation did not remain pending")
            return
        }
        #expect(outcome.status == .pending)
        #expect(outcome.tier == nil)
        #expect(try await store.pendingChallenges(limit: 50, for: .owner).challenges.count == 1)

        let stored = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(
                db,
                sql: """
                    SELECT status, store_instance_id, evidence_status,
                           finalized_at
                    FROM recovery_energy_xp_outcome
                    WHERE workout_id = 'workout-1'
                    """
            )
        }
        #expect(stored?["status"] as String? == "pending")
        #expect(stored?.optional("store_instance_id") as String? == nil)
        #expect(stored?.optional("evidence_status") as String? == nil)
        #expect(stored?.optional("finalized_at") as Double? == nil)

        guard case .applied(let applied) = try await store.apply(
            makeAttestation(challenge: challenge, balance: 100),
            for: .owner
        ) else {
            Issue.record("A later complete attestation did not win")
            return
        }
        #expect(applied.status == .applied)
        #expect(applied.tier == .freshLegs)
    }

    /// The sweep serves everybody, a few at a time, longest overdue first.
    @Test("Outcomes that cannot be finished do not keep the ones behind them waiting")
    func sweepPassesFailures() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteRecoveryEnergyXPStore(database: database)
        for (n, id) in ["broken-1", "broken-2", "good-1", "good-2", "good-3"].enumerated() {
            try await insertWorkout(database: database, workoutID: id, serverCommittedAt: Date(timeIntervalSince1970: 200_000 + Double(n)))
        }
        try await database.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER broken BEFORE UPDATE ON recovery_energy_xp_outcome WHEN OLD.workout_id LIKE 'broken%'
                BEGIN SELECT RAISE(ABORT, 'broken'); END
                """)
        }
        func waiting() async throws -> [String] {
            try await database.writer.read {
                try String.fetchAll($0, sql: "SELECT workout_id FROM recovery_energy_xp_outcome WHERE status = 'pending' ORDER BY workout_id")
            }
        }
        let later = Date(timeIntervalSince1970: 400_000)
        await #expect(throws: (any Error).self) { try await store.finalizeExpired(at: later, limit: 2) }
        #expect(try await waiting() == ["broken-1", "broken-2", "good-3"])
        await #expect(throws: (any Error).self) { try await store.finalizeExpired(at: later, limit: 2) }
        #expect(try await waiting() == ["broken-1", "broken-2"])
    }

    @Test("The timeout boundary is exact and server-owned neutral is idempotent")
    func timeoutBoundary() async throws {
        let database = try IronroadDatabase.inMemory()
        let committedAt = Date(timeIntervalSince1970: 200_000)
        let deadline = committedAt.addingTimeInterval(86_400)
        try await insertWorkout(
            database: database,
            serverCommittedAt: committedAt
        )
        let store = SQLiteRecoveryEnergyXPStore(database: database)

        let early = try await store.finalizeExpired(
            at: deadline.addingTimeInterval(-0.001),
            limit: 100
        )
        #expect(early == .init(finalizedCount: 0, hasMore: false))

        let exact = try await store.finalizeExpired(at: deadline, limit: 100)
        #expect(exact == .init(finalizedCount: 1, hasMore: false))
        #expect(try await store.finalizeExpired(
            at: deadline.addingTimeInterval(60),
            limit: 100
        ) == .init(finalizedCount: 0, hasMore: false))

        let summary = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .recentWorkouts(limit: 10, for: .owner).first
        )
        #expect(summary.recoveryEnergyXP?.status == .neutralUnavailable)
        #expect(summary.recoveryEnergyXP?.tier == nil)
        #expect(summary.recoveryEnergyXP?.multiplier == .init(
            numerator: 1,
            denominator: 1
        ))

        let timeoutFacts = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(
                db,
                sql: """
                    SELECT deadline_at, pre_workout_balance, store_instance_id,
                           workout_cursor, evidence_status, finalized_at
                    FROM recovery_energy_xp_outcome
                    WHERE workout_id = 'workout-1'
                    """
            )
        }
        #expect(timeoutFacts?["deadline_at"] as Double?
            == deadline.timeIntervalSince1970)
        #expect(timeoutFacts?.optional("pre_workout_balance") as Int? == nil)
        #expect(timeoutFacts?.optional("store_instance_id") as String? == nil)
        #expect(timeoutFacts?.optional("workout_cursor") as Int64? == nil)
        #expect(timeoutFacts?["evidence_status"] as String?
            == "recoveryUnavailable")
        #expect(timeoutFacts?["finalized_at"] as Double?
            == deadline.timeIntervalSince1970)
    }

    @Test("A claim at the deadline cannot beat neutral fallback")
    func completeClaimAtDeadlineIsNeutral() async throws {
        let database = try IronroadDatabase.inMemory()
        let committedAt = Date(timeIntervalSince1970: 300_000)
        let deadline = committedAt.addingTimeInterval(86_400)
        try await insertWorkout(
            database: database,
            serverCommittedAt: committedAt
        )
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { deadline }
        )
        let challenge = try #require(
            try await store.pendingChallenges(limit: 50, for: .owner).challenges.first
        )

        guard case .applied(let outcome) = try await store.apply(
            makeAttestation(challenge: challenge, balance: 100),
            for: .owner
        ) else {
            Issue.record("Deadline did not finalize the pending outcome")
            return
        }
        #expect(outcome.status == .neutralUnavailable)
        #expect(outcome.preWorkoutBalance == nil)
        #expect(outcome.tier == nil)

        guard case .duplicate(let retry) = try await store.apply(
            makeAttestation(challenge: challenge, balance: 100),
            for: .owner
        ) else {
            Issue.record("Late claimant did not receive terminal timeout")
            return
        }
        #expect(retry == outcome)
    }

    @Test("Backdated Hevy timestamps do not shorten the server grace window")
    func deadlineUsesServerCommitTime() async throws {
        let database = try IronroadDatabase.inMemory()
        let committedAt = Date(timeIntervalSince1970: 500_000)
        try await insertWorkout(
            database: database,
            serverCommittedAt: committedAt
        )

        let deadline: Double? = try await database.writer.read { db in
            try Double.fetchOne(
                db,
                sql: """
                    SELECT deadline_at
                    FROM recovery_energy_xp_outcome
                    WHERE workout_id = 'workout-1'
                    """
            )
        }
        #expect(deadline == committedAt.timeIntervalSince1970 + 86_400)
        #expect(deadline != end.timeIntervalSince1970 + 86_400)

        let challenge = try #require(
            try await SQLiteRecoveryEnergyXPStore(database: database)
                .pendingChallenges(limit: 50, for: .owner).challenges.first
        )
        #expect(challenge.deadlineAt
            == committedAt.addingTimeInterval(86_400))
    }

    @Test("An invalid server commit clock rolls the complete score back")
    func invalidCommitClockRollsBack() async throws {
        let database = try IronroadDatabase.inMemory()

        await #expect(
            throws: SQLiteStoreValidationError.invalidEnergyXPCommitDate
        ) {
            try await insertWorkout(
                database: database,
                serverCommittedAt: Date(timeIntervalSince1970: .infinity)
            )
        }

        let counts: [Int] = try await database.writer.read { db in
            try [
                "xp_award",
                "xp_event",
                "workout_log",
                "recovery_energy_workout_debit",
                "recovery_energy_xp_outcome"
            ].map { table in
                try Int.fetchOne(
                    db,
                    sql: "SELECT COUNT(*) FROM \(table)"
                ) ?? -1
            }
        }
        #expect(counts == [0, 0, 0, 0, 0])
    }

    @Test("A bounded timeout sweep reports and drains remaining pages")
    func timeoutSweepPagination() async throws {
        let database = try IronroadDatabase.inMemory()
        let committedAt = Date(timeIntervalSince1970: 600_000)
        for workoutID in ["workout-1", "workout-2", "workout-3"] {
            try await insertWorkout(
                database: database,
                workoutID: workoutID,
                serverCommittedAt: committedAt
            )
        }
        let store = SQLiteRecoveryEnergyXPStore(database: database)
        let deadline = committedAt.addingTimeInterval(86_400)

        #expect(try await store.finalizeExpired(
            at: deadline,
            limit: 2
        ) == .init(finalizedCount: 2, hasMore: true))
        #expect(try await store.finalizeExpired(
            at: deadline,
            limit: 2
        ) == .init(finalizedCount: 1, hasMore: false))
        #expect(try await store.pendingChallenges(limit: 50, for: .owner).challenges.isEmpty)
    }

    @Test("A complete claim racing timeout produces one immutable terminal winner")
    func testPhoneTimeoutRaceHasOneTerminalOutcome() async throws {
        let database = try IronroadDatabase.inMemory()
        let committedAt = Date(timeIntervalSince1970: 700_000)
        let deadline = committedAt.addingTimeInterval(86_400)
        try await insertWorkout(
            database: database,
            serverCommittedAt: committedAt
        )
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { deadline.addingTimeInterval(-1) }
        )
        let challenge = try #require(
            try await store.pendingChallenges(limit: 50, for: .owner).challenges.first
        )
        let attestation = makeAttestation(challenge: challenge, balance: 100)

        async let claim = store.apply(attestation, for: .owner)
        async let timeout = store.finalizeExpired(at: deadline, limit: 100)
        let (claimResult, timeoutResult) = try await (claim, timeout)

        let terminal = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .recentWorkouts(limit: 10, for: .owner).first?.recoveryEnergyXP
        )
        #expect(terminal.status == .applied
            || terminal.status == .neutralUnavailable)
        #expect(try await store.pendingChallenges(limit: 50, for: .owner).challenges.isEmpty)
        try await database.writer.read { db in
            let terminalEvents = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM game_event WHERE state = 'terminal'"
            )
            let presentations = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM game_event_presentation"
            )
            let receipts = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM event_receipt"
            )
            #expect(terminalEvents == 1)
            #expect(presentations == 1)
            #expect(receipts == 1)
        }

        switch terminal.status {
        case .applied:
            guard case .applied(let claimed) = claimResult else {
                Issue.record("Applied winner was not returned to claimant")
                return
            }
            #expect(claimed == terminal)
            #expect(timeoutResult.finalizedCount == 0)
        case .neutralUnavailable:
            guard case .duplicate(let observedTimeout) = claimResult else {
                Issue.record("Timeout winner was not returned to late claimant")
                return
            }
            #expect(observedTimeout == terminal)
            #expect(timeoutResult.finalizedCount == 1)
        case .pending:
            Issue.record("Race left the outcome pending")
        }
    }

    @Test("A backdated debit arriving after challenge read makes the claim stale")
    func currentHighWaterIsRequired() async throws {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(database: database)
        let store = SQLiteRecoveryEnergyXPStore(database: database)
        let original = try #require(
            try await store.pendingChallenges(limit: 50, for: .owner).challenges.first
        )
        #expect(original.requiredDebitCursor == 1)

        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO xp_award (workout_id, kind, occurred_at)
                    VALUES ('backdated', 'earned', 9000)
                    """
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_log
                        (workout_id, title, started_at, ended_at)
                    VALUES ('backdated', 'Backdated', 8000, 9000)
                    """
            )
            try writeRecoveryEnergyWorkoutDebit(
                RecoveryEnergyWorkoutDebit(
                    workoutID: "backdated",
                    startedAt: Date(timeIntervalSince1970: 8_000),
                    occurredAt: Date(timeIntervalSince1970: 9_000),
                    title: "Backdated",
                    cost: 20,
                    formulaVersion: 1
                ),
                pendingXPDeadlineAt: Date().addingTimeInterval(86_400),
                to: db,
                for: .owner
            )
        }

        #expect(try await store.apply(
            makeAttestation(challenge: original, balance: 100, cursor: 1),
            for: .owner
        ) == .stale)
        #expect(try await store.apply(
            makeAttestation(challenge: original, balance: 100, cursor: 3),
            for: .owner
        ) == .invalid)
        let refreshed = try #require(
            try await store.pendingChallenges(limit: 50, for: .owner).challenges
                .first(where: { $0.workoutID == "workout-1" })
        )
        #expect(refreshed.challenge == original.challenge)
        #expect(refreshed.requiredDebitCursor == 2)
        guard case .applied(let outcome) = try await store.apply(
            makeAttestation(challenge: refreshed, balance: 80, cursor: 2),
            for: .owner
        ) else {
            Issue.record("Fresh high-water attestation did not apply")
            return
        }
        #expect(outcome.tier == .normal)
    }

    @Test("A concurrent new debit and claim have one serial outcome")
    func newDebitAndClaimRaceIsSerializable() async throws {
        let database = try IronroadDatabase.inMemory()
        try await insertWorkout(database: database)
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { Date(timeIntervalSince1970: 20_000) }
        )
        let challenge = try #require(
            try await store.pendingChallenges(limit: 50, for: .owner).challenges.first
        )
        #expect(challenge.requiredDebitCursor == 1)
        let attestation = makeAttestation(
            challenge: challenge,
            balance: 100,
            cursor: 1
        )
        let gate = ConcurrentStartGate(participants: 2)

        async let claimResult = applyAfterGate(
            attestation,
            to: store,
            gate: gate
        )
        async let debitInsert: Void = insertDebitAfterGate(
            database: database,
            gate: gate
        )
        let (result, _) = try await (claimResult, debitInsert)

        let original = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .workout(id: "workout-1", for: .owner)
        )
        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        let chestTotal = try #require(
            totals.first(where: { $0.skill == .chest })
        )
        let ledger = try await SQLiteSkillLedgerStore(database: database)
            .entries(for: .chest, awardLimit: 10, user: .owner)
        let pendingIDs = Set(
            try await store.pendingChallenges(limit: 50, for: .owner).challenges.map(\.workoutID)
        )

        switch result {
        case .applied(let outcome):
            // The claim owned the SQLite writer first. The subsequently
            // inserted debit advances high-water, but cannot revisit the
            // already-terminal projection.
            #expect(outcome.status == .applied)
            #expect(outcome.tier == .freshLegs)
            #expect(outcome.awardedXP == 132)
            #expect(original.recoveryEnergyXP == outcome)
            #expect(original.totalXP == 132)
            #expect(chestTotal.earned == 132)
            #expect(ledger.entries.map(\.xp) == [132])
            #expect(pendingIDs == ["racing-debit"])
            guard case .duplicate(let retry) = try await store.apply(attestation, for: .owner) else {
                Issue.record("A later debit reopened a terminal claim")
                return
            }
            #expect(retry == outcome)

        case .stale:
            // The new debit owned the writer first. The old cursor cannot
            // partially expose XP: its original challenge remains pending.
            #expect(original.recoveryEnergyXP?.status == .pending)
            #expect(original.totalXP == 120)
            #expect(chestTotal.earned == 0)
            #expect(ledger.entries.isEmpty)
            #expect(pendingIDs == ["workout-1", "racing-debit"])

        case .duplicate, .pending, .conflict, .invalid, .notFound:
            Issue.record("Race produced a non-serial result: \(result)")
        }
    }

    private func makeAttestation(
        challenge: RecoveryEnergyXPChallengePayload,
        balance: Int,
        cursor: Int64 = 1
    ) -> RecoveryEnergyXPAttestationPayload {
        RecoveryEnergyXPAttestationPayload(
            workoutID: challenge.workoutID,
            challenge: challenge.challenge,
            preWorkoutBalance: balance,
            energyRulesVersion: 1,
            storeInstanceID: "store-1",
            ledgerRevision: 4,
            workoutCursor: cursor,
            computedAt: Date(timeIntervalSince1970: 11_000),
            evidenceStatus: .complete
        )
    }

    private func copyAttestation(
        _ source: RecoveryEnergyXPAttestationPayload,
        formulaVersion: Int? = nil,
        evidenceVersion: Int? = nil
    ) -> RecoveryEnergyXPAttestationPayload {
        RecoveryEnergyXPAttestationPayload(
            schemaVersion: source.schemaVersion,
            formulaVersion: formulaVersion ?? source.formulaVersion,
            evidenceVersion: evidenceVersion ?? source.evidenceVersion,
            workoutID: source.workoutID,
            challenge: source.challenge,
            preWorkoutBalance: source.preWorkoutBalance,
            energyRulesVersion: source.energyRulesVersion,
            storeInstanceID: source.storeInstanceID,
            ledgerRevision: source.ledgerRevision,
            workoutCursor: source.workoutCursor,
            computedAt: source.computedAt,
            evidenceStatus: source.evidenceStatus
        )
    }

    private func assertAttributions(
        _ values: [WorkoutXPAttributionPayload],
        expected: [Skill: Double]
    ) {
        let actual = Dictionary(uniqueKeysWithValues: values.map {
            ($0.skill, $0.xp)
        })
        #expect(actual.count == expected.count)
        for (skill, xp) in expected {
            #expect(isClose(actual[skill.rawValue], xp))
        }
    }

    private func isClose(
        _ actual: Double?,
        _ expected: Double,
        tolerance: Double = 1e-9
    ) -> Bool {
        guard let actual else { return false }
        return abs(actual - expected) <= tolerance
    }

    private func expectedLevel(for xp: Double) -> Int {
        LevelCurve.level(forXP: Int(xp.rounded(.down)))
    }

    private func insertProjectionWorkout(
        database: IronroadDatabase
    ) async throws {
        func set(
            index: Int,
            chestXP: Double,
            backXP: Double
        ) -> WorkoutSetPayload {
            WorkoutSetPayload(
                index: index,
                type: "normal",
                weightKilograms: 100,
                repetitions: 5,
                distanceMetres: nil,
                durationSeconds: nil,
                rpe: 8,
                attributions: [
                    .init(skill: .chest, xp: chestXP),
                    .init(skill: .back, xp: backXP),
                    .init(skill: .shoulders, xp: 0)
                ],
                isScored: true,
                message: nil
            )
        }

        let detail = WorkoutDetailPayload(
            id: "projection-workout",
            title: "Projection Workout",
            startedAt: start,
            endedAt: end,
            attributions: [
                .init(skill: .chest, xp: 1_000.5),
                .init(skill: .back, xp: 320.75),
                .init(skill: .shoulders, xp: 0)
            ],
            exercises: [
                WorkoutExercisePayload(
                    index: 0,
                    title: "Compound",
                    templateID: "compound",
                    sets: [
                        set(index: 0, chestXP: 600.25, backXP: 200.5),
                        set(index: 1, chestXP: 200.25, backXP: 0)
                    ]
                ),
                WorkoutExercisePayload(
                    index: 1,
                    title: "Accessory",
                    templateID: "accessory",
                    sets: [
                        set(index: 0, chestXP: 200, backXP: 120.25)
                    ]
                )
            ],
            detailsAvailable: true,
            detailMessage: nil,
            recoveryEnergyDebit: RecoveryEnergyWorkoutDebit(
                workoutID: "projection-workout",
                startedAt: start,
                occurredAt: end,
                title: "Projection Workout",
                cost: 10,
                formulaVersion: 1
            )
        )
        try await insertLegacyPendingEnergyFixture(database: database, workout: detail,
            xpBySkill: [.chest: 1_000.5, .back: 320.75, .shoulders: 0],
            committedAt: Date(timeIntervalSince1970: 15_000),
            rollingBests: ["compound": .init(peak: 777.25, referenceValue: 765.5, lastObservation: end)])
    }

    private func applyAfterGate(
        _ attestation: RecoveryEnergyXPAttestationPayload,
        to store: SQLiteRecoveryEnergyXPStore,
        gate: ConcurrentStartGate
    ) async throws -> WorkoutEnergyXPApplyResult {
        await gate.wait()
        return try await store.apply(attestation, for: .owner)
    }

    private func insertDebitAfterGate(
        database: IronroadDatabase,
        gate: ConcurrentStartGate
    ) async throws {
        await gate.wait()
        try await insertBareWorkoutDebit(
            database: database,
            workoutID: "racing-debit",
            startedAt: Date(timeIntervalSince1970: 30_000),
            endedAt: Date(timeIntervalSince1970: 30_600),
            deadlineAt: Date(timeIntervalSince1970: 100_000)
        )
    }

    private func insertWorkout(
        database: IronroadDatabase,
        workoutID: String = "workout-1",
        serverCommittedAt: Date? = nil
    ) async throws {
        let set = WorkoutSetPayload(
            index: 0,
            type: "normal",
            weightKilograms: 100,
            repetitions: 5,
            distanceMetres: nil,
            durationSeconds: nil,
            rpe: 8,
            attributions: [.init(skill: .chest, xp: 120)],
            isScored: true,
            message: nil
        )
        let detail = WorkoutDetailPayload(
            id: workoutID,
            title: "Push Day",
            startedAt: start,
            endedAt: end,
            attributions: [.init(skill: .chest, xp: 120)],
            exercises: [WorkoutExercisePayload(
                index: 0,
                title: "Bench Press",
                templateID: "bench",
                sets: [set]
            )],
            detailsAvailable: true,
            detailMessage: nil,
            recoveryEnergyDebit: RecoveryEnergyWorkoutDebit(
                workoutID: workoutID,
                startedAt: start,
                occurredAt: end,
                title: "Push Day",
                cost: 10,
                formulaVersion: 1
            )
        )
        let commitInstant = serverCommittedAt ?? Date()
        try await insertLegacyPendingEnergyFixture(database: database, workout: detail,
            xpBySkill: [.chest: 120], committedAt: commitInstant,
            eventID: "evt_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased())
    }

    private func insertBareWorkoutDebit(
        database: IronroadDatabase,
        workoutID: String,
        startedAt: Date,
        endedAt: Date,
        deadlineAt: Date
    ) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO xp_award (workout_id, kind, occurred_at)
                    VALUES (?, 'earned', ?)
                    """,
                arguments: [workoutID, endedAt.timeIntervalSince1970]
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_log
                        (workout_id, title, started_at, ended_at)
                    VALUES (?, 'Later', ?, ?)
                    """,
                arguments: [
                    workoutID,
                    startedAt.timeIntervalSince1970,
                    endedAt.timeIntervalSince1970
                ]
            )
            try writeRecoveryEnergyWorkoutDebit(
                RecoveryEnergyWorkoutDebit(
                    workoutID: workoutID,
                    startedAt: startedAt,
                    occurredAt: endedAt,
                    title: "Later",
                    cost: 20,
                    formulaVersion: 1
                ),
                pendingXPDeadlineAt: deadlineAt,
                to: db,
                for: .owner
            )
        }
    }
}

private actor ConcurrentStartGate {
    private let participants: Int
    private var arrivals = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(participants: Int) {
        precondition(participants > 0)
        self.participants = participants
    }

    func wait() async {
        arrivals += 1
        if arrivals == participants {
            let waiting = waiters
            waiters.removeAll()
            for continuation in waiting {
                continuation.resume()
            }
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }
}
