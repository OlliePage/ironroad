import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("SQLite workout outcome finalizer")
struct SQLiteWorkoutOutcomeFinalizerTests {
    private let start = Date(timeIntervalSince1970: 10_000)
    private let end = Date(timeIntervalSince1970: 10_600)
    private let committedAt = Date(timeIntervalSince1970: 20_000)

    @Test("Receipt uses decayed totals and stored muscle memory without changing Energy trace XP", arguments: [50, 20, 100])
    func outcomeIncludesStoredMuscleMemory(balance: Int) async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        try await xpStore.append(workoutID: "peak", xpBySkill: [.chest: 1_000],
            kind: .earned, occurredAt: start.addingTimeInterval(-100), for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
                VALUES ('owner', 'chest', '1970-01-01', 500, 9950)
                """)
        }
        // A different account's much larger total must not enter either snapshot.
        let other = try UserID("other-person")
        try await xpStore.append(workoutID: "other-peak", xpBySkill: [.chest: 20_000],
            kind: .earned, occurredAt: start, for: other)
        let before = try await xpStore.totals(for: .owner)
        let eventID = "evt_11111111111111111111111111111111"
        let chestXP = 340.09717950828417
        let tricepsXP = 112.23206923773378
        try await score(database: database, workoutID: "return", eventID: eventID,
            xpBySkill: [.chest: chestXP, .triceps: tricepsXP])
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { committedAt })
        let pending = try await challenge(workoutID: "return", store: store)
        guard case .applied(let energy) = try await store.apply(
            attestation(challenge: pending, balance: balance), for: .owner
        ) else { Issue.record("Evidence was not applied"); return }
        let after = try await xpStore.totals(for: .owner)
        let outcome = try await database.writer.read { db in
            try #require(try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db))
        }
        let rational = energy.multiplier.value
        #expect(abs(energy.baseXP - (chestXP + tricepsXP)) < 1e-8)
        #expect(abs(energy.awardedXP - (chestXP + tricepsXP) * rational) < 1e-8)
        #expect(abs(outcome.totalXP - (chestXP + tricepsXP + 234.5) * rational) < 1e-8)
        for award in outcome.skillAwards {
            let previous = try #require(before.first { $0.skill == award.skill })
            let current = try #require(after.first { $0.skill == award.skill })
            #expect(abs(award.totalXPBefore - previous.total) < 1e-8)
            #expect(abs(award.totalXPAfter - current.total) < 1e-8)
            #expect(award.levelBefore == previous.level)
            #expect(award.levelAfter == current.level)
        }
        // Only chest carries decayed history (the setup above appends and
        // partially decays chest XP alone), so it alone earns the 234.5
        // muscle-memory bonus; the stored amount must be scaled by this
        // balance's Energy multiplier, not the raw bonus, and triceps must
        // carry none. Without this, storing the raw `bonusXP` instead of
        // `terminalEnergy.multiplier.applying(to: bonusXP)` would still pass
        // every other assertion here.
        let chest = try #require(outcome.skillAwards.first { $0.skill == .chest })
        let triceps = try #require(outcome.skillAwards.first { $0.skill == .triceps })
        #expect(abs(chest.muscleMemoryBonusXP - 234.5 * rational) < 1e-8)
        #expect(triceps.muscleMemoryBonusXP == 0)
        #expect(outcome.totalLevelBefore == before.reduce(0) { $0 + $1.level })
        #expect(outcome.totalLevelAfter == after.reduce(0) { $0 + $1.level })
        if balance == 50 {
            #expect(outcome.presentation.title == "1 level gained, 4 won back")
            #expect(chest.bestLevelBefore == 9 && triceps.bestLevelBefore == 1)
            let words = try await database.writer.read { db in
                try String.fetchAll(db, sql: "SELECT skill || ': ' || json_extract(presentation_json, '$.title') FROM workout_level_up_notice ORDER BY skill")
            }
            // Triceps was never at 2 before. Power was, before Chest faded.
            #expect(words == ["chest: Back to level 9", "fitness: Back to level 2", "triceps: Congratulations!"])
            #expect(outcome.progression?.bests == [.skill(.chest): 9, .skill(.triceps): 1, .fitness: 2])
            #expect(outcome.presentation.body == "Chest 5 → 9 · Triceps 1 → 2 · 687 XP earned.")
        }
        let history = try #require(try await SQLiteWorkoutHistoryStore(database: database)
            .workout(id: "return", for: .owner))
        #expect(abs(history.totalXP - energy.awardedXP) < 1e-8)
    }

    @Test("A level never stood at is new, though the skill's XP would have reached it had none faded")
    func newLevelAfterFading() async throws {
        let database = try IronroadDatabase.inMemory()
        let records = SQLiteSkillXPStore(database: database)
        // Chest stood at 9, faded to 5, and a lamp brought it to 7. All its XP comes to 1,200, which is 10.
        try await records.append(workoutID: "peak", xpBySkill: [.chest: 1_000], kind: .earned,
            occurredAt: start.addingTimeInterval(-100), for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
                VALUES ('owner', 'chest', '1970-01-01', 500, 9950)
                """)
        }
        try await records.append(workoutID: "lamp", xpBySkill: [.chest: 200], kind: .granted,
            occurredAt: start.addingTimeInterval(-20), for: .owner)
        let before = try #require(try await records.totals(for: .owner).first { $0.skill == .chest })
        #expect(before.level == 7 && before.peakLevel == 10)

        let eventID = "evt_11111111111111111111111111111111"
        try await score(database: database, workoutID: "return", eventID: eventID, xpBySkill: [.chest: 340])
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { committedAt })
        _ = try await store.apply(attestation(challenge: try await challenge(workoutID: "return", store: store), balance: 50), for: .owner)
        try await database.writer.read { db in
            let outcome = try #require(try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db))
            let chest = try #require(outcome.skillAwards.first)
            #expect(chest.levelAfter == 10 && chest.bestLevelBefore == 9 && !chest.isRegained)
            // Power did not move, so only Chest's rows were read.
            #expect(outcome.progression?.bests == [.skill(.chest): 9])
            #expect(try String.fetchAll(db, sql: "SELECT json_extract(presentation_json, '$.title') FROM workout_level_up_notice") == ["Congratulations!"])
        }
    }

    @Test("A level stood at is no new one, though the skill's own XP never came to it")
    func levelHeldPastTheRulesNumber() async throws {
        let database = try IronroadDatabase.inMemory()
        let records = SQLiteSkillXPStore(database: database)
        func fade(_ xp: Double, on day: String, at moment: Double) async throws {
            try await database.writer.write { db in
                try db.execute(sql: """
                    INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
                    VALUES ('owner', 'chest', ?, ?, ?)
                    """, arguments: [day, xp, moment])
            }
        }
        // Chest stood at 9 and faded. One session on a bonus weekend, with the comeback bonus, a shake and fresh legs,
        // was paid 3.63 times, its double XP too. That reached 17, though the skill's own XP comes to 16. It faded to 16.
        try await records.append(workoutID: "peak", xpBySkill: [.chest: 1_000], kind: .earned,
            occurredAt: start.addingTimeInterval(-100), for: .owner)
        try await fade(900, on: "1970-01-01", at: 9_910)
        try await records.append(workoutID: "comeback", xpBySkill: [.chest: 1_815], kind: .earned,
            occurredAt: start.addingTimeInterval(-80), for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE muscle_memory_event SET xp_bonus = xp_bonus * 3.63 WHERE workout_id = 'comeback'")
        }
        let highest = try #require(try await records.totals(for: .owner).first { $0.skill == .chest })
        #expect(highest.level == 17 && highest.peakLevel == 16)
        try await fade(500, on: "1970-01-02", at: 9_930)
        let before = try #require(try await records.totals(for: .owner).first { $0.skill == .chest })
        #expect(before.level == 16 && before.peakLevel == 16)

        let eventID = "evt_11111111111111111111111111111111"
        try await score(database: database, workoutID: "return", eventID: eventID, xpBySkill: [.chest: 340])
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { committedAt })
        _ = try await store.apply(attestation(challenge: try await challenge(workoutID: "return", store: store), balance: 50), for: .owner)
        try await database.writer.read { db in
            let outcome = try #require(try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db))
            let chest = try #require(outcome.skillAwards.first)
            #expect(chest.levelBefore == 16 && chest.levelAfter == 17)
            #expect(chest.bestLevelBefore == 17 && chest.isRegained)
        }
    }

    @Test("A grant sharing the workout ID remains in before totals")
    func outcomeRetainsGrantedXP() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(workoutID: "same-id",
            xpBySkill: [.chest: 1_000], kind: .granted, occurredAt: start, for: .owner)
        let eventID = "evt_11111111111111111111111111111111"
        try await score(database: database, workoutID: "same-id", eventID: eventID,
            xpBySkill: [.chest: 120])
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { committedAt })
        let pending = try await challenge(workoutID: "same-id", store: store)
        _ = try await store.apply(attestation(challenge: pending, balance: 50), for: .owner)
        try await database.writer.read { db in
            let result = try #require(try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db))
            #expect(result.skillAwards.first?.totalXPBefore == 1_000)
            #expect(result.skillAwards.first?.totalXPAfter == 1_120)
        }
    }

    @Test("Reversed terminalisation preserves both independently stored muscle-memory bonuses")
    func reversedTerminalisationPreservesStoredBonuses() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        try await xpStore.append(workoutID: "peak", xpBySkill: [.chest: 1_000],
            kind: .earned, occurredAt: start.addingTimeInterval(-100), for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
                VALUES ('owner', 'chest', '1970-01-01', 500, 9000)
                """)
        }
        let firstID = "evt_11111111111111111111111111111111"
        let secondID = "evt_22222222222222222222222222222222"
        try await score(database: database, workoutID: "first", eventID: firstID, xpBySkill: [.chest: 400])
        try await score(database: database, workoutID: "second", eventID: secondID, xpBySkill: [.chest: 400])
        let bonusBefore = try await database.writer.read { db in
            try Double.fetchAll(db, sql: "SELECT xp_bonus FROM muscle_memory_event ORDER BY workout_id")
        }
        #expect(bonusBefore == [234.5, 234.5])
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { committedAt })
        for id in ["second", "first"] {
            let pending = try await challenge(workoutID: id, store: store)
            _ = try await store.apply(attestation(challenge: pending, balance: 50), for: .owner)
        }
        try await database.writer.read { db in
            let first = try #require(try readStoredWorkoutOutcome(eventID: firstID, for: .owner, from: db)).skillAwards[0]
            let second = try #require(try readStoredWorkoutOutcome(eventID: secondID, for: .owner, from: db)).skillAwards[0]
            #expect(second.totalXPBefore == 500)
            #expect(second.xpAwarded == 634.5)
            #expect(second.totalXPAfter == 1134.5)
            #expect(first.totalXPBefore == second.totalXPAfter)
            #expect(first.xpAwarded == 634.5)
            #expect(first.totalXPAfter == 1769)
            let bonusAfter = try Double.fetchAll(db, sql: "SELECT xp_bonus FROM muscle_memory_event ORDER BY workout_id")
            #expect(bonusAfter == bonusBefore)
        }
    }

    @Test("Inconsistent clamped progression rolls terminalisation back")
    func inconsistentProgressionRollsBack() async throws {
        let database = try IronroadDatabase.inMemory()
        let eventID = "evt_11111111111111111111111111111111"
        try await score(database: database, workoutID: "inconsistent", eventID: eventID,
            xpBySkill: [.chest: 120])
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
                VALUES ('owner', 'chest', '1970-01-01', 1000, 9000)
                """)
        }
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { committedAt })
        let pending = try await challenge(workoutID: "inconsistent", store: store)
        await #expect(throws: SQLiteWorkoutOutcomeFinalizerError.invalidProgression(workoutID: "inconsistent")) {
            try await store.apply(attestation(challenge: pending, balance: 50), for: .owner)
        }
        #expect(try await store.pendingChallenges(limit: 50, for: .owner).challenges.count == 1)
        try await database.writer.read { db in
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM event_receipt")
            #expect(count == 0)
        }
    }

    @Test("Nonfinite decay on an unawarded skill cannot be hidden by clamped totals", arguments: [false, true])
    func nonfiniteUnawardedSkillRollsBack(useTimeout: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        try await score(database: database, workoutID: "valid-chest",
            eventID: "evt_11111111111111111111111111111111", xpBySkill: [.chest: 120])
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at)
                VALUES ('owner', 'prayer', '1970-01-01', ?, 9000)
                """, arguments: [Double.infinity])
        }
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { committedAt })
        let pending = try await challenge(workoutID: "valid-chest", store: store)
        let deadline = try #require(pending.deadlineAt)
        await #expect(throws: SQLiteWorkoutOutcomeFinalizerError.invalidProgression(workoutID: "valid-chest")) {
            if useTimeout {
                _ = try await store.finalizeExpired(at: deadline, limit: 50)
            } else {
                _ = try await store.apply(attestation(challenge: pending, balance: 50), for: .owner)
            }
        }
        #expect(try await store.pendingChallenges(limit: 50, for: .owner).challenges.count == 1)
        try await database.writer.read { db in
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM event_receipt")
            #expect(count == 0)
        }
    }

    @Test("Complete evidence atomically writes Energy, outcome, copy, receipt, and delivery")
    func testCompleteEvidenceAtomicallyFinalizesEnergyOutcomePresentationReceiptAndDeliveries() async throws {
        let database = try IronroadDatabase.inMemory()
        let eventID = "evt_11111111111111111111111111111111"
        try await score(
            database: database,
            workoutID: "complete-workout",
            eventID: eventID,
            xpBySkill: [.chest: 120]
        )
        try await insertRegistration(database: database)
        let apnsID = UUID(uuidString: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")!
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { committedAt.addingTimeInterval(60) },
            deliveryCreationEnabled: true,
            deliveryIDGenerator: { "delivery-complete" },
            apnsIDGenerator: { apnsID },
            terminalOutcomeFailpoint: .none
        )
        let challenge = try await challenge(
            workoutID: "complete-workout",
            store: store
        )

        guard case .applied(let energy) = try await store.apply(
            attestation(challenge: challenge, balance: 100),
            for: .owner
        ) else {
            Issue.record("Complete evidence did not win")
            return
        }
        #expect(energy.status == .applied)
        #expect(energy.awardedXP == 132)

        try await database.writer.read { db in
            let outcome = try #require(
                try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db)
            )
            #expect(outcome.energyXP.status == .applied)
            #expect(outcome.energyXP.tier == .freshLegs)
            #expect(outcome.totalXP == 132)
            #expect(outcome.skillAwards.map(\.skill) == [.chest])
            #expect(outcome.skillAwards.first?.xpAwarded == 132)
            #expect(outcome.presentation.contentVersion == 3)
            #expect(outcome.presentation.category == .levelUp)
            #expect(outcome.seenAt == nil)
            #expect(outcome.reward == nil)

            let counts = try [
                "game_event_skill_award", "game_event_presentation",
                "event_receipt", "push_delivery", "workout_level_up_notice", "level_up_push_delivery"
            ].map { table in
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") ?? -1
            }
            #expect(counts == [1, 1, 1, 0, 1, 1])
            let delivery = try #require(
                try Row.fetchOne(db, sql: "SELECT * FROM level_up_push_delivery")
            )
            #expect(delivery["delivery_id"] as String == "delivery-complete")
            #expect(delivery["event_id"] as String == eventID)
            #expect(delivery["registration_revision"] as Int == 1)
            #expect(delivery["apns_id"] as String == apnsID.uuidString.lowercased())
            #expect(delivery["notification_id"] as String == eventID + ".level.chest")
            #expect(delivery["collapse_id"] as String == eventID + ".level.chest")
            #expect(delivery["state"] as String == "pending")
            #expect(delivery["attempts"] as Int == 0)
            #expect(delivery["expires_at"] as Double
                == committedAt.addingTimeInterval(60 + 86_400).timeIntervalSince1970)
        }
    }

    @Test("Terminalisation order excludes every still-pending workout from before totals")
    func testTerminalisationOrderExcludesPendingWorkoutsFromBeforeTotals() async throws {
        let database = try IronroadDatabase.inMemory()
        let firstEventID = "evt_22222222222222222222222222222222"
        let secondEventID = "evt_33333333333333333333333333333333"
        try await score(
            database: database,
            workoutID: "finished-first",
            eventID: firstEventID,
            xpBySkill: [.chest: 100]
        )
        try await score(
            database: database,
            workoutID: "finished-second",
            eventID: secondEventID,
            xpBySkill: [.chest: 100]
        )
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { committedAt.addingTimeInterval(60) }
        )
        let firstChallenge = try await challenge(
            workoutID: "finished-first",
            store: store
        )
        let secondChallenge = try await challenge(
            workoutID: "finished-second",
            store: store
        )

        guard case .applied = try await store.apply(
            attestation(challenge: secondChallenge, balance: 50),
            for: .owner
        ), case .applied = try await store.apply(
            attestation(challenge: firstChallenge, balance: 100),
            for: .owner
        ) else {
            Issue.record("Both Energy claims should apply")
            return
        }

        try await database.writer.read { db in
            let second = try #require(
                try readStoredWorkoutOutcome(eventID: secondEventID, for: .owner, from: db)
            )
            let first = try #require(
                try readStoredWorkoutOutcome(eventID: firstEventID, for: .owner, from: db)
            )
            let secondAward = try #require(second.skillAwards.first)
            let firstAward = try #require(first.skillAwards.first)
            #expect(secondAward.totalXPBefore == 0)
            #expect(secondAward.totalXPAfter == 100)
            #expect(second.totalLevelBefore == Skill.allCases.count)
            #expect(second.totalLevelAfter
                == Skill.allCases.count - 1 + LevelCurve.level(forXP: 100))
            #expect(firstAward.totalXPBefore == 100)
            #expect(firstAward.totalXPAfter == 210)
            #expect(first.totalLevelBefore == second.totalLevelAfter)
            #expect(first.totalLevelAfter
                == Skill.allCases.count - 1 + LevelCurve.level(forXP: 210))
        }
    }

    @Test("The bench outcome uses its stored Energy rational for awards, levels, and copy")
    func testBenchOutcomeUsesStoredEnergyRationalForAwardsLevelsAndCopy() async throws {
        let cases: [(Int, RecoveryEnergyXPMultiplier, Double, Int)] = [
            (100, .init(numerator: 11, denominator: 10), 497.5621736206198, 498),
            (50, .init(numerator: 1, denominator: 1), 452.3292487460179, 452),
            (20, .init(numerator: 3, denominator: 4), 339.2469365595134, 339),
            (5, .init(numerator: 1, denominator: 4), 113.08231218650448, 113)
        ]

        for (index, testCase) in cases.enumerated() {
            let database = try IronroadDatabase.inMemory()
            let eventID = "evt_" + String(repeating: String(index + 4), count: 32)
            let workoutID = "bench-\(index)"
            try await score(
                database: database,
                workoutID: workoutID,
                eventID: eventID,
                xpBySkill: [
                    .chest: 340.09717950828417,
                    .triceps: 112.23206923773378
                ]
            )
            let store = SQLiteRecoveryEnergyXPStore(
                database: database,
                now: { committedAt.addingTimeInterval(60) }
            )
            let pending = try await challenge(workoutID: workoutID, store: store)
            guard case .applied = try await store.apply(
                attestation(challenge: pending, balance: testCase.0),
                for: .owner
            ) else {
                Issue.record("Bench Energy did not apply for case \(index)")
                continue
            }
            try await database.writer.read { db in
                let outcome = try #require(
                    try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db)
                )
                #expect(outcome.energyXP.multiplier == testCase.1)
                #expect(isClose(outcome.totalXP, testCase.2))
                #expect(outcome.presentation.body.contains("\(testCase.3) XP earned"))
                #expect(outcome.totalLevelBefore == Skill.allCases.count)
                #expect(outcome.totalLevelAfter == Skill.allCases.count
                    + outcome.skillAwards.reduce(0) {
                        $0 + $1.levelAfter - $1.levelBefore
                    })
                #expect(outcome.reward == nil)
                if index == 0 {
                    #expect(outcome.presentation.title == "4 levels gained!")
                    #expect(outcome.presentation.body
                        == "Chest 1 → 4 · Triceps 1 → 2 · 498 XP earned.")
                }
            }
        }
    }

    @Test("Every terminal writer failpoint rolls Energy and public event state back together")
    func testTerminalWriterFailpointsRollBackEnergyAndOutcomeTogether() async throws {
        for (index, failpoint) in SQLiteTerminalOutcomeFailpoint.allCases
            .filter({ $0 != .none }).enumerated() {
            let path = NSTemporaryDirectory()
                + "terminal-failpoint-\(index)-\(UUID().uuidString).sqlite"
            defer { try? FileManager.default.removeItem(atPath: path) }
            let database = try IronroadDatabase(path: path)
            let eventID = "evt_" + String(repeating: "a", count: 31)
                + String(index + 1)
            let workoutID = "failpoint-\(index)"
            try await score(
                database: database,
                workoutID: workoutID,
                eventID: eventID,
                xpBySkill: [.chest: 120]
            )
            try await insertRegistration(database: database)
            let reader = SQLiteRecoveryEnergyXPStore(database: database)
            let pending = try await challenge(workoutID: workoutID, store: reader)
            let failing = SQLiteRecoveryEnergyXPStore(
                database: database,
                now: { committedAt.addingTimeInterval(60) },
                deliveryCreationEnabled: true,
                deliveryIDGenerator: { "delivery-failpoint-\(index)" },
                apnsIDGenerator: {
                    UUID(uuidString: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")!
                },
                terminalOutcomeFailpoint: failpoint
            )

            await #expect(throws: (any Error).self) {
                try await failing.apply(
                    attestation(challenge: pending, balance: 100),
                    for: .owner
                )
            }

            let reopened = try IronroadDatabase(path: path)
            try await assertPendingAndPrivate(
                database: reopened,
                workoutID: workoutID,
                eventID: eventID
            )

            let retry = SQLiteRecoveryEnergyXPStore(
                database: reopened,
                now: { committedAt.addingTimeInterval(60) },
                deliveryCreationEnabled: true,
                deliveryIDGenerator: { "delivery-retry-\(index)" },
                apnsIDGenerator: {
                    UUID(uuidString: "cccccccc-cccc-cccc-cccc-cccccccccccc")!
                },
                terminalOutcomeFailpoint: .none
            )
            guard case .applied = try await retry.apply(
                attestation(challenge: pending, balance: 100),
                for: .owner
            ) else {
                Issue.record("Failpoint \(failpoint) was not retryable")
                continue
            }
            try await reopened.writer.read { db in
                let state = try String.fetchOne(
                    db,
                    sql: "SELECT state FROM game_event WHERE event_id = ?",
                    arguments: [eventID]
                )
                let presentationCount = try Int.fetchOne(
                    db,
                    sql: "SELECT COUNT(*) FROM game_event_presentation WHERE event_id = ?",
                    arguments: [eventID]
                )
                let receiptCount = try Int.fetchOne(
                    db,
                    sql: "SELECT COUNT(*) FROM event_receipt WHERE event_id = ?",
                    arguments: [eventID]
                )
                let deliveryCount = try Int.fetchOne(
                    db,
                    sql: "SELECT COUNT(*) FROM level_up_push_delivery WHERE event_id = ?",
                    arguments: [eventID]
                )
                #expect(state == "terminal")
                #expect(presentationCount == 1)
                #expect(receiptCount == 1)
                #expect(deliveryCount == 1)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM push_delivery WHERE event_id = ?", arguments: [eventID]) == 0)
            }
        }
    }

    @Test("A failed timeout restarts through the same neutral terminal writer")
    func testTimeoutFinalizesSameOutcomeShapeAndRestartsAfterFailure() async throws {
        let path = NSTemporaryDirectory() + "terminal-timeout-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let database = try IronroadDatabase(path: path)
        let eventID = "evt_dddddddddddddddddddddddddddddddd"
        let workoutID = "timeout-workout"
        try await score(
            database: database,
            workoutID: workoutID,
            eventID: eventID,
            xpBySkill: [.chest: 120]
        )
        try await insertRegistration(database: database)
        let deadline = committedAt.addingTimeInterval(86_400)
        let failing = SQLiteRecoveryEnergyXPStore(
            database: database,
            deliveryCreationEnabled: true,
            deliveryIDGenerator: { "delivery-timeout-fail" },
            apnsIDGenerator: UUID.init,
            terminalOutcomeFailpoint: .afterPresentation
        )

        await #expect(throws: (any Error).self) {
            try await failing.finalizeExpired(at: deadline, limit: 20)
        }
        let reopened = try IronroadDatabase(path: path)
        try await assertPendingAndPrivate(
            database: reopened,
            workoutID: workoutID,
            eventID: eventID
        )

        let retry = SQLiteRecoveryEnergyXPStore(
            database: reopened,
            deliveryCreationEnabled: true,
            deliveryIDGenerator: { "delivery-timeout-retry" },
            apnsIDGenerator: {
                UUID(uuidString: "dddddddd-dddd-dddd-dddd-dddddddddddd")!
            },
            terminalOutcomeFailpoint: .none
        )
        #expect(try await retry.finalizeExpired(at: deadline, limit: 20)
            == .init(finalizedCount: 1, hasMore: false))
        try await reopened.writer.read { db in
            let outcome = try #require(
                try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db)
            )
            #expect(outcome.energyXP.status == .neutralUnavailable)
            #expect(outcome.energyXP.tier == nil)
            #expect(outcome.energyXP.multiplier == .init(numerator: 1, denominator: 1))
            #expect(outcome.totalXP == 120)
            #expect(outcome.seenAt == nil)
            #expect(outcome.reward == nil)
            let deliveryCount = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM level_up_push_delivery WHERE event_id = ?",
                arguments: [eventID]
            )
            #expect(deliveryCount == 1)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM push_delivery WHERE event_id = ?", arguments: [eventID]) == 0)
        }
    }

    @Test("A claim at the exact deadline produces a neutral public outcome")
    func testClaimAtDeadlineUsesNeutralOutcomeAndSharedTerminalWriter() async throws {
        let database = try IronroadDatabase.inMemory()
        let eventID = "evt_eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
        let workoutID = "deadline-workout"
        try await score(
            database: database,
            workoutID: workoutID,
            eventID: eventID,
            xpBySkill: [.chest: 120]
        )
        let deadline = committedAt.addingTimeInterval(86_400)
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { deadline }
        )
        let pending = try await challenge(workoutID: workoutID, store: store)
        guard case .applied(let energy) = try await store.apply(
            attestation(challenge: pending, balance: 100),
            for: .owner
        ) else {
            Issue.record("Exact deadline did not close Energy")
            return
        }
        #expect(energy.status == .neutralUnavailable)
        try await database.writer.read { db in
            let outcome = try #require(
                try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db)
            )
            #expect(outcome.energyXP.status == .neutralUnavailable)
            #expect(outcome.totalXP == 120)
            #expect(try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM game_event_presentation WHERE event_id = ?",
                arguments: [eventID]
            ) == 1)
            #expect(try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM event_receipt WHERE event_id = ?",
                arguments: [eventID]
            ) == 1)
        }
    }

    @Test("Eligibility marker without a shell is corruption and rolls Energy back")
    func testMarkedEnergyWithoutEventShellRollsBackAsCorruption() async throws {
        let database = try IronroadDatabase.inMemory()
        let eventID = "evt_ffffffffffffffffffffffffffffffff"
        let workoutID = "missing-shell"
        try await score(
            database: database,
            workoutID: workoutID,
            eventID: eventID,
            xpBySkill: [.chest: 120]
        )
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM game_event WHERE event_id = ?", arguments: [eventID])
        }
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { committedAt.addingTimeInterval(60) }
        )
        let pending = try await challenge(workoutID: workoutID, store: store)
        await #expect(throws: SQLiteWorkoutOutcomeFinalizerError.corruptEligibility(
            workoutID: workoutID
        )) {
            try await store.apply(attestation(challenge: pending, balance: 100), for: .owner)
        }
        let status = try await database.writer.read { db in
            try String.fetchOne(
                db,
                sql: "SELECT status FROM recovery_energy_xp_outcome WHERE workout_id = ?",
                arguments: [workoutID]
            )
        }
        #expect(status == "pending")
    }

    @Test("A shell beside unmarked Energy is corruption and rolls Energy back")
    func testUnmarkedEnergyWithEventShellRollsBackAsCorruption() async throws {
        let database = try IronroadDatabase.inMemory()
        let eventID = "evt_99999999999999999999999999999999"
        let workoutID = "missing-marker"
        try await score(
            database: database,
            workoutID: workoutID,
            eventID: eventID,
            xpBySkill: [.chest: 120]
        )
        try await database.writer.write { db in
            try db.execute(
                sql: "UPDATE recovery_energy_xp_outcome SET event_schema_version = NULL WHERE workout_id = ?",
                arguments: [workoutID]
            )
        }
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { committedAt.addingTimeInterval(60) }
        )
        let pending = try await challenge(workoutID: workoutID, store: store)
        await #expect(throws: SQLiteWorkoutOutcomeFinalizerError.corruptEligibility(
            workoutID: workoutID
        )) {
            try await store.apply(attestation(challenge: pending, balance: 100), for: .owner)
        }
        try await assertPendingAndPrivate(
            database: database,
            workoutID: workoutID,
            eventID: eventID
        )
    }

    @Test("Rejected Energy claims cannot mutate a pending event shell")
    func testRejectedEnergyClaimsCannotMutateEventShellOrTerminalOutcome() async throws {
        let database = try IronroadDatabase.inMemory()
        let eventID = "evt_88888888888888888888888888888888"
        let workoutID = "rejected-claim"
        try await score(
            database: database,
            workoutID: workoutID,
            eventID: eventID,
            xpBySkill: [.chest: 120]
        )
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { committedAt.addingTimeInterval(60) }
        )
        let pending = try await challenge(workoutID: workoutID, store: store)
        let wrong = RecoveryEnergyXPAttestationPayload(
            formulaVersion: pending.formulaVersion,
            evidenceVersion: pending.evidenceVersion,
            workoutID: workoutID,
            challenge: "wrong-challenge",
            preWorkoutBalance: 100,
            energyRulesVersion: pending.energyRulesVersion,
            storeInstanceID: "outcome-tests",
            ledgerRevision: 1,
            workoutCursor: pending.requiredDebitCursor,
            computedAt: committedAt.addingTimeInterval(30),
            evidenceStatus: .complete
        )
        #expect(try await store.apply(wrong, for: .owner) == .conflict)
        try await assertPendingAndPrivate(
            database: database,
            workoutID: workoutID,
            eventID: eventID
        )
    }

    @Test("A legacy pending Energy row terminalises without a retroactive event")
    func testLegacyPendingEnergyTerminalizesWithoutRetroactiveEvent() async throws {
        let path = NSTemporaryDirectory() + "legacy-outcome-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        do {
            let queue = try DatabaseQueue(path: path)
            try IronroadDatabase.migrator.migrate(queue, upTo: "v8-equipment-drops")
            try await queue.write { db in
                try db.execute(sql: """
                    INSERT INTO xp_award (workout_id, kind, occurred_at)
                    VALUES ('legacy-pending', 'earned', 100)
                    """)
                try db.execute(sql: """
                    INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at)
                    VALUES ('legacy-pending', 'chest', 100, 'earned', 100)
                    """)
                try db.execute(sql: """
                    INSERT INTO workout_log (workout_id, title, started_at, ended_at)
                    VALUES ('legacy-pending', 'Legacy', 40, 100)
                    """)
                try db.execute(sql: """
                    INSERT INTO recovery_energy_workout_debit
                        (workout_id, started_at, occurred_at, title, cost, formula_version)
                    VALUES ('legacy-pending', 40, 100, 'Legacy', 20, 1)
                    """)
                try db.execute(sql: """
                    INSERT INTO recovery_energy_xp_outcome (
                        workout_id, challenge, status, deadline_at,
                        multiplier_numerator, multiplier_denominator,
                        formula_version, evidence_version,
                        issued_energy_rules_version
                    ) VALUES (
                        'legacy-pending', 'legacy-challenge', 'pending', 300,
                        1, 1, 1, 1, 1
                    )
                    """)
            }
        }
        let database = try IronroadDatabase(path: path)
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { Date(timeIntervalSince1970: 200) }
        )
        let pending = try await challenge(workoutID: "legacy-pending", store: store)
        guard case .applied(let energy) = try await store.apply(
            RecoveryEnergyXPAttestationPayload(
                workoutID: pending.workoutID,
                challenge: pending.challenge,
                preWorkoutBalance: 50,
                energyRulesVersion: pending.energyRulesVersion,
                storeInstanceID: "legacy-test",
                ledgerRevision: 1,
                workoutCursor: pending.requiredDebitCursor,
                computedAt: Date(timeIntervalSince1970: 150),
                evidenceStatus: .complete
            ),
            for: .owner
        ) else {
            Issue.record("Legacy Energy did not terminalise")
            return
        }
        #expect(energy.status == .applied)
        try await database.writer.read { db in
            let marker = try Int.fetchOne(
                db,
                sql: "SELECT event_schema_version FROM recovery_energy_xp_outcome WHERE workout_id = 'legacy-pending'"
            )
            let eventCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM game_event")
            #expect(marker == nil)
            #expect(eventCount == 0)
        }
    }

    @Test("A terminal retry after reopen preserves frozen copy and one delivery")
    func testTerminalRetryAfterReopenPreservesFrozenPresentationAndSingleDelivery() async throws {
        let path = NSTemporaryDirectory() + "terminal-retry-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let database = try IronroadDatabase(path: path)
        let eventID = "evt_77777777777777777777777777777777"
        let workoutID = "terminal-retry"
        try await score(
            database: database,
            workoutID: workoutID,
            eventID: eventID,
            xpBySkill: [.chest: 120]
        )
        try await insertRegistration(database: database)
        let firstStore = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { committedAt.addingTimeInterval(60) },
            deliveryCreationEnabled: true,
            deliveryIDGenerator: { "delivery-frozen" },
            apnsIDGenerator: {
                UUID(uuidString: "eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee")!
            },
            terminalOutcomeFailpoint: .none
        )
        let pending = try await challenge(workoutID: workoutID, store: firstStore)
        let claim = attestation(challenge: pending, balance: 100)
        guard case .applied = try await firstStore.apply(claim, for: .owner) else {
            Issue.record("First claim did not apply")
            return
        }
        let frozen = try await database.writer.read { db in
            try #require(
                try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db)
            ).presentation
        }

        let reopened = try IronroadDatabase(path: path)
        let changedCatalogueStore = SQLiteRecoveryEnergyXPStore(
            database: reopened,
            now: { committedAt.addingTimeInterval(120) },
            content: FutureContentProvider(),
            deliveryCreationEnabled: true
        )
        guard case .duplicate = try await changedCatalogueStore.apply(claim, for: .owner) else {
            Issue.record("Terminal replay was not idempotent")
            return
        }
        try await reopened.writer.read { db in
            let outcome = try #require(
                try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db)
            )
            let deliveryCount = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM level_up_push_delivery WHERE event_id = ?",
                arguments: [eventID]
            )
            #expect(outcome.presentation == frozen)
            #expect(outcome.presentation.contentVersion == 3)
            #expect(deliveryCount == 1)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM push_delivery WHERE event_id = ?", arguments: [eventID]) == 0)
        }
    }

    @Test("Changing the catalogue cannot rewrite an already stored presentation")
    func testStoredPresentationDoesNotChangeWhenCatalogueChanges() async throws {
        let database = try IronroadDatabase.inMemory()
        let eventID = "evt_66666666666666666666666666666666"
        let workoutID = "frozen-presentation"
        try await score(
            database: database,
            workoutID: workoutID,
            eventID: eventID,
            xpBySkill: [.chest: 120]
        )
        let first = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { committedAt.addingTimeInterval(60) }
        )
        let pending = try await challenge(workoutID: workoutID, store: first)
        let claim = attestation(challenge: pending, balance: 100)
        guard case .applied = try await first.apply(claim, for: .owner) else {
            Issue.record("First claim did not apply")
            return
        }
        let before = try await database.writer.read { db in
            try #require(
                try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db)
            ).presentation
        }
        let second = SQLiteRecoveryEnergyXPStore(
            database: database,
            content: FutureContentProvider()
        )
        guard case .duplicate = try await second.apply(claim, for: .owner) else {
            Issue.record("Replay did not remain terminal")
            return
        }
        let after = try await database.writer.read { db in
            try #require(
                try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db)
            ).presentation
        }
        #expect(after == before)
        #expect(after.contentVersion == 3)
    }

    @Test("Push disabled still finalises a readable outcome without a delivery")
    func testPushDisabledFinalizesOutcomeWithActiveRegistrationAndNoDelivery() async throws {
        let database = try IronroadDatabase.inMemory()
        let eventID = "evt_44444444444444444444444444444444"
        let workoutID = "push-disabled"
        try await score(
            database: database,
            workoutID: workoutID,
            eventID: eventID,
            xpBySkill: [.chest: 120]
        )
        try await insertRegistration(database: database)
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { committedAt.addingTimeInterval(60) },
            deliveryCreationEnabled: false
        )
        let pending = try await challenge(workoutID: workoutID, store: store)

        guard case .applied = try await store.apply(
            attestation(challenge: pending, balance: 100),
            for: .owner
        ) else {
            Issue.record("Push-disabled finalisation did not apply")
            return
        }

        try await database.writer.read { db in
            let outcome = try #require(
                try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db)
            )
            #expect(outcome.presentation.title == "Level up!")
            #expect(outcome.seenAt == nil)
            #expect(try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM event_receipt WHERE event_id = ?",
                arguments: [eventID]
            ) == 1)
            #expect(try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM level_up_push_delivery WHERE event_id = ?",
                arguments: [eventID]
            ) == 0)
            #expect(try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM device_push_registration WHERE enabled = 1"
            ) == 1)
        }
    }

    @Test("Phase one always persists reward as null")
    func testPhaseOneTerminalOutcomeAlwaysPersistsRewardNull() async throws {
        let database = try IronroadDatabase.inMemory()
        let eventID = "evt_55555555555555555555555555555555"
        let workoutID = "no-reward"
        try await score(
            database: database,
            workoutID: workoutID,
            eventID: eventID,
            xpBySkill: [.chest: 120]
        )
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { committedAt.addingTimeInterval(60) }
        )
        let pending = try await challenge(workoutID: workoutID, store: store)
        _ = try await store.apply(attestation(challenge: pending, balance: 100), for: .owner)
        let outcome = try await database.writer.read { db in
            try #require(
                try readStoredWorkoutOutcome(eventID: eventID, for: .owner, from: db)
            )
        }
        #expect(outcome.reward == nil)
        let encoded = try APIJSONCoding.encode(outcome)
        #expect(String(decoding: encoded, as: UTF8.self).contains("\"reward\":null"))
    }

    private func score(
        database: IronroadDatabase,
        workoutID: String,
        eventID: String,
        xpBySkill: [Skill: Double],
        committedAt: Date? = nil
    ) async throws {
        let detail = workout(id: workoutID, xpBySkill: xpBySkill)
        try await insertLegacyPendingEnergyFixture(database: database, workout: detail,
            xpBySkill: xpBySkill, committedAt: committedAt ?? self.committedAt, eventID: eventID)
    }

    private func workout(
        id: String,
        xpBySkill: [Skill: Double]
    ) -> WorkoutDetailPayload {
        let attributions = Skill.allCases.compactMap { skill in
            xpBySkill[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) }
        }
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: id,
            startedAt: start,
            occurredAt: end,
            title: "Workout",
            cost: 10,
            formulaVersion: 1
        )
        return WorkoutDetailPayload(
            id: id,
            title: "Workout",
            startedAt: start,
            endedAt: end,
            attributions: attributions,
            exercises: [.init(
                index: 0,
                title: "Exercise",
                templateID: "fixture",
                sets: [.init(
                    index: 0,
                    type: "normal",
                    weightKilograms: 100,
                    repetitions: 5,
                    distanceMetres: nil,
                    durationSeconds: nil,
                    rpe: nil,
                    attributions: attributions,
                    isScored: true,
                    message: nil
                )]
            )],
            detailsAvailable: true,
            detailMessage: nil,
            recoveryEnergyDebit: debit
        )
    }

    private func challenge(
        workoutID: String,
        store: SQLiteRecoveryEnergyXPStore
    ) async throws -> RecoveryEnergyXPChallengePayload {
        try #require(
            try await store.pendingChallenges(limit: 50, for: .owner).challenges.first {
                $0.workoutID == workoutID
            }
        )
    }

    private func attestation(
        challenge: RecoveryEnergyXPChallengePayload,
        balance: Int
    ) -> RecoveryEnergyXPAttestationPayload {
        RecoveryEnergyXPAttestationPayload(
            formulaVersion: challenge.formulaVersion,
            evidenceVersion: challenge.evidenceVersion,
            workoutID: challenge.workoutID,
            challenge: challenge.challenge,
            preWorkoutBalance: balance,
            energyRulesVersion: challenge.energyRulesVersion,
            storeInstanceID: "outcome-tests",
            ledgerRevision: 1,
            workoutCursor: challenge.requiredDebitCursor,
            computedAt: committedAt.addingTimeInterval(30),
            evidenceStatus: .complete
        )
    }

    private func insertRegistration(database: IronroadDatabase) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO device_push_registration (
                        installation_id, platform, environment, topic, token,
                        revision, app_version, enabled, updated_at
                    ) VALUES (?, 'ios', 'sandbox', 'uk.co.ollie.ironroad', ?, 1,
                              '1.0', 1, ?)
                    """,
                arguments: [
                    "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
                    Data([0x01, 0x02]),
                    committedAt.timeIntervalSince1970
                ]
            )
        }
    }

    private func assertPendingAndPrivate(
        database: IronroadDatabase,
        workoutID: String,
        eventID: String
    ) async throws {
        try await database.writer.read { db in
            let energyStatus = try String.fetchOne(
                db,
                sql: "SELECT status FROM recovery_energy_xp_outcome WHERE workout_id = ?",
                arguments: [workoutID]
            )
            let eventState = try String.fetchOne(
                db,
                sql: "SELECT state FROM game_event WHERE event_id = ?",
                arguments: [eventID]
            )
            let counts = try [
                "game_event_skill_award", "game_event_progression", "game_event_presentation",
                "event_receipt", "push_delivery", "workout_level_up_notice", "level_up_push_delivery"
            ].map { table in
                try Int.fetchOne(
                    db,
                    sql: "SELECT COUNT(*) FROM \(table) WHERE event_id = ?",
                    arguments: [eventID]
                ) ?? -1
            }
            #expect(energyStatus == "pending")
            #expect(eventState == "pending")
            #expect(counts == [0, 0, 0, 0, 0, 0, 0])
        }
    }

    private func isClose(
        _ first: Double,
        _ second: Double,
        tolerance: Double = 1e-9
    ) -> Bool {
        abs(first - second) <= tolerance
    }
}

private struct FutureContentProvider: WorkoutOutcomeContentProviding {
    let contentVersion = 4

    func content(
        for key: WorkoutOutcomeContentKey,
        arguments: WorkoutOutcomeContentArguments
    ) throws -> WorkoutOutcomeContent {
        switch key {
        case .singleLevel, .multiLevel:
            WorkoutOutcomeContent(
                title: "Future level copy",
                body: "This wording must apply only to future outcomes.",
                iconToken: .skill(.chest),
                actionIdentifier: .viewLevels,
                actionTitle: "View levels"
            )
        default:
            WorkoutOutcomeContent(
                title: "Future summary copy",
                body: "This wording must apply only to future outcomes.",
                iconToken: .adventureLog,
                actionIdentifier: .viewWorkout,
                actionTitle: "View workout"
            )
        }
    }
}
