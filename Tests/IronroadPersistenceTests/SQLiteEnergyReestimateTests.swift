import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Automatic Energy re-estimates")
struct SQLiteEnergyReestimateTests {
    let start = Date(timeIntervalSince1970: 10_000)
    let now = Date(timeIntervalSince1970: 20_000)

    @Test func lateDebitLowersLaterEstimate() async throws {
        let database = try await SQLiteEnergyCheckTests().fixture(balance: 48)
        try await addWorkout(database, id: "late", user: .owner,
            started: Date(timeIntervalSince1970: 9000), ended: Date(timeIntervalSince1970: 9999), cost: 30)
        let batch = try await SQLiteRecoveryEnergyXPStore(database: database).reestimateOpen(at: now, limit: 100)
        #expect(batch.changedCount == 1)
        try await database.writer.read { db throws -> Void in
            #expect(try Int.fetchOne(db, sql: "SELECT pre_workout_balance FROM recovery_energy_xp_outcome WHERE workout_id='checked'") == 18)
            #expect(try Int.fetchOne(db, sql: "SELECT estimate_debit_high_water FROM recovery_energy_xp_outcome WHERE workout_id='checked'") == 2)
            #expect(try String.fetchOne(db, sql: "SELECT source FROM recovery_energy_check") == "serverReestimate")
            #expect(try Double.fetchOne(db, sql: "SELECT check_confirmed_at FROM recovery_energy_xp_outcome") == nil)
        }
    }

    @Test(arguments: [25, 48])
    func newerSnapshotBeforeStartReestimates(balance: Int) async throws {
        let database = try await SQLiteEnergyCheckTests().fixture(balance: 22)
        try await upload(database, balance: balance)
        let batch = try await SQLiteRecoveryEnergyXPStore(database: database).reestimateOpen(at: now, limit: 100)
        #expect(batch.changedCount == (balance == 48 ? 1 : 0))
        try await database.writer.read { db throws -> Void in
            #expect(try Int.fetchOne(db, sql: "SELECT pre_workout_balance FROM recovery_energy_xp_outcome") == balance)
            #expect(try Int64.fetchOne(db, sql: "SELECT energy_snapshot_row FROM recovery_energy_xp_outcome") == 2)
            #expect(try Double.fetchOne(db, sql: "SELECT check_confirmed_at FROM recovery_energy_xp_outcome") == nil)
            if balance == 25 {
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM recovery_energy_check") == 0)
            }
        }
    }

    @Test func unchangedInputsWriteNothing() async throws {
        let database = try await SQLiteEnergyCheckTests().fixture(balance: 22)
        let helper = SQLiteEnergyCheckTests()
        let before = try await helper.snapshot(database)
        _ = try await SQLiteRecoveryEnergyXPStore(database: database).reestimateOpen(at: now, limit: 100)
        #expect(try await helper.snapshot(database) == before)
    }

    @Test(arguments: ["confirmed", "closed", "neutral", "disabled"])
    func ineligibleRowsAreSkipped(state: String) async throws {
        let database = try await SQLiteEnergyCheckTests().fixture(balance: 22)
        try await upload(database, balance: 48)
        try await database.writer.write { db in
            switch state {
            case "confirmed": try db.execute(sql: "UPDATE recovery_energy_xp_outcome SET check_confirmed_at=11000")
            case "closed": try db.execute(sql: "UPDATE recovery_energy_xp_outcome SET check_closes_at=20000")
            case "neutral": try db.execute(sql: "UPDATE recovery_energy_xp_outcome SET finalization_policy='immediateNeutral'")
            default: break
            }
        }
        let before = try await SQLiteEnergyCheckTests().snapshot(database)
        _ = try await SQLiteRecoveryEnergyXPStore(database: database, checksEnabled: state != "disabled").reestimateOpen(at: now, limit: 100)
        #expect(try await SQLiteEnergyCheckTests().snapshot(database) == before)
    }

