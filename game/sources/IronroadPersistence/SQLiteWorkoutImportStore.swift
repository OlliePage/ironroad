import Foundation
import GRDB
import IronroadCore
import IronroadServer

enum SQLiteWorkoutImportFailpoint: Sendable, Equatable {
    case none, afterPageQueueWrite, afterBootstrapQueueWrite
}

/// Discovery records source identities, never XP. Each accepted page and its
/// cursor share one transaction; the ingest ledger owns processing thereafter.
public struct SQLiteWorkoutImportStore: WorkoutImportStore {
    private let database: IronroadDatabase
    private let constants: WorkoutImportConstants
    private let failpoint: SQLiteWorkoutImportFailpoint

    public init(database: IronroadDatabase, constants: WorkoutImportConstants = .default) {
        self.init(database: database, constants: constants, failpoint: .none)
    }

    init(
        database: IronroadDatabase,
        constants: WorkoutImportConstants = .default,
        failpoint: SQLiteWorkoutImportFailpoint
    ) {
        self.database = database
        self.constants = constants
        self.failpoint = failpoint
    }

    public func connect(at date: Date, for user: UserID) async throws -> WorkoutImportState {
        try Task.checkCancellation()
        try validateImportDate(date)
        return try await database.writer.write { db in
            try Task.checkCancellation()
            try db.execute(
                sql: """
                    INSERT INTO workout_import_state (user_id, connected_at)
                    VALUES (?, ?) ON CONFLICT(user_id) DO NOTHING
                    """,
                arguments: [user.rawValue, date.timeIntervalSince1970]
            )
            let state = try requireImportState(in: db, for: user)
            try Task.checkCancellation()
            return state
        }
    }

    public func state(for user: UserID) async throws -> WorkoutImportState? {
        try await database.writer.read { db in try readImportState(in: db, for: user) }
    }

    public func acceptPage(
        _ workouts: [DiscoveredWorkout], page: Int, pageCount: Int,
        advancing: Bool, observedAt: Date, for user: UserID
    ) async throws -> WorkoutImportState {
        try Task.checkCancellation()
        try validateImportPage(workouts, page: page, pageCount: pageCount, pageSize: constants.pageSize)
        try validateImportDate(observedAt)
        return try await database.writer.write { db in
            try Task.checkCancellation()
            var state = try requireImportState(in: db, for: user)
            guard observedAt >= state.connectedAt else { throw WorkoutImportError.invalidSourcePage }
            if advancing {
                guard page == state.nextPage,
                      !state.bootstrapReady else { throw WorkoutImportError.stalePage }
            } else {
                guard page == 1 else { throw WorkoutImportError.stalePage }
            }

            for workout in workouts where workout.endedAt >= state.connectedAt && workout.endedAt <= observedAt {
                try enqueueImport(workout, at: observedAt, in: db, for: user)
            }
            if failpoint == .afterPageQueueWrite { throw WorkoutImportError.injectedPageFailure }

            state.lastSourceContactAt = laterImportDate(state.lastSourceContactAt, observedAt)
            if state.failureCode == .handoffFailed {
                if try !hasUnownedImports(in: db, for: user) { state.failureCode = nil }
            } else {
                state.failureCode = nil
            }
            if advancing {
                let fingerprint = importFingerprint(
                    previous: state.scanFingerprint, workouts: workouts, page: page, pageCount: pageCount
                )
                state.scanFingerprint = fingerprint
                if state.bootstrapCompletedAt == nil {
                    let earliest = state.connectedAt.addingTimeInterval(-constants.bootstrapLookbackSeconds)
                    for workout in workouts where workout.endedAt >= earliest && workout.endedAt <= state.connectedAt {
                        if state.candidate.map({ DiscoveredWorkout.ordered($0, workout) }) ?? true {
                            state.candidate = workout
                        }
                    }
                }

                if pageCount == 0 || page == pageCount {
                    state.lastCompletedSourceCheckAt = laterImportDate(state.lastCompletedSourceCheckAt, observedAt)
                    state.nextPage = 1
                    if state.bootstrapCompletedAt == nil {
                        if state.previousBootstrapFingerprint == fingerprint {
                            state.bootstrapReady = true
                        } else {
                            state.previousBootstrapFingerprint = fingerprint
                            state.scanFingerprint = nil
                            state.candidate = nil
                        }
                    } else {
                        state.scanFingerprint = nil
                    }
                } else {
                    // page < pageCount, so this increment cannot overflow Int.
                    state.nextPage = page + 1
                }
            }
            try writeImportState(state, in: db, for: user)
            try Task.checkCancellation()
            return state
        }
    }

