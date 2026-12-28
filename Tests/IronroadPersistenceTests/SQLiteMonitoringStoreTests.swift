import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("SQLite monitoring store")
struct SQLiteMonitoringStoreTests {
    // Noon-shifted: every fixture below is `Self.now` plus or minus a whole
    // number of days, so this only moves the wall-clock hour, never which
    // day anything lands on. `2_000_000_000` alone is the small hours in
    // Europe/London (D4's fallback zone), which held every dead-letter push
    // this suite drives through the real outbox before it ever expected one.
    private static let now = Date(timeIntervalSince1970: 2_000_000_000 + 12 * 3_600)

    private func writeEnergyScore(id: String, at scoredAt: Date, source: String?, originalStatus: String?,
                                  currentStatus: String = "neutralUnavailable", user: UserID = .owner,
                                  to db: Database) throws {
        // Old workout imported today: freshness follows scoring time, not the workout's date.
        try writePendingEnergyOutcome(workoutID: id, deadlineAt: scoredAt,
            occurredAt: Self.now.addingTimeInterval(-20 * 86_400), user: user, to: db)
        try db.execute(sql: """
            UPDATE recovery_energy_xp_outcome SET status = ?, finalized_at = ?,
                evidence_source = ?, scored_status = ?, tier = ?, multiplier_numerator = 1,
                multiplier_denominator = 1, pre_workout_balance = ?, energy_rules_version = ?,
                store_instance_id = ?, ledger_revision = ?, workout_cursor = ?, computed_at = ?,
                evidence_status = ? WHERE user_id = ? AND workout_id = ?
            """, arguments: [currentStatus, scoredAt.timeIntervalSince1970, source, originalStatus,
                currentStatus == "applied" ? "normal" : nil,
                currentStatus == "applied" ? 50 : nil, currentStatus == "applied" ? 1 : nil,
                currentStatus == "applied" ? "monitor-test" : nil, currentStatus == "applied" ? 1 : nil,
                currentStatus == "applied" ? 0 : nil, currentStatus == "applied" ? scoredAt.timeIntervalSince1970 : nil,
                currentStatus == "applied" ? "complete" : "recoveryUnavailable", user.rawValue, id])
    }

    private func writeSnapshot(asOf: Date, receivedAt: Date = Self.now, user: UserID = .owner,
                               to db: Database) throws {
        try db.execute(sql: """
            INSERT INTO recovery_energy_snapshot (user_id, snapshot_id, schema_version, store_instance_id,
                ledger_revision, energy_rules_version, balance, as_of, workout_cursor,
                passive_anchor, received_at, body_sha256)
            VALUES (?, ?, 1, 'monitor-test', 1, 1, 50, ?, 0, ?, ?, ?)
            """, arguments: [user.rawValue, UUID().uuidString.lowercased(), asOf.timeIntervalSince1970,
                asOf.timeIntervalSince1970, receivedAt.timeIntervalSince1970, String(repeating: "a", count: 64)])
    }