    @Test func unchangedFirstHundredCannotStarveChangedRow101() async throws {
        let database = try IronroadDatabase.inMemory()
        try await upload(database, balance: 48)
        for index in 0..<100 { try await addWorkout(database, id: "unchanged-\(index)", user: .owner, cost: 0) }
        try await addWorkout(database, id: "eligible", user: .owner,
            started: Date(timeIntervalSince1970: 11000), ended: Date(timeIntervalSince1970: 11600))
        // Arrives later, but ended before row 101 and after the first hundred
        // starts. It changes only row 101's inputs; its own policy is closed.
        try await addWorkout(database, id: "late", user: .owner,
            started: Date(timeIntervalSince1970: 10700), ended: Date(timeIntervalSince1970: 10999),
            cost: 30, policy: .immediateNeutral)
        let store = SQLiteRecoveryEnergyXPStore(database: database)
        let first = try await store.reestimateOpen(at: now, limit: 100)
        #expect(first.attemptedCount == 100 && first.changedCount == 0)
        let cursor = try #require(first.continuation)
        let last = try await store.reestimateOpen(at: now, limit: 100, cursor: cursor)
        #expect(last.attemptedCount == 1 && last.changedCount == 1 && last.continuation == nil)
        #expect(try await database.writer.read { try String.fetchOne($0, sql: "SELECT workout_id FROM recovery_energy_check") } == "eligible")
    }