    public func completeBootstrap(
        candidate: DiscoveredWorkout?, fingerprint: String, at date: Date, for user: UserID
    ) async throws -> WorkoutImportState {
        try Task.checkCancellation()
        try validateImportDate(date)
        return try await database.writer.write { db in
            try Task.checkCancellation()
            var state = try requireImportState(in: db, for: user)
            if state.bootstrapCompletedAt != nil {
                guard state.candidate == candidate,
                      state.bootstrapWorkoutID == candidate?.workoutID,
                      state.previousBootstrapFingerprint == fingerprint else {
                    throw WorkoutImportError.staleBootstrap
                }
                return state
            }
            guard state.bootstrapReady, state.candidate == candidate,
                  state.scanFingerprint == fingerprint,
                  state.previousBootstrapFingerprint == fingerprint,
                  date >= state.connectedAt else { throw WorkoutImportError.staleBootstrap }
            if let candidate {
                _ = try DiscoveredWorkout(workoutID: candidate.workoutID, endedAt: candidate.endedAt)
                guard candidate.endedAt >= state.connectedAt.addingTimeInterval(-constants.bootstrapLookbackSeconds),
                      candidate.endedAt <= state.connectedAt else { throw WorkoutImportError.staleBootstrap }
                try enqueueImport(candidate, at: date, in: db, for: user)
            }
            if failpoint == .afterBootstrapQueueWrite { throw WorkoutImportError.injectedPageFailure }
            state.bootstrapCompletedAt = date
            state.bootstrapWorkoutID = candidate?.workoutID
            state.bootstrapReady = false
            state.nextPage = 1
            state.scanFingerprint = nil
            try writeImportState(state, in: db, for: user)
            try Task.checkCancellation()
            return state
        }
    }

    public func restartBootstrap(for user: UserID) async throws {
        try Task.checkCancellation()
        try await database.writer.write { db in
            try Task.checkCancellation()
            var state = try requireImportState(in: db, for: user)
            guard state.bootstrapCompletedAt == nil else { return }
            state.candidate = nil
            state.nextPage = 1
            state.scanFingerprint = nil
            state.previousBootstrapFingerprint = nil
            state.bootstrapReady = false
            try writeImportState(state, in: db, for: user)
            try Task.checkCancellation()
        }
    }

    public func restartScan(for user: UserID) async throws {
        try Task.checkCancellation()
        try await database.writer.write { db in
            try Task.checkCancellation()
            var state = try requireImportState(in: db, for: user)
            state.nextPage = 1
            state.scanFingerprint = nil
            state.bootstrapReady = false
            if state.bootstrapCompletedAt == nil { state.candidate = nil }
            try writeImportState(state, in: db, for: user)
            try Task.checkCancellation()
        }
    }

