import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Health outcome finaliser")
struct SQLiteHealthOutcomeFinalizerTests {
    private let occurredAt = Date(timeIntervalSince1970: 86_400 * 19_700)
    private let awardID = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

    private func finish(_ database: IronroadDatabase, receivedAt: Date, user: UserID = .owner) async throws -> WorkoutOutcomePayload {
        let (id, at, award) = (HealthSessionTestSupport.eventID(1), occurredAt, awardID)
        return try await database.writer.write { db in
            let before = try readTotals(in: db, for: user)
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.mindful,
                skill: .prayer, xp: 600, occurredAt: at, user: user)
            return try openAndFinishHealthOutcome(awardID: award, title: "Mindful minutes", occurredAt: at,
                receivedAt: receivedAt, beforeTotals: before, eventID: id,
                finalizer: SQLiteWorkoutOutcomeFinalizer(), in: db, for: user)
        }
    }

    @Test("A Health session's result is finished from Apple Health with neutral Energy and no Energy rows")
    func opensAndFinishesHealthResult() async throws {
        let database = try IronroadDatabase.inMemory()
        let outcome = try await finish(database, receivedAt: occurredAt.addingTimeInterval(30))
        #expect(outcome.source == .healthKit)
        #expect(outcome.sourceWorkoutID == awardID && outcome.workoutID == awardID)
        #expect(outcome.workoutTitle == "Mindful minutes")
        #expect(outcome.schemaVersion == 2)
        #expect(outcome.energyXP == WorkoutOutcomeEnergyXP(status: .neutralUnavailable, tier: nil,
                                                           multiplierNumerator: 1, multiplierDenominator: 1))
        #expect(outcome.totalXP == 600)
        #expect(outcome.finalizedAt == occurredAt.addingTimeInterval(30))
        #expect(outcome.presentation.body == "Prayer is now level \(LevelCurve.level(forXP: 600)). 600 XP earned from Mindful minutes.")
        #expect(try await HealthSessionTestSupport.counts(database, tables: [
            "game_event", "event_receipt", "recovery_energy_workout_debit", "recovery_energy_xp_outcome"]) == [1, 1, 0, 0])
    }

    @Test("A Health result exposes accepted pet wins without another draw or duplicate reward")
    func healthPetWinEvidence() async throws {
        let database = try IronroadDatabase.inMemory()
        let (id, at, award) = (HealthSessionTestSupport.eventID(2), occurredAt, awardID)
        let result = try await database.writer.write { db in
            let before = try readTotals(in: db, for: .owner)
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.mindful,
                skill: .prayer, xp: 600, occurredAt: at)
            let won = try writeSkillPetDrops([.prayer: 0], xpBySkill: [.prayer: 600], workoutID: award,
                acquiredAt: at, to: db, for: .owner)
            #expect(won == [.prayer])
            return try openAndFinishHealthOutcome(awardID: award, title: "Mindful minutes", occurredAt: at,
                receivedAt: at, beforeTotals: before, eventID: id,
                finalizer: SQLiteWorkoutOutcomeFinalizer(), in: db, for: .owner)
        }
        #expect(result.petWins == [.prayer])
        #expect(try await HealthSessionTestSupport.outcome(database, workoutID: award) == result)
        let counts = try await HealthSessionTestSupport.counts(database, tables: ["skill_pet", "game_event"])
        #expect(counts == [1, 1])
    }

    /// A ride that settled late was stored as if it had changed nothing. Those
    /// rows are history and stay as written; only what is read back is put right.
    @Test("A stored flat activity result reads back with its levels, and its rows stay as written")
    func flatActivityResultIsRestoredOnRead() async throws {
        let database = try IronroadDatabase.inMemory()
        let (id, at, earlier, ride) = (HealthSessionTestSupport.eventID(3), occurredAt, awardID, "activity-health-ride")
        let stored = try await database.writer.write { db in
            try HealthSessionTestSupport.registerDevices(db, at: at)
            for (award, xp, day) in [(earlier, 5_070.0, -1.0), (ride, 16_544.0, 0.0)] {
                try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.endurance,
                    skill: .endurance, xp: xp, occurredAt: at.addingTimeInterval(day * 86_400))
            }
            let afterItsOwnXP = try readTotals(in: db, for: .owner)
            return try openAndFinishHealthOutcome(awardID: ride, title: "Cycling", occurredAt: at, receivedAt: at,
                beforeTotals: afterItsOwnXP, eventID: id, finalizer: SQLiteWorkoutOutcomeFinalizer(), in: db, for: .owner)
        }
        #expect(stored.skillAwards.map(\.totalXPBefore) == [21_614])
        let rows = try await HealthSessionTestSupport.snapshot(database)

        let store = SQLiteGameEventStore(database: database)
        let reads = [
            try await store.unseen(limit: 10, for: .owner).items.first?.workoutOutcome,
            try await store.outcome(eventID: id, for: .owner),
            try await store.markSeen(eventID: id, at: at.addingTimeInterval(60), for: .owner)
        ]
        for read in reads {
            let raised = try #require(read?.progression).levelIncreases
            #expect(raised == [.init(skill: .endurance, totalXPBefore: 5_070, totalXPAfter: 21_614, levelBefore: 21, levelAfter: 34)])
            #expect(read?.presentation == stored.presentation)
        }
        #expect(reads.map { $0?.seenAt } == [nil, nil, at.addingTimeInterval(60)])

        // The seen time is all that a read may write: no figure is rewritten
        // and no notice or push is made for levels raised long ago.
        var unchanged = try await HealthSessionTestSupport.snapshot(database)
        unchanged["event_receipt"] = rows["event_receipt"]
        #expect(unchanged == rows)
    }

    @Test("The Hevy entry point never finishes a Health shell")
    func hevyPathIgnoresHealthShell() async throws {
        let database = try IronroadDatabase.inMemory()
        let (id, at, award) = (HealthSessionTestSupport.eventID(1), occurredAt, awardID)
        let finished = try await database.writer.write { db -> Bool in
            let before = try readTotals(in: db, for: .owner)
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.mindful,
                skill: .prayer, xp: 600, occurredAt: at)
            try insertPendingHealthOutcomeShell(eventID: id, workoutID: award, workoutTitle: "Mindful minutes",
                occurredAt: at, createdAt: at, to: db, for: .owner)
            let energy = try neutralHealthOutcomeEnergy(workoutID: award, for: .owner, in: db)
            return try SQLiteWorkoutOutcomeFinalizer().finalizeWorkoutOutcome(workoutID: award, terminalEnergy: energy,
                finalizedAt: at, for: .owner, in: db, beforeTotals: before) != nil
        }
        #expect(finished == false)
    }

    @Test("A Health shell beside an Energy row is refused as corrupt")
    func healthShellWithEnergyRowIsCorrupt() async throws {
        let database = try IronroadDatabase.inMemory()
        let (id, at, award) = (HealthSessionTestSupport.eventID(1), occurredAt, awardID)
        await #expect(throws: SQLiteWorkoutOutcomeFinalizerError.corruptEligibility(workoutID: award)) {
            try await database.writer.write { db in
                let before = try readTotals(in: db, for: .owner)
                try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.mindful,
                    skill: .prayer, xp: 600, occurredAt: at)
                try writeRecoveryEnergyWorkoutDebit(.init(workoutID: award, startedAt: at, occurredAt: at,
                    title: "Mindful minutes", cost: 0, formulaVersion: 1), pendingXPDeadlineAt: at, to: db, for: .owner)
                _ = try openAndFinishHealthOutcome(awardID: award, title: "Mindful minutes", occurredAt: at,
                    receivedAt: at, beforeTotals: before, eventID: id, finalizer: SQLiteWorkoutOutcomeFinalizer(),
                    in: db, for: .owner)
            }
        }
    }

    @Test("A session reported ahead of the server clock is finished at its own time")
    func futureSkewFinishesAtSessionTime() async throws {
        let database = try IronroadDatabase.inMemory()
        #expect(try await finish(database, receivedAt: occurredAt.addingTimeInterval(-120)).finalizedAt == occurredAt)
    }

    @Test("An account with no saved switches is finished under the default switches")
    func secondAccountGetsDefaults() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("second-account")
        #expect(try await finish(database, receivedAt: occurredAt, user: other).source == .healthKit)
    }
}