    @Test func oneFailingRowDoesNotBlockOtherUser() async throws {
        let database = try await SQLiteEnergyCheckTests().fixture(balance: 22)
        let other = try UserID("other")
        try await addWorkout(database, id: "other-workout", user: other)
        try await upload(database, balance: 48)
        try await upload(database, balance: 7, user: other)
        try await database.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER reject_owner_check AFTER INSERT ON recovery_energy_check WHEN NEW.user_id='owner' BEGIN SELECT RAISE(ABORT,'secret health error'); END")
        }
        let batch = try await SQLiteRecoveryEnergyXPStore(database: database).reestimateOpen(at: now, limit: 100)
        #expect(batch.attemptedCount == 2 && batch.changedCount == 1)
        try await database.writer.read { db throws -> Void in
            #expect(try String.fetchOne(db, sql: "SELECT user_id FROM recovery_energy_check") == "other")
            #expect(try Int.fetchOne(db, sql: "SELECT pre_workout_balance FROM recovery_energy_xp_outcome WHERE user_id='owner'") == 22)
            #expect(try Int.fetchOne(db, sql: "SELECT pre_workout_balance FROM recovery_energy_xp_outcome WHERE user_id='other'") == 7)
        }
    }

    @Test(arguments: [7, 25])
    func concurrentPhoneConfirmationWins(balance: Int) async throws {
        let database = try await SQLiteEnergyCheckTests().fixture(balance: 22)
        try await upload(database, balance: 25)
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { now })
        async let sweep = store.reestimateOpen(at: now, limit: 100)
        async let phone = store.apply(SQLiteEnergyCheckTests().attestation(balance: balance), for: .owner)
        _ = try await (sweep, phone)
        try await database.writer.read { db throws -> Void in
            #expect(try Int.fetchOne(db, sql: "SELECT pre_workout_balance FROM recovery_energy_xp_outcome") == balance)
            #expect(try Double.fetchOne(db, sql: "SELECT check_confirmed_at FROM recovery_energy_xp_outcome") == now.timeIntervalSince1970)
            #expect(try String.fetchOne(db, sql: "SELECT source FROM recovery_energy_check ORDER BY id DESC LIMIT 1") == "phoneAttestation")
        }
        let before = try await SQLiteEnergyCheckTests().snapshot(database)
        _ = try await store.reestimateOpen(at: now, limit: 100)
        #expect(try await SQLiteEnergyCheckTests().snapshot(database) == before)
    }

    @Test func phoneConfirmationBetweenPagesWins() async throws {
        let database = try await SQLiteEnergyCheckTests().fixture(balance: 22)
        try await addWorkout(database, id: "confirmed-next", user: .owner)
        try await upload(database, balance: 48)
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { now })
        let first = try await store.reestimateOpen(at: now, limit: 1)
        let cursor = try #require(first.continuation)
        let challenge = try #require(try await store.pendingChallenges(limit: 10, for: .owner).challenges.first { $0.workoutID == "confirmed-next" })
        let phone = RecoveryEnergyXPAttestationPayload(formulaVersion: 1, evidenceVersion: 1,
            workoutID: "confirmed-next", challenge: challenge.challenge, preWorkoutBalance: 7,
            energyRulesVersion: 1, storeInstanceID: "authoritative-phone", ledgerRevision: 3,
            workoutCursor: 2, computedAt: now, evidenceStatus: .complete)
        _ = try await store.apply(phone, for: .owner)
        let before = try await SQLiteEnergyCheckTests().snapshot(database)
        let last = try await store.reestimateOpen(at: now, limit: 100, cursor: cursor)
        #expect(last.attemptedCount == 0 && last.changedCount == 0 && last.continuation == nil)
        #expect(try await SQLiteEnergyCheckTests().snapshot(database) == before)
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT pre_workout_balance FROM recovery_energy_xp_outcome WHERE workout_id='confirmed-next'") } == 7)
    }

    @Test func snapshotAtStartAndDebitAfterStartDoNotChangeInputs() async throws {
        let database = try await SQLiteEnergyCheckTests().fixture(balance: 22)
        let payload = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
            storeInstanceID: "phone", ledgerRevision: 2, balance: 48,
            asOf: start, workoutCursor: 0, passiveAnchor: start.addingTimeInterval(-100))
        _ = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(payload,
            body: APIJSONCoding.encode(payload), receivedAt: start, for: .owner)
        try await addWorkout(database, id: "after", user: .owner,
            started: Date(timeIntervalSince1970: 9000), ended: start, cost: 30)
        let before = try await SQLiteEnergyCheckTests().snapshot(database)
        _ = try await SQLiteRecoveryEnergyXPStore(database: database).reestimateOpen(at: now, limit: 100)
        #expect(try await SQLiteEnergyCheckTests().snapshot(database) == before)
    }

    @Test func passUpperBoundExcludesNewRowsUntilNextPass() async throws {
        let database = try IronroadDatabase.inMemory()
        for id in ["first", "second"] { try await addWorkout(database, id: id, user: .owner) }
        let store = SQLiteRecoveryEnergyXPStore(database: database)
        let first = try await store.reestimateOpen(at: now, limit: 1)
        let cursor = try #require(first.continuation)
        try await addWorkout(database, id: "new", user: .owner)
        let last = try await store.reestimateOpen(at: now, limit: 100, cursor: cursor)
        #expect(last.attemptedCount == 1 && last.continuation == nil)
        #expect(try await store.reestimateOpen(at: now, limit: 100).attemptedCount == 3)
    }

    func upload(_ database: IronroadDatabase, balance: Int, user: UserID = .owner) async throws {
        let payload = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
            storeInstanceID: "phone", ledgerRevision: 2, balance: balance,
            asOf: start.addingTimeInterval(-0.5), workoutCursor: 0, passiveAnchor: start.addingTimeInterval(-100))
        _ = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(payload, body: APIJSONCoding.encode(payload), receivedAt: start, for: user)
    }

    func addWorkout(_ database: IronroadDatabase, id: String, user: UserID,
                    started: Date? = nil, ended: Date? = nil, cost: Int = 10,
                    policy: WorkoutXPFinalizationPolicy = .energyEvidence) async throws {
        let begin = started ?? start
        let end = ended ?? start.addingTimeInterval(600)
        try await database.writer.write { db in try provisionDefaultNotificationPreferences(for: user, at: begin, in: db) }
        let debit = RecoveryEnergyWorkoutDebit(workoutID: id, startedAt: begin, occurredAt: end, title: "Bench", cost: cost, formulaVersion: 1)
        let workout = WorkoutDetailPayload(id: id, title: "Bench", startedAt: begin, endedAt: end,
            attributions: [], exercises: [], detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: debit)
        _ = try await SQLiteWorkoutScoreStore(database: database, workoutXPFinalizationPolicy: policy, now: { end }, user: user, pilotDropRoll: { 0.999 })
            .commit(workoutID: id, xpBySkill: [:], kind: .earned, occurredAt: end, rollingBests: [:], workout: workout, recoveryEnergyDebit: debit)
    }
}