    public func pending(limit: Int, for user: UserID) async throws -> [DiscoveredWorkout] {
        guard limit > 0 else { return [] }
        let boundedLimit = min(limit, constants.maximumSourceJobsInFlight)
        return try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT queue.workout_id, queue.ended_at
                    FROM workout_import_queue queue
                    LEFT JOIN ingest ON ingest.workout_id = queue.workout_id AND ingest.user_id = queue.user_id
                    WHERE queue.user_id = ? AND ingest.workout_id IS NULL
                    ORDER BY queue.ended_at, queue.workout_id LIMIT ?
                    """,
                arguments: [user.rawValue, boundedLimit]
            ).map { row in
                try DiscoveredWorkout(workoutID: row["workout_id"], endedAt: Date(timeIntervalSince1970: row["ended_at"]))
            }
        }
    }

    public func markSubmitted(workoutID: String, at date: Date, for user: UserID) async throws {
        try Task.checkCancellation()
        try validateImportDate(date)
        try await database.writer.write { db in
            try Task.checkCancellation()
            try db.execute(
                sql: """
                    UPDATE workout_import_queue SET submitted_at = COALESCE(submitted_at, ?)
                    WHERE user_id = ? AND workout_id = ?
                    """,
                arguments: [date.timeIntervalSince1970, user.rawValue, workoutID]
            )
            guard db.changesCount == 1 else { throw WorkoutImportError.invalidStoredState }
            if try !hasUnownedImports(in: db, for: user) {
                try db.execute(
                    sql: "UPDATE workout_import_state SET failure_code = NULL WHERE user_id = ? AND failure_code = ?",
                    arguments: [user.rawValue, WorkoutSyncPayload.FailureCode.handoffFailed.rawValue]
                )
            }
            try Task.checkCancellation()
        }
    }

    public func recordFailure(_ failure: WorkoutSyncPayload.FailureCode, for user: UserID) async throws {
        try Task.checkCancellation()
        try await database.writer.write { db in
            try Task.checkCancellation()
            _ = try requireImportState(in: db, for: user)
            try db.execute(
                sql: "UPDATE workout_import_state SET failure_code = ? WHERE user_id = ?",
                arguments: [failure.rawValue, user.rawValue]
            )
            try Task.checkCancellation()
        }
    }

    public func status(configured: Bool, for user: UserID) async throws -> WorkoutSyncPayload {
        try await database.writer.read { db in
            let state = try readImportState(in: db, for: user)
            let counts = try Row.fetchOne(
                db,
                sql: """
                    SELECT COUNT(CASE WHEN state = 'inFlight' THEN 1 END) AS processing,
                           COUNT(CASE WHEN state = 'failed' AND error IS NOT ? THEN 1 END) AS failed,
                           COUNT(CASE WHEN state NOT IN ('inFlight', 'failed', 'completed') THEN 1 END) AS invalid,
                           MAX(CASE WHEN state = 'completed' AND workout_id NOT LIKE '\(LoggedWorkouts.idPrefix)%'
                               THEN since END) AS last_completed
                    FROM ingest WHERE user_id = ?
                    """,
                // One that waits for its player's weight has not failed.
                arguments: [IngestStatus.needsWeight, user.rawValue]
            )
            guard let counts, (counts["invalid"] as Int) == 0 else { throw WorkoutImportError.invalidStoredState }
            let queued = try Int.fetchOne(
                db,
                sql: """
                    SELECT COUNT(*) FROM workout_import_queue queue
                    LEFT JOIN ingest ON ingest.workout_id = queue.workout_id AND ingest.user_id = queue.user_id
                    WHERE queue.user_id = ? AND ingest.workout_id IS NULL
                    """,
                arguments: [user.rawValue]
            ) ?? 0
            let successfulAt = try importDate(counts["last_completed"] as Double?)
            return WorkoutSyncPayload(
                configured: configured,
                connectedAt: state?.connectedAt,
                bootstrapCompletedAt: state?.bootstrapCompletedAt,
                bootstrapWorkoutID: state?.bootstrapWorkoutID,
                lastSourceContactAt: state?.lastSourceContactAt,
                lastCompletedSourceCheckAt: state?.lastCompletedSourceCheckAt,
                lastSuccessfulImportAt: successfulAt,
                queuedCount: queued,
                processingCount: counts["processing"],
                failedCount: counts["failed"],
                scanPending: configured && (state.map {
                    $0.bootstrapCompletedAt == nil || $0.nextPage > 1 || $0.scanFingerprint != nil
                } ?? true),
                // A durable ingest claim proves handoff even when writing
                // submitted_at failed. Keep GET read-only; the next accepted
                // source page also clears this obsolete stored error.
                failureCode: state?.failureCode == .handoffFailed && queued == 0 ? nil : state?.failureCode
            )
        }
    }
}

private func hasUnownedImports(in db: Database, for user: UserID) throws -> Bool {
    try Bool.fetchOne(
        db,
        sql: """
            SELECT EXISTS (
                SELECT 1 FROM workout_import_queue queue
                LEFT JOIN ingest ON ingest.workout_id = queue.workout_id AND ingest.user_id = queue.user_id
                WHERE queue.user_id = ? AND ingest.workout_id IS NULL
            )
            """,
        arguments: [user.rawValue]
    ) ?? false
}

private func validateImportPage(
    _ workouts: [DiscoveredWorkout], page: Int, pageCount: Int, pageSize: Int
) throws {
    guard page > 0, pageCount >= 0, workouts.count <= pageSize,
          page <= pageCount || (page == 1 && pageCount == 0 && workouts.isEmpty),
          Set(workouts.map(\.workoutID)).count == workouts.count else {
        throw WorkoutImportError.invalidSourcePage
    }
    // Codable's synthesized initializer is not the validated source initializer.
    for workout in workouts {
        _ = try DiscoveredWorkout(workoutID: workout.workoutID, endedAt: workout.endedAt)
    }
}

private func validateImportDate(_ date: Date) throws {
    guard date.timeIntervalSince1970.isFinite else { throw WorkoutImportError.invalidStoredState }
}

private func importDate(_ timestamp: Double?) throws -> Date? {
    guard let timestamp else { return nil }
    guard timestamp.isFinite else { throw WorkoutImportError.invalidStoredState }
    return Date(timeIntervalSince1970: timestamp)
}

private func laterImportDate(_ previous: Date?, _ next: Date) -> Date {
    previous.map { max($0, next) } ?? next
}

private func readImportState(in db: Database, for user: UserID) throws -> WorkoutImportState? {
    guard let row = try Row.fetchOne(
        db, sql: "SELECT * FROM workout_import_state WHERE user_id = ?", arguments: [user.rawValue]
    ) else { return nil }
    guard let connected: Double = row["connected_at"], connected.isFinite,
          let nextPage: Int = row["next_page"], nextPage >= 1,
          let ready: Int = row["bootstrap_ready"], (0...1).contains(ready) else {
        throw WorkoutImportError.invalidStoredState
    }
    let candidateID: String? = row["candidate_workout_id"]
    let candidateDate = try importDate(row["candidate_ended_at"] as Double?)
    let candidate: DiscoveredWorkout?
    switch (candidateID, candidateDate) {
    case (.none, .none): candidate = nil
    case let (.some(id), .some(date)):
        candidate = try DiscoveredWorkout(workoutID: id, endedAt: date)
    default: throw WorkoutImportError.invalidStoredState
    }
    let fingerprint: String? = row["scan_fingerprint"]
    let previousFingerprint: String? = row["previous_bootstrap_fingerprint"]
    for value in [fingerprint, previousFingerprint].compactMap({ $0 }) {
        guard value.utf8.count == 64,
              value.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw WorkoutImportError.invalidStoredState
        }
    }
    let completed = try importDate(row["bootstrap_completed_at"] as Double?)
    if ready == 1 {
        guard completed == nil, nextPage == 1, fingerprint != nil,
              fingerprint == previousFingerprint else { throw WorkoutImportError.invalidStoredState }
    }
    let failure: WorkoutSyncPayload.FailureCode?
    if let raw: String = row["failure_code"] {
        guard let parsed = WorkoutSyncPayload.FailureCode(rawValue: raw) else {
            throw WorkoutImportError.invalidStoredState
        }
        failure = parsed
    } else {
        failure = nil
    }
    return WorkoutImportState(
        connectedAt: Date(timeIntervalSince1970: connected),
        bootstrapCompletedAt: completed,
        bootstrapWorkoutID: row["bootstrap_workout_id"],
        candidate: candidate,
        nextPage: nextPage,
        scanFingerprint: fingerprint,
        previousBootstrapFingerprint: previousFingerprint,
        bootstrapReady: ready == 1,
        lastSourceContactAt: try importDate(row["last_source_contact_at"] as Double?),
        lastCompletedSourceCheckAt: try importDate(row["last_completed_source_check_at"] as Double?),
        failureCode: failure
    )
}

private func requireImportState(in db: Database, for user: UserID) throws -> WorkoutImportState {
    guard let state = try readImportState(in: db, for: user) else { throw WorkoutImportError.connectionMissing }
    return state
}

private func writeImportState(_ state: WorkoutImportState, in db: Database, for user: UserID) throws {
    try db.execute(
        sql: """
            UPDATE workout_import_state SET
                bootstrap_completed_at = ?, bootstrap_workout_id = ?,
                candidate_workout_id = ?, candidate_ended_at = ?, next_page = ?,
                scan_fingerprint = ?, previous_bootstrap_fingerprint = ?, bootstrap_ready = ?,
                last_source_contact_at = ?, last_completed_source_check_at = ?, failure_code = ?
            WHERE user_id = ?
            """,
        arguments: [
            state.bootstrapCompletedAt?.timeIntervalSince1970, state.bootstrapWorkoutID,
            state.candidate?.workoutID, state.candidate?.endedAt.timeIntervalSince1970, state.nextPage,
            state.scanFingerprint, state.previousBootstrapFingerprint, state.bootstrapReady ? 1 : 0,
            state.lastSourceContactAt?.timeIntervalSince1970, state.lastCompletedSourceCheckAt?.timeIntervalSince1970,
            state.failureCode?.rawValue, user.rawValue
        ]
    )
    guard db.changesCount == 1 else { throw WorkoutImportError.connectionMissing }
}

private func enqueueImport(_ workout: DiscoveredWorkout, at date: Date, in db: Database, for user: UserID) throws {
    try db.execute(
        sql: """
            INSERT INTO workout_import_queue (user_id, workout_id, ended_at, discovered_at)
            VALUES (?, ?, ?, ?) ON CONFLICT(user_id, workout_id) DO NOTHING
            """,
        arguments: [user.rawValue, workout.workoutID, workout.endedAt.timeIntervalSince1970, date.timeIntervalSince1970]
    )
}

/// Only one page's canonical tuples and a fixed-size prior digest are retained
/// in memory. Page boundaries/count are part of the observed-scan identity;
/// ordering within a page is irrelevant, while changes between pages require
/// another matching complete scan. No timestamp watermark discards late data.
private func importFingerprint(
    previous: String?, workouts: [DiscoveredWorkout], page: Int, pageCount: Int
) -> String {
    var bytes = Array("ironroad.workout-scan.v1|\(previous ?? "")|\(page)|\(pageCount)|".utf8)
    for workout in workouts.sorted(by: DiscoveredWorkout.ordered) {
        let idBytes = Array(workout.workoutID.utf8)
        bytes.append(contentsOf: Array("\(idBytes.count):".utf8))
        bytes.append(contentsOf: idBytes)
        let timestamp = workout.endedAt.timeIntervalSince1970.bitPattern
        for shift in stride(from: 56, through: 0, by: -8) {
            bytes.append(UInt8(truncatingIfNeeded: timestamp >> UInt64(shift)))
        }
    }
    return SHA256.hexDigest(bytes)
}