    private func energySignal(_ id: String, database: IronroadDatabase, user: UserID = .owner) async throws -> MonitoringSignalPayload {
        let measurements = try await SQLiteMonitoringStore(database: database).measure(at: Self.now, for: user)
        let report = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: Self.now)
        return try #require(report.signals.first { $0.id.rawValue == id })
    }

    /// A queue row that only has to be countable, not deliverable: every
    /// required column `values` (SQL literals) leaves out is `row`.
    private func writeBareDelivery(
        in queue: String, row: Int = 1, _ values: [String: String], to db: Database
    ) throws {
        try db.execute(sql: "PRAGMA foreign_keys = OFF; PRAGMA ignore_check_constraints = ON")
        let required = try db.columns(in: queue).filter { $0.isNotNull && $0.defaultValueSQL == nil }.map(\.name)
        let columns = Set(required).union(values.keys).sorted()
        try db.execute(sql: """
            INSERT INTO \(queue) (\(columns.joined(separator: ", ")))
            VALUES (\(columns.map { values[$0] ?? "\(row)" }.joined(separator: ", ")))
            """)
    }

    /// The queues are read from the schema, so a new one fails here until the
    /// report counts it.
    @Test("A push that failed for good is counted whichever queue it sat in")
    func everyNotificationQueueIsCounted() async throws {
        let database = try IronroadDatabase.inMemory()
        let createdAt = Self.now.addingTimeInterval(-3_600).timeIntervalSince1970
        let queues = try await database.writer.writeWithoutTransaction { db in
            let queues = try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master WHERE type = 'table' AND name LIKE '%push_delivery'
                """)
            for queue in queues {
                try writeBareDelivery(in: queue, ["state": "'dead_letter'", "created_at": "\(createdAt)"], to: db)
            }
            return queues
        }
        #expect(queues.count == 9)
        let measured = try await SQLiteMonitoringStore(database: database).measure(at: Self.now, for: .owner)
        #expect(measured.deadLetterPushes == queues.count)
    }

    @Test("A newly received old reading keeps its evidence age at exact Energy boundaries")
    func snapshotEvidenceAgeBoundaries() async throws {
        for (age, expected): (Double, MonitoringSignalStatus) in [
            (72 * 3_600 - 1, .ok), (72 * 3_600, .warn),
            (14 * 86_400 - 1, .warn), (14 * 86_400, .critical)
        ] {
            let database = try IronroadDatabase.inMemory()
            try await database.writer.write { db in
                try writeEnergyScore(id: "recent", at: Self.now, source: "cachedSnapshot", originalStatus: "applied", to: db)
                try writeSnapshot(asOf: Self.now.addingTimeInterval(-age), to: db)
            }
            let signal = try await energySignal("energySnapshotStale", database: database)
            #expect(signal.status == expected)
            #expect(signal.value == age / 3_600)
        }
    }

    @Test("Missing readings are critical only for this account's scores in the last 72 hours")
    func snapshotMissingAndRecentScoreWindowAreScoped() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("monitor-other")
        try await database.writer.write { db in
            try writeEnergyScore(id: "other", at: Self.now, source: "none", originalStatus: "neutralUnavailable", user: other, to: db)
            try writeSnapshot(asOf: Self.now, user: other, to: db)
            try writeEnergyScore(id: "owner-old", at: Self.now.addingTimeInterval(-72 * 3_600 - 1), source: "none", originalStatus: "neutralUnavailable", to: db)
        }
        #expect(try await energySignal("energySnapshotStale", database: database).status == .ok)
        try await database.writer.write { db in
            try writeEnergyScore(id: "owner-boundary", at: Self.now.addingTimeInterval(-72 * 3_600), source: nil, originalStatus: nil, to: db)
        }
        let missing = try await energySignal("energySnapshotStale", database: database)
        #expect(missing.status == .critical)
        #expect(missing.value == nil)
        #expect(missing.note?.lowercased().contains("missing") == true)
        // A foreign fresh snapshot must not mask the owner's stale evidence.
        try await database.writer.write { db in
            try writeSnapshot(asOf: Self.now.addingTimeInterval(-14 * 86_400), to: db)
        }
        #expect(try await energySignal("energySnapshotStale", database: database).status == .critical)
    }

    @Test("Provisional monitoring counts original cached-era scores after correction, within the scoped seven-day window")
    func originalProvisionalCountAndBoundaries() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("monitor-other")
        try await database.writer.write { db in
            try writeEnergyScore(id: "historical-neutral", at: Self.now, source: nil, originalStatus: nil, to: db)
            try writeEnergyScore(id: "cached", at: Self.now, source: "cachedSnapshot", originalStatus: "applied", to: db)
            try writeEnergyScore(id: "old", at: Self.now.addingTimeInterval(-7 * 86_400 - 1), source: "none", originalStatus: "neutralUnavailable", to: db)
            try writeEnergyScore(id: "future", at: Self.now.addingTimeInterval(1), source: "none", originalStatus: "neutralUnavailable", to: db)
            try writeEnergyScore(id: "foreign", at: Self.now, source: "none", originalStatus: "neutralUnavailable", user: other, to: db)
        }
        #expect(try await energySignal("energyProvisionalScores", database: database).value == 0)
        for count in 1...5 {
            try await database.writer.write { db in
                try writeEnergyScore(id: "provisional-\(count)", at: Self.now.addingTimeInterval(-7 * 86_400),
                    source: "none", originalStatus: "neutralUnavailable", currentStatus: "applied", to: db)
            }
            let signal = try await energySignal("energyProvisionalScores", database: database)
            #expect(signal.value == Double(count))
            #expect(signal.status == (count == 5 ? .critical : .warn))
        }
        // Another account's fresh reading says nothing about this iPhone.
        try await database.writer.write { db in try writeSnapshot(asOf: Self.now, user: other, to: db) }
        #expect(try await energySignal("energyProvisionalScores", database: database).status == .critical)
        // Its own reading, five days old, says it was only left at home.
        try await database.writer.write { db in
            try writeSnapshot(asOf: Self.now.addingTimeInterval(-5 * 86_400), to: db)
        }
        #expect(try await energySignal("energyProvisionalScores", database: database).status == .warn)
    }

    private func writeIngest(
        workoutID: String, state: String, since: Date, error: String? = nil, user: UserID, to db: Database
    ) throws {
        try db.execute(
            sql: "INSERT INTO ingest (workout_id, state, since, error, user_id) VALUES (?, ?, ?, ?, ?)",
            arguments: [workoutID, state, since.timeIntervalSince1970, error, user.rawValue]
        )
    }

    /// The FK chain `recovery_energy_workout_debit` needs — an `xp_award`
    /// marker and a `workout_log` row — with no `xp_event`, which nothing
    /// this suite measures reads. Mirrors `SQLiteReconciliationStoreTests`'
    /// own `writeScoredWorkout` helper.
    private func writeMinimalScoredWorkout(
        id: String, occurredAt: Date, user: UserID, to db: Database
    ) throws {
        try db.execute(
            sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES (?, 'earned', ?, ?)",
            arguments: [id, occurredAt.timeIntervalSince1970, user.rawValue]
        )
        try db.execute(
            sql: """
                INSERT INTO workout_log (workout_id, kind, title, started_at, ended_at, user_id)
                VALUES (?, 'earned', 'Test workout', ?, ?, ?)
                """,
            arguments: [
                id, occurredAt.timeIntervalSince1970 - 3_600,
                occurredAt.timeIntervalSince1970, user.rawValue
            ]
        )
    }

    /// A pending Energy XP outcome with an explicit `deadline_at`, via the
    /// same internal write path production uses
    /// (`writeRecoveryEnergyWorkoutDebit`), so the row shape can never drift
    /// from what a real debit produces.
    private func writePendingEnergyOutcome(
        workoutID: String, deadlineAt: Date, occurredAt: Date, user: UserID, to db: Database
    ) throws {
        try writeMinimalScoredWorkout(id: workoutID, occurredAt: occurredAt, user: user, to: db)
        try writeRecoveryEnergyWorkoutDebit(
            RecoveryEnergyWorkoutDebit(
                workoutID: workoutID,
                startedAt: occurredAt.addingTimeInterval(-600),
                occurredAt: occurredAt,
                title: "Test workout",
                cost: 10,
                formulaVersion: 1
            ),
            pendingXPDeadlineAt: deadlineAt,
            to: db,
            for: user
        )
    }

    private func writeReconciliationCursor(
        since: Date, lastPassAt: Date, user: UserID, to db: Database
    ) throws {
        try db.execute(
            sql: """
                INSERT INTO reconciliation_cursor (user_id, since, last_pass_at)
                VALUES (?, ?, ?)
                """,
            arguments: [user.rawValue, since.timeIntervalSince1970, lastPassAt.timeIntervalSince1970]
        )
    }

    private func writeWorkoutRevision(
        workoutID: String, kind: String, hevyUpdatedAt: Date? = nil, observedAt: Date, user: UserID, to db: Database
    ) throws {
        try db.execute(
            sql: """
                INSERT INTO workout_revision (user_id, workout_id, kind, hevy_updated_at, observed_at)
                VALUES (?, ?, ?, ?, ?)
                """,
            arguments: [
                user.rawValue, workoutID, kind, hevyUpdatedAt?.timeIntervalSince1970,
                observedAt.timeIntervalSince1970
            ]
        )
    }

    /// An unscored workout as reconciliation records it, once per time Hevy
    /// saved it.
    private func writeUnscored(_ workoutID: String, savedAt: Date..., user: UserID = .owner, to db: Database) throws {
        for saved in savedAt {
            try writeWorkoutRevision(
                workoutID: workoutID, kind: "unscored", hevyUpdatedAt: saved,
                observedAt: Self.now, user: user, to: db
            )
        }
    }

    private func writeConnection(
        at connectedAt: Date, broughtIn workoutID: String? = nil, user: UserID = .owner, to db: Database
    ) throws {
        try db.execute(
            sql: """
                INSERT INTO workout_import_state (user_id, connected_at, bootstrap_workout_id)
                VALUES (?, ?, ?)
                """,
            arguments: [user.rawValue, connectedAt.timeIntervalSince1970, workoutID]
        )
    }

    private func writeLiftHistoryWorkout(
        _ workoutID: String, endedAt: Date, user: UserID = .owner, to db: Database
    ) throws {
        try db.execute(
            sql: """
                INSERT INTO lift_history_workout (user_id, workout_id, ended_at, imported_at)
                VALUES (?, ?, ?, ?)
                """,
            arguments: [
                user.rawValue, workoutID, endedAt.timeIntervalSince1970, Self.now.timeIntervalSince1970
            ]
        )
    }

    /// Drives one push delivery all the way to `dead_letter`, through the
    /// real write paths (`NotificationPersistenceTestSupport`, the real
    /// outbox), so `created_at` is whatever `finalizedAt` production would
    /// actually stamp rather than a hand-picked value.
    private func writeDeadLetterPush(
        database: IronroadDatabase,
        installationID: String,
        workoutID: String,
        eventID: String,
        deliveryID: String,
        finalizedAt: Date,
        user: UserID,
        xp: Double = 120
    ) async throws {
        guard case .updated = try await SQLiteDevicePushRegistrationStore(database: database).register(
            installationID: installationID,
            platform: .ios,
            environment: .sandbox,
            token: try PushToken(hexadecimal: "01020304"),
            expectedRevision: nil,
            appVersion: "1",
            at: finalizedAt.addingTimeInterval(-100),
            for: user
        ) else {
            Issue.record("Device registration did not report .updated")
            return
        }
        try await NotificationPersistenceTestSupport.score(
            database: database, workoutID: workoutID, eventID: eventID, xpBySkill: [.chest: xp], user: user
        )
        _ = try await NotificationPersistenceTestSupport.finalize(
            database: database,
            workoutID: workoutID,
            finalizedAt: finalizedAt,
            deliveryCreationEnabled: true,
            deliveryIDGenerator: { deliveryID },
            apnsIDGenerator: UUID.init,
            user: user
        )
        let outbox = SQLiteProgressionNotificationOutbox(database: database)
        let claims = try await outbox.claimDue(at: finalizedAt, limit: 10, leaseTTL: 30)
        guard let claim = claims.first(where: { $0.deliveryID == deliveryID }) else {
            Issue.record("Expected delivery \(deliveryID) was not claimable")
            return
        }
        let result = try await outbox.complete(
            claim, result: .permanentFailure(reason: "test_dead_letter"),
            at: finalizedAt.addingTimeInterval(1), retryAt: nil
        )
        #expect(result == .applied)
    }

    @Test("webhookSilence: MAX(ingest.since) for the resolved user, or nil when there is none")
    func webhookSilenceMeasuresLastClaim() async throws {
        let database = try IronroadDatabase.inMemory()
        let earlier = Self.now.addingTimeInterval(-10 * 86_400)
        let later = Self.now.addingTimeInterval(-2 * 86_400)
        try await database.writer.write { db in
            try writeIngest(workoutID: "w1", state: "completed", since: earlier, user: .owner, to: db)
            try writeIngest(workoutID: "w2", state: "completed", since: later, user: .owner, to: db)
        }
        let store = SQLiteMonitoringStore(database: database)

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.lastIngestClaimAt == later)
    }

    @Test("""
    webhookSilence ignores non-completed rows (fixer pass H1): a permanently \
    failing workout's own since must not pin this at "seconds ago" forever
    """)
    func webhookSilenceIgnoresNonCompletedRows() async throws {
        let database = try IronroadDatabase.inMemory()
        // A workout that keeps failing and getting reclaimed by
        // `claimFailedWorkoutIDs` every retry pass — its own `since` is
        // rewritten every 300 seconds, most recently just now.
        let stillFailing = Self.now
        // The last workout that actually succeeded: eleven days ago.
        let lastCompleted = Self.now.addingTimeInterval(-11 * 86_400)
        try await database.writer.write { db in
            try writeIngest(workoutID: "w-failing", state: "failed", since: stillFailing, user: .owner, to: db)
            try writeIngest(workoutID: "w-completed", state: "completed", since: lastCompleted, user: .owner, to: db)
        }
        let store = SQLiteMonitoringStore(database: database)

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.lastIngestClaimAt == lastCompleted)
        let report = MonitoringEvaluator.evaluate(
            measurements: measurements, thresholds: .default, now: Self.now
        )
        let webhookSilence = try #require(report.signals.first { $0.id == .webhookSilence })
        #expect(webhookSilence.value == 11)
    }

    @Test("webhookSilence is nil when the resolved user has never claimed a workout")
    func webhookSilenceNilWhenNoClaim() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteMonitoringStore(database: database)

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.lastIngestClaimAt == nil)
    }

    @Test("failedIngests counts only 'failed' rows for the resolved user, and none that waits for a weight")
    func failedIngestsCounted() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try writeIngest(workoutID: "w1", state: "failed", since: Self.now, user: .owner, to: db)
            try writeIngest(workoutID: "w2", state: "failed", since: Self.now, user: .owner, to: db)
            try writeIngest(workoutID: "w3", state: "completed", since: Self.now, user: .owner, to: db)
            try writeIngest(workoutID: "w4", state: "inFlight", since: Self.now, user: .owner, to: db)
            try writeIngest(workoutID: "w5", state: "failed", since: Self.now, error: IngestStatus.needsWeight, user: .owner, to: db)
        }
        let store = SQLiteMonitoringStore(database: database)

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.failedIngests == 2)
    }

    @Test("staleInFlight counts only inFlight rows at or older than staleInFlightSeconds")
    func staleInFlightCounted() async throws {
        let database = try IronroadDatabase.inMemory()
        let thresholds = MonitoringThresholds(staleInFlightSeconds: 3_600)
        try await database.writer.write { db in
            // Exactly at the cutoff: `since <= cutoff` counts it.
            try writeIngest(
                workoutID: "stale", state: "inFlight",
                since: Self.now.addingTimeInterval(-3_600), user: .owner, to: db
            )
            try writeIngest(
                workoutID: "fresh", state: "inFlight",
                since: Self.now.addingTimeInterval(-1_800), user: .owner, to: db
            )
        }
        let store = SQLiteMonitoringStore(database: database, thresholds: thresholds)

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.staleInFlight == 1)
    }

    @Test("overdueEnergy counts only pending outcomes at or past deadline_at plus the grace period")
    func overdueEnergyCounted() async throws {
        let database = try IronroadDatabase.inMemory()
        let thresholds = MonitoringThresholds(overdueGraceSeconds: 3_600)
        try await database.writer.write { db in
            try writePendingEnergyOutcome(
                workoutID: "w1",
                deadlineAt: Self.now.addingTimeInterval(-7_200),
                occurredAt: Self.now.addingTimeInterval(-8_000),
                user: .owner, to: db
            )
            // Exactly at the cutoff (fixer pass L7): `deadline_at <= cutoff`
            // counts it, the same inclusive convention `staleInFlight`'s own
            // `since <= ?` already uses.
            try writePendingEnergyOutcome(
                workoutID: "w-at-cutoff",
                deadlineAt: Self.now.addingTimeInterval(-3_600),
                occurredAt: Self.now.addingTimeInterval(-4_000),
                user: .owner, to: db
            )
            try writePendingEnergyOutcome(
                workoutID: "w2",
                deadlineAt: Self.now.addingTimeInterval(-1_800),
                occurredAt: Self.now.addingTimeInterval(-2_000),
                user: .owner, to: db
            )
        }
        let store = SQLiteMonitoringStore(database: database, thresholds: thresholds)

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.overdueEnergy == 2)
    }

    @Test("reconciliationStale reads last_pass_at for the resolved user, and the configured interval")
    func reconciliationStaleReadsCursorAndInterval() async throws {
        let database = try IronroadDatabase.inMemory()
        let lastPassAt = Self.now.addingTimeInterval(-9 * 3_600)
        try await database.writer.write { db in
            try writeReconciliationCursor(
                since: Self.now.addingTimeInterval(-30 * 86_400),
                lastPassAt: lastPassAt, user: .owner, to: db
            )
        }
        let store = SQLiteMonitoringStore(
            database: database, reconciliationIntervalSeconds: 21_600
        )

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.reconciliationLastPassAt == lastPassAt)
        #expect(measurements.reconciliationIntervalSeconds == 21_600)
    }

    @Test("reconciliationIntervalSeconds is nil when the configured interval is not positive")
    func reconciliationIntervalNilWhenNotConfigured() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteMonitoringStore(database: database, reconciliationIntervalSeconds: 0)

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.reconciliationIntervalSeconds == nil)
    }

    @Test("reconciliationReferenceAt is passed through untouched (fixer pass M3): server configuration, not observed state")
    func reconciliationReferenceAtIsPassedThrough() async throws {
        let database = try IronroadDatabase.inMemory()
        let processStartedAt = Self.now.addingTimeInterval(-2 * 3_600)
        let store = SQLiteMonitoringStore(
            database: database,
            reconciliationIntervalSeconds: 21_600,
            reconciliationReferenceAt: processStartedAt
        )

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.reconciliationReferenceAt == processStartedAt)
    }

    @Test("""
    unscoredWorkouts counts a revision observed unscored 30 days ago and never since scored — \
    an age window against observed_at would have let this age out to ok (fixer pass H2)
    """)
    func unscoredWorkoutsCountsAnOldStillUnscoredRevision() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try writeWorkoutRevision(
                workoutID: "w-still-unscored", kind: "unscored",
                observedAt: Self.now.addingTimeInterval(-30 * 86_400), user: .owner, to: db
            )
        }
        let store = SQLiteMonitoringStore(database: database)

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.unscoredWorkouts == 1)
    }

    @Test("""
    unscoredWorkouts does not count a revision observed unscored recently whose workout has since \
    been awarded — an age window against observed_at alone would still count it (fixer pass H2)
    """)
    func unscoredWorkoutsExcludesARevisionSinceScored() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try writeMinimalScoredWorkout(id: "w-now-scored", occurredAt: Self.now, user: .owner, to: db)
            try writeWorkoutRevision(
                workoutID: "w-now-scored", kind: "unscored",
                observedAt: Self.now.addingTimeInterval(-1 * 86_400), user: .owner, to: db
            )
            // A non-`unscored` kind never counts, regardless of age or award.
            try writeWorkoutRevision(
                workoutID: "w-edited", kind: "edited",
                observedAt: Self.now.addingTimeInterval(-1 * 86_400), user: .owner, to: db
            )
        }
        let store = SQLiteMonitoringStore(database: database)

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.unscoredWorkouts == 0)
    }

    // MARK: - unscoredWorkouts and the Hevy connection

    private static let connectedAt = now.addingTimeInterval(-30 * 86_400)
    private static let beforeConnection = connectedAt.addingTimeInterval(-86_400)
    private static let afterConnection = connectedAt.addingTimeInterval(86_400)

    private func unscored(
        _ database: IronroadDatabase, user: UserID = .owner
    ) async throws -> MonitoringSignalPayload {
        try await energySignal("unscoredWorkouts", database: database, user: user)
    }

    @Test("Six workouts from before the Hevy connection read ok, and the note says six were left out")
    func workoutsFromBeforeTheConnectionAreLeftOut() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try writeConnection(at: Self.connectedAt, to: db)
            for number in 1...6 {
                try writeUnscored("old-\(number)", savedAt: Self.beforeConnection, to: db)
            }
        }

        let signal = try await unscored(database)

        #expect(signal.status == .ok)
        #expect(signal.value == 0)
        #expect(signal.note == "Leaves out 6 from before the Hevy connection.")
    }

    @Test("An old workout edited in Hevy after the connection stays out")
    func oldWorkoutEditedAfterTheConnectionStaysOut() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try writeConnection(at: Self.connectedAt, to: db)
            // Seen before the edit as well as after it.
            try writeUnscored("seen-twice", savedAt: Self.beforeConnection, Self.afterConnection, to: db)
            // First seen after the edit: only the history import knows when it ended.
            try writeUnscored("seen-late", savedAt: Self.afterConnection, to: db)
            try writeLiftHistoryWorkout("seen-late", endedAt: Self.beforeConnection, to: db)
        }

        let signal = try await unscored(database)

        #expect(signal.value == 0)
        #expect(signal.note == "Leaves out 2 from before the Hevy connection.")
    }

    @Test("The one old workout brought in at the connection still counts when it never scored")
    func workoutBroughtInAtTheConnectionCounts() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try writeConnection(at: Self.connectedAt, broughtIn: "brought-in", to: db)
            try writeUnscored("brought-in", savedAt: Self.beforeConnection, to: db)
            try writeLiftHistoryWorkout("brought-in", endedAt: Self.beforeConnection, to: db)
            try writeUnscored("old", savedAt: Self.beforeConnection, to: db)
        }

        let signal = try await unscored(database)

        #expect(signal.value == 1)
        #expect(signal.note == "Leaves out 1 from before the Hevy connection.")
    }

    @Test("An old workout counts once the import has queued it, because its date was moved past the connection")
    func oldWorkoutTheImportQueuedCounts() async throws {
        let database = try IronroadDatabase.inMemory()
        let imports = SQLiteWorkoutImportStore(database: database)
        let other = try UserID("someoneElse")
        try await database.writer.write { db in
            try writeUnscored("moved", savedAt: Self.beforeConnection, to: db)
            try writeUnscored("old", savedAt: Self.beforeConnection, to: db)
        }
        // The other account's queue holds the owner's "old", and says nothing about it.
        for (user, workoutID) in [(UserID.owner, "moved"), (other, "old")] {
            _ = try await imports.connect(at: Self.connectedAt, for: user)
            _ = try await imports.acceptPage(
                [try DiscoveredWorkout(workoutID: workoutID, endedAt: Self.afterConnection)],
                page: 1, pageCount: 1, advancing: false, observedAt: Self.now, for: user
            )
            #expect(try await imports.pending(limit: 10, for: user).map(\.workoutID) == [workoutID])
        }

        let signal = try await unscored(database)

        #expect(signal.value == 1)
        #expect(signal.note == "Leaves out 1 from before the Hevy connection.")
    }

    @Test("A workout edited three times is one unscored workout")
    func workoutEditedThreeTimesCountsOnce() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try writeConnection(at: Self.connectedAt, to: db)
            try writeUnscored(
                "edited", savedAt: Self.afterConnection, Self.afterConnection.addingTimeInterval(60),
                Self.afterConnection.addingTimeInterval(120), to: db
            )
        }

        #expect(try await unscored(database).value == 1)
    }

    @Test("A workout that ended after the connection counts, one saved at that very instant included")
    func workoutFromAfterTheConnectionCounts() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try writeConnection(at: Self.connectedAt, to: db)
            try writeUnscored("later", savedAt: Self.afterConnection, to: db)
            try writeUnscored("same-instant", savedAt: Self.connectedAt, to: db)
            try writeLiftHistoryWorkout("same-instant", endedAt: Self.connectedAt, to: db)
            // Hevy gave no save time, so nothing shows it is old.
            try writeWorkoutRevision(
                workoutID: "undated", kind: "unscored", observedAt: Self.now, user: .owner, to: db
            )
        }

        let signal = try await unscored(database)

        #expect(signal.value == 3)
        #expect(signal.status == .critical)
        #expect(signal.note == nil)
    }

    @Test("With no connection recorded, every unscored workout counts")
    func everyUnscoredWorkoutCountsWithoutAConnection() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try writeUnscored("old", savedAt: Self.beforeConnection, to: db)
            try writeUnscored("older", savedAt: Self.beforeConnection, to: db)
            try writeLiftHistoryWorkout("older", endedAt: Self.beforeConnection, to: db)
        }

        let signal = try await unscored(database)

        #expect(signal.value == 2)
        #expect(signal.note == nil)
    }

    @Test("Each account is measured against its own connection and its own history")
    func unscoredWorkoutsUseTheAccountsOwnConnection() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("someoneElse")
        try await database.writer.write { db in
            try writeConnection(at: Self.connectedAt, to: db)
            // Connected first, and brought in a workout the owner has too.
            try writeConnection(
                at: Self.beforeConnection.addingTimeInterval(-60), broughtIn: "shared", user: other, to: db
            )
            for user in [UserID.owner, other] {
                try writeUnscored("shared", savedAt: Self.beforeConnection, user: user, to: db)
            }
            // Only the other account's history holds this one.
            try writeUnscored("later", savedAt: Self.afterConnection, to: db)
            try writeLiftHistoryWorkout("later", endedAt: Self.beforeConnection, user: other, to: db)
        }

        let owner = try await unscored(database)
        #expect(owner.value == 1)
        #expect(owner.note == "Leaves out 1 from before the Hevy connection.")
        let theirs = try await unscored(database, user: other)
        #expect(theirs.value == 1)
        #expect(theirs.note == nil)
    }

    @Test("deadLetterPushes counts ordinary and per-skill failures within the window, across every account")
    func deadLetterPushesCountedAcrossAccounts() async throws {
        let database = try IronroadDatabase.inMemory()
        let thresholds = MonitoringThresholds(deadLetterWindowDays: 7)
        let other = try UserID("someoneElse")
        try await writeDeadLetterPush(
            database: database,
            installationID: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
            workoutID: "recent-owner",
            eventID: "evt_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            deliveryID: "delivery-recent-owner",
            finalizedAt: Self.now.addingTimeInterval(-1 * 86_400),
            user: .owner, xp: 1
        )
        try await writeDeadLetterPush(
            database: database,
            installationID: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
            workoutID: "recent-other",
            eventID: "evt_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
            deliveryID: "delivery-recent-other",
            finalizedAt: Self.now.addingTimeInterval(-2 * 86_400),
            user: other
        )
        try await writeDeadLetterPush(
            database: database,
            installationID: "cccccccc-cccc-cccc-cccc-cccccccccccc",
            workoutID: "too-old",
            eventID: "evt_cccccccccccccccccccccccccccccccc",
            deliveryID: "delivery-too-old",
            finalizedAt: Self.now.addingTimeInterval(-8 * 86_400),
            user: .owner
        )
        let store = SQLiteMonitoringStore(database: database, thresholds: thresholds)

        let measurements = try await store.measure(at: Self.now, for: .owner)

        // Deployment-wide (Decision 3): the other account's dead letter still
        // counts, exactly as `NotificationOutbox.claimDue` sweeps every
        // account's due work rather than one.
        #expect(measurements.deadLetterPushes == 2)
    }

    @Test("Six notices lost to one retired address count once; the same loss on two addresses counts twice")
    func retiredAddressCountsOnce() async throws {
        let database = try IronroadDatabase.inMemory()
        let finalizedAt = Self.now.addingTimeInterval(-86_400)
        let registrations = SQLiteDevicePushRegistrationStore(database: database)
        for (installationID, token) in [
            ("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", "01020304"),
            ("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb", "05060708")
        ] {
            guard case .updated = try await registrations.register(
                installationID: installationID, platform: .ios, environment: .sandbox,
                token: try PushToken(hexadecimal: token), expectedRevision: nil, appVersion: "1",
                at: finalizedAt.addingTimeInterval(-100), for: .owner
            ) else {
                Issue.record("Device registration did not report .updated")
                return
            }
        }
        for number in 1...6 {
            try await NotificationPersistenceTestSupport.score(
                database: database, workoutID: "w-\(number)",
                eventID: "evt_" + String(repeating: "\(number)", count: 32), xpBySkill: [.chest: 1]
            )
            try await NotificationPersistenceTestSupport.finalize(
                database: database, workoutID: "w-\(number)", finalizedAt: finalizedAt,
                deliveryCreationEnabled: true
            )
        }
        let outbox = SQLiteProgressionNotificationOutbox(database: database)
        let claims = try await outbox.claimDue(at: finalizedAt, limit: 100, leaseTTL: 30)
        let store = SQLiteMonitoringStore(database: database)
        let phones = Set(claims.map(\.installationID)).sorted()
        #expect(phones.count == 2)
        // One phone at a time: every notice already claimed for it fails.
        for (retired, phone) in phones.enumerated() {
            let lost = claims.filter { $0.installationID == phone }
            #expect(lost.count >= 6)
            for claim in lost {
                #expect(try await outbox.complete(
                    claim, result: .invalidToken(reason: "Unregistered"),
                    at: finalizedAt.addingTimeInterval(1), retryAt: nil
                ) == .applied)
            }
            #expect(try await store.measure(at: Self.now, for: .owner).deadLetterPushes == retired + 1)
        }
    }

    @Test("A phone Apple refuses again after every new registration counts every time, so the fault is seen")
    func refusalAfterEachNewRegistrationCounts() async throws {
        let database = try IronroadDatabase.inMemory()
        let registrations = SQLiteDevicePushRegistrationStore(database: database)
        let outbox = SQLiteProgressionNotificationOutbox(database: database)
        var revision: Int?
        for day in 1...5 {
            let instant = Self.now.addingTimeInterval(Double(day - 6) * 86_400)
            // The app registers again whenever it finds itself switched off.
            guard case .updated(let registration) = try await registrations.register(
                installationID: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", platform: .ios, environment: .sandbox,
                token: try PushToken(hexadecimal: "01020304"), expectedRevision: revision, appVersion: "1",
                at: instant.addingTimeInterval(-100), for: .owner
            ) else {
                Issue.record("Device registration did not report .updated")
                return
            }
            try await NotificationPersistenceTestSupport.score(
                database: database, workoutID: "w-\(day)",
                eventID: "evt_" + String(repeating: "\(day)", count: 32), xpBySkill: [.chest: 1]
            )
            try await NotificationPersistenceTestSupport.finalize(
                database: database, workoutID: "w-\(day)", finalizedAt: instant, deliveryCreationEnabled: true
            )
            let claims = try await outbox.claimDue(at: instant, limit: 100, leaseTTL: 30)
            #expect(!claims.isEmpty)
            for claim in claims {
                #expect(try await outbox.complete(
                    claim, result: .invalidToken(reason: "BadDeviceToken"),
                    at: instant.addingTimeInterval(1), retryAt: nil
                ) == .applied)
            }
            // Refusing the address switched the registration off, one revision on.
            revision = registration.revision + 1
        }

        let signal = try await energySignal("deadLetterPushes", database: database)

        #expect(signal.value == 5)
        #expect(signal.status == .critical)
    }

    @Test("A retired address counts once across every queue, per platform and registration; every other failure singly")
    func otherFailuresCountSingly() async throws {
        let database = try IronroadDatabase.inMemory()
        let createdAt = Self.now.addingTimeInterval(-3_600).timeIntervalSince1970
        func measured() async throws -> Int {
            try await SQLiteMonitoringStore(database: database).measure(at: Self.now, for: .owner).deadLetterPushes
        }
        func failInEveryQueue(
            _ failureKind: String, platform: String, registration: Int = 1, row: Int
        ) async throws {
            try await database.writer.writeWithoutTransaction { db in
                for kind in SQLiteNotificationEventKind.allCases {
                    try writeBareDelivery(in: kind.deliveryTable, row: row, [
                        "state": "'dead_letter'", "created_at": "\(createdAt)", "platform": "'\(platform)'",
                        "installation_id": "'one-installation'", "registration_revision": "\(registration)",
                        "failure_kind": "'\(failureKind)'"
                    ], to: db)
                }
            }
        }

        try await failInEveryQueue("invalid_token", platform: "ios", row: 1)
        #expect(try await measured() == 1)
        try await failInEveryQueue("invalid_token", platform: "watchos", row: 2)
        #expect(try await measured() == 2)
        try await failInEveryQueue("invalid_token", platform: "ios", registration: 3, row: 3)
        #expect(try await measured() == 3)
        try await failInEveryQueue("permanent", platform: "ios", row: 4)
        #expect(try await measured() == 3 + SQLiteNotificationEventKind.allCases.count)
    }

    @Test("A database that can still be read but not written makes the report critical until it can be")
    func databaseNothingCanBeSavedToIsCritical() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("monitoring-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("ironroad.sqlite").path
        let database = try IronroadDatabase(path: path)
        let monitoring = MonitoringReportBuilder(store: SQLiteMonitoringStore(database: database))
        // Somebody else's connection takes the write lock and keeps it.
        var configuration = Configuration()
        configuration.allowsUnsafeTransactions = true
        let holder = try DatabaseQueue(path: path, configuration: configuration)
        try await holder.writeWithoutTransaction { try $0.execute(sql: "BEGIN IMMEDIATE") }
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM ingest") } == 0)

        #expect(await monitoring.report(at: Self.now, for: .owner).status == .critical)

        try await holder.writeWithoutTransaction { try $0.execute(sql: "ROLLBACK") }
        #expect(await monitoring.report(at: Self.now, for: .owner).status == .ok)
    }

    @Test("filesystemUse and archiveCount come from the injected closures, never real disk")
    func filesystemAndArchiveAreInjected() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteMonitoringStore(
            database: database,
            filesystemUsePercent: { 42.5 },
            archiveCount: { 7 }
        )

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.filesystemUsePercent == 42.5)
        #expect(measurements.archiveCount == 7)
    }

    @Test("filesystemUsePercent and archiveCount are nil when this deployment supplies neither closure (fixer pass L5)")
    func filesystemAndArchiveAreNilWhenNoClosureSupplied() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteMonitoringStore(database: database)

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.filesystemUsePercent == nil)
        #expect(measurements.archiveCount == nil)
        #expect(measurements.filesystemUseError == nil)
        #expect(measurements.archiveCountError == nil)
    }

    @Test("""
    A throwing filesystem closure is caught on its own (fixer pass L8): measure() does not throw, \
    filesystemUsePercent is nil with its error recorded, and archiveCount — the other closure — \
    is measured completely unaffected
    """)
    func filesystemErrorIsCaughtIndividually() async throws {
        struct Boom: Error, CustomStringConvertible {
            var description: String { "Boom" }
        }
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteMonitoringStore(
            database: database,
            filesystemUsePercent: { throw Boom() },
            archiveCount: { 7 }
        )

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.filesystemUsePercent == nil)
        #expect(measurements.filesystemUseError?.contains("Boom") == true)
        #expect(measurements.archiveCount == 7)
        #expect(measurements.archiveCountError == nil)
    }

    @Test("A throwing archiveCount closure is likewise caught on its own, leaving filesystemUsePercent measured")
    func archiveCountErrorIsCaughtIndividually() async throws {
        struct Boom: Error, CustomStringConvertible {
            var description: String { "Boom" }
        }
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteMonitoringStore(
            database: database,
            filesystemUsePercent: { 42.5 },
            archiveCount: { throw Boom() }
        )

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.filesystemUsePercent == 42.5)
        #expect(measurements.filesystemUseError == nil)
        #expect(measurements.archiveCount == nil)
        #expect(measurements.archiveCountError?.contains("Boom") == true)
    }

    @Test("Every user-owned count is scoped to the resolved user; another account's rows are invisible")
    func countsAreUserScoped() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("someoneElse")
        try await database.writer.write { db in
            try writeIngest(workoutID: "w1", state: "failed", since: Self.now, user: other, to: db)
            try writeIngest(
                workoutID: "w2", state: "inFlight",
                since: Self.now.addingTimeInterval(-7_200), user: other, to: db
            )
            try writePendingEnergyOutcome(
                workoutID: "w3",
                deadlineAt: Self.now.addingTimeInterval(-7_200),
                occurredAt: Self.now.addingTimeInterval(-8_000),
                user: other, to: db
            )
            try writeWorkoutRevision(
                workoutID: "w4", kind: "unscored", observedAt: Self.now, user: other, to: db
            )
            try writeReconciliationCursor(
                since: Self.now.addingTimeInterval(-86_400),
                lastPassAt: Self.now.addingTimeInterval(-3_600), user: other, to: db
            )
        }
        let store = SQLiteMonitoringStore(
            database: database, reconciliationIntervalSeconds: 21_600
        )

        let measurements = try await store.measure(at: Self.now, for: .owner)

        #expect(measurements.lastIngestClaimAt == nil)
        #expect(measurements.failedIngests == 0)
        #expect(measurements.staleInFlight == 0)
        #expect(measurements.overdueEnergy == 0)
        #expect(measurements.unscoredWorkouts == 0)
        #expect(measurements.reconciliationLastPassAt == nil)
    }
}
