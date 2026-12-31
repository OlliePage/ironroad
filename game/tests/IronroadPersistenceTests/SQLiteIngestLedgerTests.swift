import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

@Suite("SQLite ingest ledger")
struct SQLiteIngestLedgerTests {
    @Test("All ledger reads and failed retries stay inside the injected user")
    func readsAndRetriesAreUserScoped() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("other-ledger")
        let own = SQLiteIngestLedger(database: database, user: .owner)
        let foreign = SQLiteIngestLedger(database: database, user: other)
        _ = try await own.claim(workoutID: "own")
        _ = try await foreign.claim(workoutID: "foreign")
        try await foreign.markFailed(workoutID: "foreign", error: "private failure")
        let foreignBefore = try await foreign.status(workoutID: "foreign")

        #expect(try await own.status(workoutID: "foreign") == nil)
        #expect(try await own.recoverableWorkoutIDs() == ["own"])
        #expect(try await own.failures().isEmpty)
        #expect(try await own.claimFailedWorkoutIDs().isEmpty)
        #expect(try await foreign.status(workoutID: "foreign") == foreignBefore)
    }

    @Test("A foreign global workout ID cannot be reclaimed or acknowledged as a duplicate", arguments: ["inFlight", "failed", "completed"])
    func foreignClaimIsRejected(state: String) async throws {
        let database = try IronroadDatabase.inMemory()
        let own = SQLiteIngestLedger(database: database, user: .owner)
        let foreign = SQLiteIngestLedger(database: database, user: try UserID("other-ledger"))
        _ = try await foreign.claim(workoutID: "foreign")
        if state == "failed" { try await foreign.markFailed(workoutID: "foreign", error: "private") }
        if state == "completed" { try await foreign.markCompleted(workoutID: "foreign") }
        let before = try await foreign.status(workoutID: "foreign")

        await #expect(throws: SQLiteIngestLedgerError.self) {
            _ = try await own.claim(workoutID: "foreign", staleAfter: 0)
        }
        #expect(try await foreign.status(workoutID: "foreign") == before)
    }

    @Test("Completion and failure writes cannot mutate another user's claim")
    func foreignUpdatesAreRejected() async throws {
        let database = try IronroadDatabase.inMemory()
        let own = SQLiteIngestLedger(database: database, user: .owner)
        let foreign = SQLiteIngestLedger(database: database, user: try UserID("other-ledger"))
        _ = try await foreign.claim(workoutID: "foreign")
        let before = try await foreign.status(workoutID: "foreign")
        await #expect(throws: SQLiteIngestLedgerError.self) {
            try await own.markCompleted(workoutID: "foreign")
        }
        await #expect(throws: SQLiteIngestLedgerError.self) {
            try await own.markFailed(workoutID: "foreign", error: "wrong user")
        }
        #expect(try await foreign.status(workoutID: "foreign") == before)
    }

    @Test("A foreign earned award blocks a new claim even when its ingest row is absent")
    func foreignEarnedAwardIsRejected() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(
            workoutID: "foreign-award", xpBySkill: [.chest: 100], kind: .earned,
            occurredAt: Date(timeIntervalSince1970: 100), for: try UserID("other-ledger")
        )
        let own = SQLiteIngestLedger(database: database, user: .owner)
        await #expect(throws: SQLiteIngestLedgerError.self) {
            _ = try await own.claim(workoutID: "foreign-award")
        }
        #expect(try await own.status(workoutID: "foreign-award") == nil)
    }

    @Test("A foreign earned collision rolls an entire failed-retry claim back")
    func failedRetryOwnershipCheckIsAtomic() async throws {
        let database = try IronroadDatabase.inMemory()
        let own = SQLiteIngestLedger(database: database, user: .owner)
        for id in ["ordinary", "conflicted"] {
            _ = try await own.claim(workoutID: id)
            try await own.markFailed(workoutID: id, error: "retry me")
        }
        try await SQLiteSkillXPStore(database: database).append(
            workoutID: "conflicted", xpBySkill: [.chest: 100], kind: .earned,
            occurredAt: Date(timeIntervalSince1970: 100), for: try UserID("other-ledger")
        )
        let before = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM ingest ORDER BY workout_id")
        }
        await #expect(throws: SQLiteIngestLedgerError.self) {
            _ = try await own.claimFailedWorkoutIDs()
        }
        let after = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM ingest ORDER BY workout_id")
        }
        #expect(after == before)
    }

    @Test("A foreign granted award does not collide with the distinct earned claim")
    func foreignGrantedAwardDoesNotBlockEarnedClaim() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(
            workoutID: "grant-key", xpBySkill: [.chest: 100], kind: .granted,
            occurredAt: Date(timeIntervalSince1970: 100), for: try UserID("other-ledger")
        )
        let own = SQLiteIngestLedger(database: database, user: .owner)
        #expect(try await own.claim(workoutID: "grant-key"))
    }

    private func makeLedger(
        now: @escaping @Sendable () -> Date = { Date() }
    ) throws -> SQLiteIngestLedger {
        SQLiteIngestLedger(
            database: try IronroadDatabase.inMemory(),
            now: now,
            user: .owner
        )
    }

    @Test("A first delivery claims")
    func firstClaim() async throws {
        #expect(try await makeLedger().claim(workoutID: "w1"))
    }

    @Test("An in-flight retry is blocked")
    func inFlightBlocksRetry() async throws {
        // A fixed clock: on a busy Mac the two claims have run minutes apart,
        // past the point where a retry is allowed.
        let ledger = try makeLedger(now: { Date(timeIntervalSince1970: 1_800_000_000) })
        #expect(try await ledger.claim(workoutID: "w1"))
        #expect(try await ledger.claim(workoutID: "w1") == false)
    }

    @Test("Completed is terminal")
    func completedIsTerminal() async throws {
        let ledger = try makeLedger()
        _ = try await ledger.claim(workoutID: "w1")
        try await ledger.markCompleted(workoutID: "w1")

        #expect(try await ledger.claim(workoutID: "w1") == false)
        #expect(try await ledger.claim(workoutID: "w1", staleAfter: 0) == false)
    }

    @Test("A failed workout can be reclaimed")
    func failedIsReclaimable() async throws {
        let ledger = try makeLedger()
        _ = try await ledger.claim(workoutID: "w1")
        try await ledger.markFailed(workoutID: "w1", error: "Hevy 503")

        #expect(try await ledger.claim(workoutID: "w1"))
    }

    @Test("A failed-only claim never steals an old in-flight row")
    func failedOnlyClaimDoesNotStealInFlight() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_000))
        let ledger = try makeLedger(now: { clock.value })
        _ = try await ledger.claim(workoutID: "active")
        _ = try await ledger.claim(workoutID: "failed")
        try await ledger.markFailed(workoutID: "failed", error: "Hevy 503")
        clock.value = Date(timeIntervalSince1970: 100_000)

        #expect(try await ledger.claimFailedWorkoutIDs() == ["failed"])
        if case .inFlight = try await ledger.status(workoutID: "active") {} else {
            Issue.record("The active workout must remain in flight")
        }
    }

    @Test("A stale in-flight claim can be reclaimed")
    func staleClaimIsReclaimable() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_000))
        let ledger = try makeLedger(now: { clock.value })

        #expect(try await ledger.claim(workoutID: "w1", staleAfter: 300))
        clock.value = Date(timeIntervalSince1970: 1_200)
        #expect(try await ledger.claim(workoutID: "w1", staleAfter: 300) == false)
        clock.value = Date(timeIntervalSince1970: 1_400)
        #expect(try await ledger.claim(workoutID: "w1", staleAfter: 300))
    }

    @Test("A zero staleness window forcibly reclaims during startup")
    func zeroWindowForcesReclaim() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_000))
        let ledger = try makeLedger(now: { clock.value })

        #expect(try await ledger.claim(workoutID: "w1"))
        #expect(try await ledger.claim(workoutID: "w1", staleAfter: 0),
                "Startup recovery must not need a clock tick or a sleep")
        #expect(try await ledger.claim(workoutID: "w1") == false)
    }

    @Test("Recovery lists failed and in-flight workouts oldest first")
    func recoverableWorkouts() async throws {
        let clock = TestClock(now: Date(timeIntervalSince1970: 1_000))
        let ledger = try makeLedger(now: { clock.value })

        _ = try await ledger.claim(workoutID: "in-flight")
        clock.value = Date(timeIntervalSince1970: 2_000)
        _ = try await ledger.claim(workoutID: "failed")
        try await ledger.markFailed(workoutID: "failed", error: "Hevy 503")
        clock.value = Date(timeIntervalSince1970: 3_000)
        _ = try await ledger.claim(workoutID: "completed")
        try await ledger.markCompleted(workoutID: "completed")

        #expect(try await ledger.recoverableWorkoutIDs() == ["in-flight", "failed"])
    }

    @Test("Recovery refuses an unknown state on either side of completed", arguments: ["aborted", "unknown"])
    func malformedClaim(state: String) async throws {
        let database = try IronroadDatabase.inMemory()
        let ledger = SQLiteIngestLedger(database: database, user: .owner)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO ingest (user_id, workout_id, state, since) VALUES (?, 'bad', ?, 1)",
                           arguments: [UserID.owner.rawValue, state])
        }
        await #expect(throws: SQLiteIngestLedgerError.invalidState(workoutID: "bad", state: state)) {
            _ = try await ledger.recoverableWorkoutIDs()
        }
    }

    @Test("State survives reopening the database")
    func statePersists() async throws {
        let path = NSTemporaryDirectory() + "ledger-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }

        let first = SQLiteIngestLedger(database: try IronroadDatabase(path: path), user: .owner)
        _ = try await first.claim(workoutID: "w1")
        try await first.markCompleted(workoutID: "w1")

        let second = SQLiteIngestLedger(database: try IronroadDatabase(path: path), user: .owner)
        #expect(try await second.claim(workoutID: "w1") == false)
    }

    @Test("Startup recovery processes persisted work after reopening SQLite")
    func startupRecoveryAfterRestart() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ledger-recovery-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("ironroad.sqlite").path

        do {
            let clock = TestClock(now: Date(timeIntervalSince1970: 1_000))
            let ledger = SQLiteIngestLedger(
                database: try IronroadDatabase(path: path),
                now: { clock.value },
            user: .owner
            )
            _ = try await ledger.claim(workoutID: "in-flight")
            clock.value = Date(timeIntervalSince1970: 2_000)
            _ = try await ledger.claim(workoutID: "failed")
            try await ledger.markFailed(workoutID: "failed", error: "Hevy 503")
            clock.value = Date(timeIntervalSince1970: 3_000)
            _ = try await ledger.claim(workoutID: "completed")
            try await ledger.markCompleted(workoutID: "completed")
        }

        let reopenedDatabase = try IronroadDatabase(path: path)
        let ledger = SQLiteIngestLedger(
            database: reopenedDatabase,
            now: { Date(timeIntervalSince1970: 4_000) },
            user: .owner
        )
        let processor = RestartRecordingProcessor()
        let service = restartService(ledger: ledger, processor: processor)

        let recovered = try await service.recoverPendingWorkouts()

        #expect(recovered == ["in-flight", "failed"])
        #expect(await processor.processed == recovered)
        if case .completed = try await ledger.status(workoutID: "in-flight") {} else {
            Issue.record("Expected persisted in-flight work to complete after restart")
        }
        if case .completed = try await ledger.status(workoutID: "failed") {} else {
            Issue.record("Expected persisted failed work to complete after restart")
        }
        #expect(await processor.processed.contains("completed") == false)
    }

    @Test("Restart repairs a ledger row when its XP transaction already committed")
    func startupRecoveryRepairsCommittedAward() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ledger-award-recovery-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("ironroad.sqlite").path
        let occurredAt = Date(timeIntervalSince1970: 1_700_000_000)

        do {
            let database = try IronroadDatabase(path: path)
            let ledger = SQLiteIngestLedger(database: database, user: .owner)
            _ = try await ledger.claim(workoutID: "w1")
            try await SQLiteSkillXPStore(database: database).append(
                workoutID: "w1",
                xpBySkill: [.chest: 250],
                kind: .earned,
                occurredAt: occurredAt,
            for: .owner
            )
            // Simulate termination between the atomic score transaction and
            // `markCompleted`: the ledger deliberately remains in flight.
        }

        let reopenedDatabase = try IronroadDatabase(path: path)
        let ledger = SQLiteIngestLedger(database: reopenedDatabase, user: .owner)
        let store = SQLiteSkillXPStore(database: reopenedDatabase)
        let service = restartService(
            ledger: ledger,
            processor: AwardAppendingProcessor(store: store, occurredAt: occurredAt)
        )

        #expect(try await service.recoverPendingWorkouts() == ["w1"])
        if case .completed = try await ledger.status(workoutID: "w1") {} else {
            Issue.record("The existing award should repair the ledger to completed")
        }
        let chest = try await store.totals(for: .owner).first { $0.skill == .chest }
        #expect(chest?.earned == 250, "Recovery must not append the award twice")
    }

    @Test("Concurrent claims have exactly one winner")
    func concurrentClaims() async throws {
        // A claim five minutes old may be taken over, and the claims of a busy Mac can be that far apart.
        let ledger = try makeLedger(now: { Date(timeIntervalSince1970: 1_800_000_000) })
        let winnerCount = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<20 {
                group.addTask {
                    (try? await ledger.claim(workoutID: "w1")) ?? false
                }
            }
            var count = 0
            for await won in group where won { count += 1 }
            return count
        }
        #expect(winnerCount == 1)
    }

    @Test("Updating a workout that was never claimed fails loudly")
    func missingClaimFails() async throws {
        let ledger = try makeLedger()
        await #expect(throws: SQLiteIngestLedgerError.missingClaim(workoutID: "missing")) {
            try await ledger.markCompleted(workoutID: "missing")
        }
    }

    @Test("An invalid stored state is not silently treated as in-flight")
    func invalidStoredStateFails() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(
                sql: "INSERT INTO ingest (workout_id, state, since) VALUES ('w1', 'mystery', 0)"
            )
        }
        let ledger = SQLiteIngestLedger(database: database, user: .owner)

        await #expect(throws: SQLiteIngestLedgerError.self) {
            _ = try await ledger.status(workoutID: "w1")
        }
    }
}

private final class TestClock: @unchecked Sendable {
    var value: Date
    init(now: Date) { value = now }
}

private actor RestartRecordingProcessor: WorkoutProcessor {
    private(set) var processed: [String] = []

    func process(workoutID: String) {
        processed.append(workoutID)
    }
}

private struct AwardAppendingProcessor: WorkoutProcessor {
    let store: SQLiteSkillXPStore
    let occurredAt: Date

    func process(workoutID: String) async throws {
        try await store.append(
            workoutID: workoutID,
            xpBySkill: [.chest: 250],
            kind: .earned,
            occurredAt: occurredAt,
            for: .owner
        )
    }
}

private func restartService(
    ledger: any IngestLedger,
    processor: any WorkoutProcessor
) -> WebhookIngestService {
    WebhookIngestService(
        authenticator: WebhookAuthenticator(
            expectedHeader: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
        ),
        ledger: ledger,
        processor: processor,
        archive: InMemoryRawBodyArchive(),
        runner: ImmediateBackgroundRunner()
    )
}
