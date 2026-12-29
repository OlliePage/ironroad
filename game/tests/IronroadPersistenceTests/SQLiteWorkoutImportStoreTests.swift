import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

private let importConnectionDate = Date(timeIntervalSince1970: 1_700_000_000)

@Suite("SQLite durable workout discovery")
struct SQLiteWorkoutImportStoreTests {
    @Test("Connection, partial scan and bootstrap choice survive SQLite reopen")
    func restartPreservesConnectionAndScan() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("db.sqlite").path
        let pages = [try [workout("older", -100), workout("ongoing", 1)], try [workout("newest", -10)]]
        do {
            let store = SQLiteWorkoutImportStore(database: try IronroadDatabase(path: path))
            _ = try await store.connect(at: importConnectionDate, for: .owner)
            let first = try await store.acceptPage(pages[0], page: 1, pageCount: 2, advancing: true, observedAt: instant(10), for: .owner)
            #expect(first.nextPage == 2)
            #expect(first.candidate?.workoutID == "older")
            #expect(first.lastCompletedSourceCheckAt == nil)
        }
        let database = try IronroadDatabase(path: path)
        let store = SQLiteWorkoutImportStore(database: database)
        let resumed = try await store.connect(at: instant(100), for: .owner)
        #expect(resumed.connectedAt == importConnectionDate)
        #expect(resumed.nextPage == 2)
        #expect(try await store.pending(limit: 10, for: .owner).map(\.workoutID) == ["ongoing"])
        let firstScan = try await store.acceptPage(pages[1], page: 2, pageCount: 2, advancing: true, observedAt: instant(20), for: .owner)
        #expect(firstScan.nextPage == 1)
        #expect(firstScan.candidate == nil)
        #expect(firstScan.scanFingerprint == nil)
        #expect(firstScan.previousBootstrapFingerprint != nil)
        let ready = try await scan(store, pages: pages, at: instant(30))
        #expect(ready.bootstrapReady)
        #expect(ready.candidate?.workoutID == "newest")
        let fingerprint = try #require(ready.scanFingerprint)
        let completed = try await store.completeBootstrap(candidate: ready.candidate, fingerprint: fingerprint, at: instant(40), for: .owner)
        let beforeRetry = try await importSnapshot(database)
        #expect(try await store.completeBootstrap(candidate: ready.candidate, fingerprint: fingerprint, at: instant(50), for: .owner) == completed)
        #expect(try await importSnapshot(database) == beforeRetry)
        let reopened = SQLiteWorkoutImportStore(database: try IronroadDatabase(path: path))
        #expect(try await reopened.state(for: .owner) == completed)
        #expect(completed.nextPage == 1)
        #expect(completed.scanFingerprint == nil)
        #expect(try await reopened.pending(limit: 10, for: .owner).map(\.workoutID) == ["newest", "ongoing"])
    }

    @Test("Only two matching scans make bootstrap ready, with deterministic max selection")
    func matchingScansAndCandidateCAS() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutImportStore(database: database)
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        let first = try await scan(store, pages: [[workout("first", -20)]])
        #expect(!first.bootstrapReady)
        let changed = try [workout("z", -10), workout("old", -30), workout("a", -10)]
        let second = try await scan(store, pages: [changed], at: instant(20))
        #expect(!second.bootstrapReady)
        #expect(second.previousBootstrapFingerprint != first.previousBootstrapFingerprint)
        let ready = try await scan(store, pages: [Array(changed.reversed())], at: instant(30))
        #expect(ready.bootstrapReady)
        #expect(ready.candidate?.workoutID == "z")
        #expect(ready.scanFingerprint == second.previousBootstrapFingerprint)
        #expect(try await store.pending(limit: 10, for: .owner).isEmpty)
        let before = try await importSnapshot(database)
        await #expect(throws: WorkoutImportError.staleBootstrap) {
            _ = try await store.completeBootstrap(candidate: ready.candidate, fingerprint: String(repeating: "0", count: 64), at: instant(40), for: .owner)
        }
        await #expect(throws: WorkoutImportError.staleBootstrap) {
            _ = try await store.completeBootstrap(candidate: workout("a", -10), fingerprint: try #require(ready.scanFingerprint), at: instant(40), for: .owner)
        }
        #expect(try await importSnapshot(database) == before)
    }

    @Test("The bootstrap window includes both boundaries and excludes older history", arguments: [
        (-14.0 * 86_400, true), (-14.0 * 86_400 - 1, false), (0.0, true)
    ])
    func bootstrapBoundaries(offset: Double, eligible: Bool) async throws {
        let store = SQLiteWorkoutImportStore(database: try IronroadDatabase.inMemory())
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        let pages = try [[workout("boundary", offset)]]
        _ = try await scan(store, pages: pages)
        let ready = try await scan(store, pages: pages, at: instant(20))
        #expect(ready.candidate?.workoutID == (eligible ? "boundary" : nil))
        let completed = try await store.completeBootstrap(candidate: ready.candidate, fingerprint: try #require(ready.scanFingerprint), at: instant(30), for: .owner)
        #expect(completed.bootstrapWorkoutID == (eligible ? "boundary" : nil))
        #expect(try await store.pending(limit: 10, for: .owner).count == (eligible ? 1 : 0))
    }

    @Test("Two explicit empty scans complete bootstrap without an award")
    func emptyBootstrap() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutImportStore(database: database)
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        for offset in [10.0, 20.0] {
            _ = try await store.acceptPage([], page: 1, pageCount: 0, advancing: true, observedAt: instant(offset), for: .owner)
        }
        let ready = try #require(try await store.state(for: .owner))
        #expect(ready.bootstrapReady)
        #expect(ready.candidate == nil)
        let completed = try await store.completeBootstrap(candidate: nil, fingerprint: try #require(ready.scanFingerprint), at: instant(30), for: .owner)
        #expect(completed.bootstrapCompletedAt == instant(30))
        #expect(completed.bootstrapWorkoutID == nil)
        #expect(try await store.pending(limit: 10, for: .owner).isEmpty)
        #expect(try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_award") } == 0)
    }

    @Test("A head-only probe queues new arrivals without changing deeper scan state")
    func headOnlyPreservesScan() async throws {
        let store = SQLiteWorkoutImportStore(database: try IronroadDatabase.inMemory())
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        let before = try await store.acceptPage([workout("candidate", -100)], page: 1, pageCount: 3, advancing: true, observedAt: instant(10), for: .owner)
        let head = try await store.acceptPage([workout("ignored-candidate", -1), workout("new", 2)], page: 1, pageCount: 5, advancing: false, observedAt: instant(20), for: .owner)
        #expect(head.nextPage == before.nextPage)
        #expect(head.candidate == before.candidate)
        #expect(head.scanFingerprint == before.scanFingerprint)
        #expect(head.previousBootstrapFingerprint == before.previousBootstrapFingerprint)
        #expect(head.lastSourceContactAt == instant(20))
        #expect(head.lastCompletedSourceCheckAt == nil)
        #expect(try await store.pending(limit: 10, for: .owner).map(\.workoutID) == ["new"])
    }

    @Test("Future workouts wait for a later observation without importing older history")
    func futureWorkoutWaits() async throws {
        let store = SQLiteWorkoutImportStore(database: try IronroadDatabase.inMemory())
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        let pages = try [[workout("too-old", -15 * 86_400), workout("future", 100), workout("now", 0)]]
        _ = try await scan(store, pages: pages)
        #expect(try await store.pending(limit: 10, for: .owner).map(\.workoutID) == ["now"])
        _ = try await scan(store, pages: pages, at: instant(101))
        #expect(try await store.pending(limit: 10, for: .owner).map(\.workoutID) == ["now", "future"])
    }

    @Test("Page failure rolls queued IDs and all scan facts back together")
    func pageTransactionRollback() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutImportStore(database: database)
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        let before = try await importSnapshot(database)
        let failing = SQLiteWorkoutImportStore(database: database, failpoint: .afterPageQueueWrite)
        await #expect(throws: WorkoutImportError.injectedPageFailure) {
            _ = try await failing.acceptPage([workout("new", 1)], page: 1, pageCount: 2, advancing: true, observedAt: instant(10), for: .owner)
        }
        #expect(try await importSnapshot(database) == before)
        _ = try await store.acceptPage([workout("new", 1)], page: 1, pageCount: 2, advancing: true, observedAt: instant(10), for: .owner)
        #expect(try await store.pending(limit: 10, for: .owner).map(\.workoutID) == ["new"])
    }

    @Test("Bootstrap failure leaves its ready candidate and digest retryable")
    func bootstrapTransactionRollback() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutImportStore(database: database)
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        let pages = try [[workout("old", -1)]]
        _ = try await scan(store, pages: pages)
        let ready = try await scan(store, pages: pages, at: instant(20))
        let before = try await importSnapshot(database)
        let failing = SQLiteWorkoutImportStore(database: database, failpoint: .afterBootstrapQueueWrite)
        let fingerprint = try #require(ready.scanFingerprint)
        await #expect(throws: WorkoutImportError.injectedPageFailure) {
            _ = try await failing.completeBootstrap(candidate: ready.candidate, fingerprint: fingerprint, at: instant(30), for: .owner)
        }
        #expect(try await importSnapshot(database) == before)
        _ = try await store.completeBootstrap(candidate: ready.candidate, fingerprint: fingerprint, at: instant(30), for: .owner)
        #expect(try await store.pending(limit: 10, for: .owner).map(\.workoutID) == ["old"])
    }
    @Test("Pending reads are ordered, capped and recover orphaned handoffs")
    func boundedQueueAndOrphanRecovery() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutImportStore(database: database, constants: WorkoutImportConstants(maximumSourceJobsInFlight: 2))
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        let page = try [workout("c", 2), workout("b", 1), workout("a", 1)]
        _ = try await scan(store, pages: [page])
        #expect(try await store.pending(limit: 100, for: .owner).map(\.workoutID) == ["a", "b"])
        #expect(try await store.pending(limit: -1, for: .owner).isEmpty)
        #expect(try await store.pending(limit: 0, for: .owner).isEmpty)
        try await store.markSubmitted(workoutID: "a", at: instant(20), for: .owner)
        #expect(try await store.pending(limit: 1, for: .owner).map(\.workoutID) == ["a"], "A handoff marker without an ingest row must be recoverable")
        let ledger = SQLiteIngestLedger(database: database, user: .owner)
        _ = try await ledger.claim(workoutID: "a")
        _ = try await ledger.claim(workoutID: "b")
        try await ledger.markFailed(workoutID: "b", error: "processor failure")
        #expect(try await store.pending(limit: 100, for: .owner).map(\.workoutID) == ["c"])
        let queuedRows = try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_import_queue") }
        #expect(queuedRows == 3, "Handoff does not delete durable discoveries")
    }

    @Test("Status uses owned ingest aggregates without double-counting queued IDs")
    func truthfulScopedStatus() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutImportStore(database: database)
        let other = try UserID("other-import")
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        _ = try await store.connect(at: instant(-100), for: other)
        let ids = ["queued", "orphan", "queue-flight", "queue-failed", "queue-completed"]
        _ = try await scan(store, pages: [try ids.map { try workout($0, 1) }])
        try await store.markSubmitted(workoutID: "orphan", at: instant(20), for: .owner)
        let own = SQLiteIngestLedger(database: database, now: { instant(50) }, user: .owner)
        for id in ["queue-flight", "queue-failed", "queue-completed", "webhook-flight", "webhook-completed"] {
            _ = try await own.claim(workoutID: id)
        }
        try await own.markFailed(workoutID: "queue-failed", error: "private processor error")
        try await own.markCompleted(workoutID: "queue-completed")
        let laterLedger = SQLiteIngestLedger(database: database, now: { instant(60) }, user: .owner)
        try await laterLedger.markCompleted(workoutID: "webhook-completed")
        let foreign = SQLiteIngestLedger(database: database, now: { instant(500) }, user: other)
        _ = try await foreign.claim(workoutID: "foreign-completed")
        try await foreign.markCompleted(workoutID: "foreign-completed")
        _ = try await scan(store, pages: [[workout("foreign-queue", 1)]], for: other)

        let status = try await store.status(configured: true, for: .owner)
        #expect(status.queuedCount == 2)
        #expect(status.processingCount == 2)
        #expect(status.failedCount == 1)
        #expect(status.lastSuccessfulImportAt == instant(60))
        #expect(status.lastSourceContactAt == instant(10))
        #expect(status.lastCompletedSourceCheckAt == instant(10))
        #expect(status.connectedAt == importConnectionDate)
        #expect(status.bootstrapCompletedAt == nil)
        #expect(status.scanPending)
        let disabled = try await store.status(configured: false, for: .owner)
        #expect(!disabled.configured && !disabled.scanPending)
        #expect(disabled.lastSuccessfulImportAt == status.lastSuccessfulImportAt)
        let foreignStatus = try await store.status(configured: true, for: other)
        #expect(foreignStatus.queuedCount == 1)
        #expect(foreignStatus.processingCount == 0)
        #expect(foreignStatus.failedCount == 0)
        #expect(foreignStatus.lastSuccessfulImportAt == instant(500))
    }

    @Test("Source success cannot clear a pending handoff error")
    func errorClearingTracksItsOwner() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutImportStore(database: database)
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        try await store.recordFailure(.sourceUnavailable, for: .owner)
        var state = try await store.acceptPage([workout("new", 1)], page: 1, pageCount: 2, advancing: true, observedAt: instant(10), for: .owner)
        #expect(state.failureCode == nil)
        try await store.recordFailure(.handoffFailed, for: .owner)
        state = try await store.acceptPage([], page: 1, pageCount: 2, advancing: false, observedAt: instant(20), for: .owner)
        #expect(state.failureCode == .handoffFailed)
        _ = try await SQLiteIngestLedger(database: database, user: .owner).claim(workoutID: "new")
        try await store.markSubmitted(workoutID: "new", at: instant(30), for: .owner)
        #expect(try await store.state(for: .owner)?.failureCode == nil)
        #expect(try await store.state(for: .owner)?.lastCompletedSourceCheckAt == nil)
    }

    @Test("A lost queue acknowledgement cannot leave a handoff error after ingest owns the job", arguments: ["inFlight", "failed", "completed"])
    func lostAcknowledgementReconcilesFromIngest(ingestState: String) async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutImportStore(database: database)
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        _ = try await scan(store, pages: [[workout("accepted", 1)]])
        let ledger = SQLiteIngestLedger(database: database, user: .owner)
        _ = try await ledger.claim(workoutID: "accepted")
        if ingestState == "failed" { try await ledger.markFailed(workoutID: "accepted", error: "processor failed") }
        if ingestState == "completed" { try await ledger.markCompleted(workoutID: "accepted") }
        try await database.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER fail_import_ack BEFORE UPDATE ON workout_import_queue
                BEGIN SELECT RAISE(ABORT, 'lost acknowledgement'); END
                """)
        }
        await #expect(throws: DatabaseError.self) {
            try await store.markSubmitted(workoutID: "accepted", at: instant(20), for: .owner)
        }
        try await store.recordFailure(.handoffFailed, for: .owner)
        #expect(try await store.pending(limit: 10, for: .owner).isEmpty)
        let status = try await store.status(configured: true, for: .owner)
        #expect(status.failureCode == nil)
        #expect(status.queuedCount == 0)
        #expect(status.failedCount == (ingestState == "failed" ? 1 : 0))
        _ = try await store.acceptPage([], page: 1, pageCount: 1, advancing: false, observedAt: instant(30), for: .owner)
        #expect(try await store.state(for: .owner)?.failureCode == nil)
    }

    @Test("One successful handoff cannot clear another still-unowned queue failure")
    func unownedQueueKeepsHandoffError() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutImportStore(database: database)
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        _ = try await scan(store, pages: [[workout("accepted", 1), workout("waiting", 2)]])
        try await store.recordFailure(.handoffFailed, for: .owner)
        let ledger = SQLiteIngestLedger(database: database, user: .owner)
        _ = try await ledger.claim(workoutID: "accepted")
        try await store.markSubmitted(workoutID: "accepted", at: instant(20), for: .owner)
        #expect(try await store.state(for: .owner)?.failureCode == .handoffFailed)
        _ = try await store.acceptPage([], page: 1, pageCount: 1, advancing: false, observedAt: instant(30), for: .owner)
        #expect(try await store.status(configured: true, for: .owner).failureCode == .handoffFailed)
        _ = try await ledger.claim(workoutID: "waiting")
        try await store.markSubmitted(workoutID: "waiting", at: instant(40), for: .owner)
        #expect(try await store.state(for: .owner)?.failureCode == nil)
        try await store.recordFailure(.sourceUnavailable, for: .owner)
        try await store.markSubmitted(workoutID: "waiting", at: instant(50), for: .owner)
        #expect(try await store.state(for: .owner)?.failureCode == .sourceUnavailable)
    }

    @Test("Cancelled mutation calls preserve all durable scan state", arguments: ["restartBootstrap", "restartScan", "markSubmitted", "recordFailure", "connect"])
    func cancelledMutationsDoNotWrite(operation: String) async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutImportStore(database: database)
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        _ = try await store.acceptPage([workout("new", 1)], page: 1, pageCount: 3, advancing: true, observedAt: instant(10), for: .owner)
        let before = try await importSnapshot(database)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            switch operation {
            case "restartBootstrap": try await store.restartBootstrap(for: .owner)
            case "restartScan": try await store.restartScan(for: .owner)
            case "markSubmitted": try await store.markSubmitted(workoutID: "new", at: instant(20), for: .owner)
            case "recordFailure": try await store.recordFailure(.sourceUnavailable, for: .owner)
            default: _ = try await store.connect(at: instant(20), for: try UserID("new-connection"))
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try await importSnapshot(database) == before)
    }

    @Test("Restarting bootstrap clears stale candidate evidence but preserves ongoing queue")
    func restartSelectionPreservesQueuedWork() async throws {
        let store = SQLiteWorkoutImportStore(database: try IronroadDatabase.inMemory())
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        let pages = try [[workout("candidate", -1), workout("ongoing", 1)]]
        _ = try await scan(store, pages: pages)
        _ = try await scan(store, pages: pages, at: instant(20))
        try await store.restartBootstrap(for: .owner)
        let reset = try #require(try await store.state(for: .owner))
        #expect(reset.candidate == nil && reset.scanFingerprint == nil && reset.previousBootstrapFingerprint == nil)
        #expect(!reset.bootstrapReady && reset.bootstrapCompletedAt == nil)
        #expect(reset.nextPage == 1)
        #expect(try await store.pending(limit: 10, for: .owner).map(\.workoutID) == ["ongoing"])
        _ = try await store.acceptPage([], page: 1, pageCount: 3, advancing: true, observedAt: instant(30), for: .owner)
        try await store.restartScan(for: .owner)
        let restarted = try #require(try await store.state(for: .owner))
        #expect(restarted.nextPage == 1 && restarted.scanFingerprint == nil)
        #expect(restarted.lastCompletedSourceCheckAt == instant(20))
    }

    @Test("Invalid and stale pages leave connection, queue and cursor unchanged")
    func invalidAndStalePagesAreAtomic() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutImportStore(database: database)
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        let before = try await importSnapshot(database)
        for (page, count) in [(0, 1), (1, -1), (2, 1)] {
            await #expect(throws: WorkoutImportError.invalidSourcePage) {
                _ = try await store.acceptPage([], page: page, pageCount: count, advancing: true, observedAt: instant(10), for: .owner)
            }
        }
        await #expect(throws: WorkoutImportError.stalePage) {
            _ = try await store.acceptPage([], page: 2, pageCount: 3, advancing: true, observedAt: instant(10), for: .owner)
        }
        await #expect(throws: WorkoutImportError.invalidSourcePage) {
            _ = try await store.acceptPage([workout("duplicate", 1), workout("duplicate", 1)], page: 1, pageCount: 1, advancing: true, observedAt: instant(10), for: .owner)
        }
        let invalid = try JSONDecoder().decode(DiscoveredWorkout.self, from: Data(#"{"workoutID":"","endedAt":0}"#.utf8))
        await #expect(throws: WorkoutImportError.invalidWorkout) {
            _ = try await store.acceptPage([invalid], page: 1, pageCount: 1, advancing: true, observedAt: instant(10), for: .owner)
        }
        #expect(try await importSnapshot(database) == before)
    }

    @Test("A cancelled source page cannot commit discovery state")
    func cancelledPageDoesNotWrite() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutImportStore(database: database)
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        let before = try await importSnapshot(database)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await store.acceptPage([workout("new", 1)], page: 1, pageCount: 1, advancing: true, observedAt: instant(10), for: .owner)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try await importSnapshot(database) == before)
    }

    @Test("Foreign queue and bootstrap writes do not change the other user's state")
    func mutationsAreUserScoped() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutImportStore(database: database)
        let other = try UserID("other-import")
        _ = try await store.connect(at: importConnectionDate, for: .owner)
        _ = try await store.connect(at: importConnectionDate, for: other)
        _ = try await scan(store, pages: [[workout("owned", 1)]])
        let before = try await store.state(for: .owner)
        await #expect(throws: WorkoutImportError.invalidStoredState) {
            try await store.markSubmitted(workoutID: "owned", at: instant(20), for: other)
        }
        try await store.recordFailure(.sourceUnavailable, for: other)
        try await store.restartBootstrap(for: other)
        #expect(try await store.state(for: .owner) == before)
        #expect(try await store.pending(limit: 10, for: other).isEmpty)
        let missing = try UserID("never-connected")
        #expect(try await store.state(for: missing) == nil)
        await #expect(throws: WorkoutImportError.connectionMissing) {
            _ = try await store.acceptPage([], page: 1, pageCount: 0, advancing: true, observedAt: instant(10), for: missing)
        }
    }
}

private func instant(_ offset: TimeInterval) -> Date { importConnectionDate.addingTimeInterval(offset) }

private func workout(_ id: String, _ offset: TimeInterval) throws -> DiscoveredWorkout {
    try DiscoveredWorkout(workoutID: id, endedAt: instant(offset))
}

private func scan(
    _ store: SQLiteWorkoutImportStore, pages: [[DiscoveredWorkout]], at date: Date = instant(10), for user: UserID = .owner
) async throws -> WorkoutImportState {
    var state: WorkoutImportState?
    for (index, page) in pages.enumerated() {
        state = try await store.acceptPage(page, page: index + 1, pageCount: pages.count, advancing: true, observedAt: date, for: user)
    }
    return try #require(state)
}

private func importSnapshot(_ database: IronroadDatabase) async throws -> [String: [SQLiteTestRowSnapshot]] {
    try await database.writer.read { db in
        try Dictionary(uniqueKeysWithValues: [
            "workout_import_state", "workout_import_queue", "ingest", "xp_award", "xp_event"
        ].map { table in (table, try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY rowid")) })
    }
}
