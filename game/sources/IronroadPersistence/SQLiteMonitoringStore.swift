import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// `GET /health/report`'s persistence. Reads only — nothing here ever writes
/// `ingest`, `recovery_energy_xp_outcome`, `reconciliation_cursor`,
/// `workout_revision`, `workout_import_state`, `workout_import_queue`,
/// `lift_history_workout`, the push delivery tables or `xp_award`, and nothing
/// in those tables is read any differently because this store exists (the same
/// guarantee `SQLiteReconciliationStore` documents for its own tables). The
/// `xp_award` read is `unscoredWorkouts`' own "still unscored right now" check
/// (fixer pass H2) — a plain `SELECT`, never a write. The one write
/// transaction `measure` opens is empty.
///
/// The filesystem and archive measurements are injected closures, exactly so
/// no test needs a real volume: `measure(at:for:)` calls them directly rather
/// than touching `FileManager` itself. Production supplies real ones
/// (`game/sources/IronroadServer/MonitoringFilesystem.swift`); every other caller
/// — including every other `SQLiteStoreSet` consumer, which never asks about
/// monitoring at all — supplies neither, so the signal reports unmeasured
/// (fixer pass L5) rather than the misleading `0` a fabricated reading would
/// give.
public struct SQLiteMonitoringStore: MonitoringStore {
    private let database: IronroadDatabase
    private let thresholds: MonitoringThresholds
    /// "The existing setting" (Decision 5) — `ServerSettings
    /// .workoutReconciliationInterval` in seconds, or nil when the caller has
    /// none to give (every non-production composition today). Not queried
    /// from the database: it is server configuration, not observed state.
    private let reconciliationIntervalSeconds: TimeInterval?
    /// The process's own start time (fixer pass M3), supplied by `Entrypoint`
    /// beside the interval above. Not queried either — the same reasoning.
    private let reconciliationReferenceAt: Date?
    /// Optional (fixer pass L5): nil means this deployment measures nothing
    /// for the signal, reported `ok`/null, "Not measured in this
    /// deployment." — production always supplies both; only test doubles and
    /// compositions with no volume of their own leave either nil.
    private let filesystemUsePercent: (@Sendable () throws -> Double)?
    private let archiveCount: (@Sendable () throws -> Int)?

    public init(
        database: IronroadDatabase,
        thresholds: MonitoringThresholds = .default,
        reconciliationIntervalSeconds: TimeInterval? = nil,
        reconciliationReferenceAt: Date? = nil,
        filesystemUsePercent: (@Sendable () throws -> Double)? = nil,
        archiveCount: (@Sendable () throws -> Int)? = nil
    ) {
        self.database = database
        self.thresholds = thresholds
        self.reconciliationIntervalSeconds = reconciliationIntervalSeconds
        self.reconciliationReferenceAt = reconciliationReferenceAt
        self.filesystemUsePercent = filesystemUsePercent
        self.archiveCount = archiveCount
    }

    public func measure(at now: Date, for user: UserID) async throws -> MonitoringMeasurements {
        let staleInFlightCutoff = now.addingTimeInterval(-thresholds.staleInFlightSeconds)
            .timeIntervalSince1970
        let overdueEnergyCutoff = now.addingTimeInterval(-thresholds.overdueGraceSeconds)
            .timeIntervalSince1970
        let deadLetterCutoff = now.addingTimeInterval(-Double(thresholds.deadLetterWindowDays) * 86_400)
            .timeIntervalSince1970
        let recentScoreCutoff = now.addingTimeInterval(-thresholds.energyRecentScoreWindowHours * 3_600)
            .timeIntervalSince1970
        let provisionalScoreCutoff = now.addingTimeInterval(-Double(thresholds.energyProvisionalScoreWindowDays) * 86_400)
            .timeIntervalSince1970

        // Reads carry on while something else holds the database and nothing
        // can be saved. An empty write throws then, which makes the whole
        // report critical, so that never looks well.
        try await database.writer.write { _ in }

        // One read transaction for every query the resolved user's tables
        // need (Decision 3). `deadLetterPushes` alone is deployment-wide —
        // Push delivery tables are not scoped by `user_id` in this query, matching
        // `NotificationOutbox.claimDue`/`.complete`'s own deliberate
        // cross-account sweep (see HANDOVER's *Multi-user seams*).
        let rows = try await database.writer.read { db -> (
            lastIngestClaimAt: Double?,
            failedIngests: Int,
            staleInFlight: Int,
            overdueEnergy: Int,
            energyRecentScoredWorkouts: Int,
            energySnapshotAsOf: Double?,
            energyProvisionalScores: Int,
            reconciliationLastPassAt: Double?,
            unscoredWorkouts: Int,
            unscoredWorkoutsBeforeConnection: Int,
            deadLetterPushes: Int,
            hevy: HevySwitch,
            ownHevy: (state: HevyConnection.State, connectedAt: Double)?
        ) in
            // `MAX(since)` restricted to `completed` rows (fixer pass H1):
            // `since` is rewritten by every state transition, including
            // `claimFailedWorkoutIDs`' own reclaim every retry pass, so a
            // permanently failing workout would otherwise keep pinning this
            // at "seconds ago" forever, hiding a Hevy feed that has actually
            // gone silent behind a workout that never once succeeded. A lift
            // logged here says nothing about Hevy, so it does not count.
            let lastIngestClaimAt = try Double.fetchOne(
                db,
                sql: """
                    SELECT MAX(since) FROM ingest
                    WHERE user_id = ? AND state = 'completed' AND workout_id NOT LIKE '\(LoggedWorkouts.idPrefix)%'
                    """,
                arguments: [user.rawValue]
            )
            // One that waits for its player's weight has not failed.
            let failedIngests = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM ingest WHERE user_id = ? AND state = 'failed' AND error IS NOT ?",
                arguments: [user.rawValue, IngestStatus.needsWeight]
            ) ?? 0
            let staleInFlight = try Int.fetchOne(
                db,
                sql: """
                    SELECT COUNT(*) FROM ingest
                    WHERE user_id = ? AND state = 'inFlight' AND since <= ?
                    """,
                arguments: [user.rawValue, staleInFlightCutoff]
            ) ?? 0
            // `<=`, not `<` (fixer pass L7): the same inclusive convention
            // every other window filter here already uses (`staleInFlight`'s
            // `since <= ?`, `unscoredWorkouts`'/`deadLetterPushes`' own
            // `>= ?`), so a row exactly at the cutoff is never the one
            // signal that reads differently depending on which side of the
            // window it names.
            let overdueEnergy = try Int.fetchOne(
                db,
                sql: """
                    SELECT COUNT(*) FROM recovery_energy_xp_outcome
                    WHERE user_id = ? AND status = 'pending' AND deadline_at <= ?
                    """,
                arguments: [user.rawValue, overdueEnergyCutoff]
            ) ?? 0
            let reconciliationLastPassAt = try Double.fetchOne(
                db,
                sql: "SELECT last_pass_at FROM reconciliation_cursor WHERE user_id = ?",
                arguments: [user.rawValue]
            )
            let energyRecentScoredWorkouts = try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM recovery_energy_xp_outcome
                WHERE user_id = ? AND status <> 'pending' AND finalized_at >= ? AND finalized_at <= ?
                """, arguments: [user.rawValue, recentScoreCutoff, now.timeIntervalSince1970]) ?? 0
            let energySnapshotAsOf = try Double.fetchOne(db,
                sql: "SELECT MAX(as_of) FROM recovery_energy_snapshot WHERE user_id = ?",
                arguments: [user.rawValue])
            // A phone/server correction changes status, tier and computed_at,
            // but keeps these original-score markers and finalized_at intact.
            // Historical neutral outcomes carry no cached-era original marker.
            let energyProvisionalScores = try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM recovery_energy_xp_outcome
                WHERE user_id = ? AND evidence_source = 'none' AND scored_status = 'neutralUnavailable'
                    AND finalized_at >= ? AND finalized_at <= ?
                """, arguments: [user.rawValue, provisionalScoreCutoff, now.timeIntervalSince1970]) ?? 0
            // Workouts still unscored right now (fixer pass H2), not merely
            // observed unscored inside some age window: `observed_at` is
            // written once and never refreshed, so a window against it would
            // let a permanently unscored workout "age out" to `ok` — the one
            // failure this signal exists to catch. `NOT EXISTS` against
            // `xp_award` is a read only: nothing here writes that table or
            // reads it any differently than `SQLiteReconciliationStore`
            // already does for its own scoring-fact lookups.
            //
            // One row per workout, however often Hevy saved it, saying whether
            // it dates from before the Hevy connection: saved before it, or
            // ended before it and edited since. Of those only the one brought
            // in at the connection is ever scored
            // (`docs/product/2026-09-08-workout-only-first-slice.md`, decision
            // 3), so the rest are not missing. One the import has queued is
            // wanted, whatever its dates: it was given a later one in Hevy.
            // With no connection recorded, every comparison is null and
            // nothing is left out. Hevy's copy of a lift logged here is not
            // missing either: it was paid under the other ID. Nor is one that
            // finished while the player had Hevy switched off.
            let unscoredIsBeforeConnection = try Bool.fetchAll(
                db,
                sql: """
                    SELECT COALESCE(MAX(
                        r.workout_id IS NOT connection.bootstrap_workout_id
                        AND queue.workout_id IS NULL
                        AND (r.hevy_updated_at < connection.connected_at
                            OR history.ended_at < connection.connected_at)
                    ), 0)
                    FROM workout_revision r
                    LEFT JOIN workout_import_state connection ON connection.user_id = r.user_id
                    LEFT JOIN workout_import_queue queue
                        ON queue.user_id = r.user_id AND queue.workout_id = r.workout_id
                    LEFT JOIN lift_history_workout history
                        ON history.user_id = r.user_id AND history.workout_id = r.workout_id
                    WHERE r.user_id = ? AND r.kind = 'unscored'
                        AND NOT EXISTS (
                            SELECT 1 FROM xp_award a
                            WHERE a.user_id = r.user_id AND a.workout_id = r.workout_id
                        )
                        AND NOT EXISTS (
                            SELECT 1 FROM logged_workout_repeat l
                            WHERE l.user_id = r.user_id AND l.workout_id = r.workout_id
                        )
                        AND NOT EXISTS (
                            SELECT 1 FROM hevy_workout_left_out o
                            WHERE o.user_id = r.user_id AND o.workout_id = r.workout_id
                        )
                    GROUP BY r.workout_id
                    """,
                arguments: [user.rawValue]
            )
            // Every kind's queue, from the outbox's own list, so a kind added
            // later is counted too. A retired device address fails every
            // notice already claimed for it, so it counts once, however many
            // it lost: replacing a phone is one event, not several faults. A
            // phone still in use registers again, and being refused again
            // under that new revision is another: Apple may be refusing them all.
            let queues = SQLiteNotificationEventKind.allCases
                .map {
                    """
                    SELECT state, created_at, platform, installation_id, registration_revision, failure_kind
                    FROM \($0.deliveryTable)
                    """
                }
                .joined(separator: " UNION ALL ")
            let deadLetterPushes = try Int.fetchOne(
                db,
                sql: """
                    SELECT COUNT(CASE WHEN failure_kind IS NOT 'invalid_token' THEN 1 END)
                        + COUNT(DISTINCT CASE WHEN failure_kind = 'invalid_token'
                            THEN platform || ':' || installation_id || ':' || registration_revision END)
                    FROM (\(queues)) WHERE state = 'dead_letter' AND created_at >= ?
                    """,
                arguments: [deadLetterCutoff]
            ) ?? 0

            var ownHevy: (state: HevyConnection.State, connectedAt: Double)?
            if let row = try Row.fetchOne(db, sql: "SELECT state, connected_at FROM hevy_connection WHERE user_id = ?",
                                          arguments: [user.rawValue]) {
                ownHevy = (HevyConnection.State(rawValue: row["state"]) ?? .refused, row["connected_at"])
            }

            return (
                lastIngestClaimAt, failedIngests, staleInFlight, overdueEnergy,
                energyRecentScoredWorkouts, energySnapshotAsOf, energyProvisionalScores,
                reconciliationLastPassAt,
                unscoredIsBeforeConnection.count(where: { !$0 }),
                unscoredIsBeforeConnection.count(where: { $0 }),
                deadLetterPushes, try hevySwitch(in: db, for: user), ownHevy
            )
        }

        // Each filesystem closure's error is caught on its own (fixer pass
        // L8): a throwing `archiveCount` must not also blank out
        // `filesystemUsePercent`, and neither may throw the whole
        // measurement — the route still needs every other signal's real
        // value even when the volume is unreadable. Absent entirely (L5)
        // reports as unmeasured, never as an error.
        var filesystemUsePercentValue: Double?
        var filesystemUseError: String?
        if let filesystemUsePercent {
            do {
                filesystemUsePercentValue = try filesystemUsePercent()
            } catch {
                filesystemUseError = String(describing: error)
            }
        }

        var archiveCountValue: Int?
        var archiveCountError: String?
        if let archiveCount {
            do {
                archiveCountValue = try archiveCount()
            } catch {
                archiveCountError = String(describing: error)
            }
        }

        return MonitoringMeasurements(
            lastIngestClaimAt: rows.lastIngestClaimAt.map(Date.init(timeIntervalSince1970:)),
            failedIngests: rows.failedIngests,
            staleInFlight: rows.staleInFlight,
            overdueEnergy: rows.overdueEnergy,
            energyRecentScoredWorkouts: rows.energyRecentScoredWorkouts,
            energySnapshotAsOf: rows.energySnapshotAsOf.map(Date.init(timeIntervalSince1970:)),
            energyProvisionalScores: rows.energyProvisionalScores,
            // A player's own Hevy cannot be late from before they connected it.
            reconciliationLastPassAt: rows.ownHevy
                .map { max($0.connectedAt, rows.reconciliationLastPassAt ?? $0.connectedAt) }
                .map(Date.init(timeIntervalSince1970:)) ?? rows.reconciliationLastPassAt.map(Date.init(timeIntervalSince1970:)),
            reconciliationIntervalSeconds: (reconciliationIntervalSeconds ?? 0) > 0
                ? reconciliationIntervalSeconds : nil,
            reconciliationReferenceAt: reconciliationReferenceAt,
            unscoredWorkouts: rows.unscoredWorkouts,
            unscoredWorkoutsBeforeConnection: rows.unscoredWorkoutsBeforeConnection,
            deadLetterPushes: rows.deadLetterPushes,
            filesystemUsePercent: filesystemUsePercentValue,
            archiveCount: archiveCountValue,
            filesystemUseError: filesystemUseError,
            archiveCountError: archiveCountError,
            hevyIsOff: !rows.hevy.isOn,
            hevyOnSince: rows.hevy.isOn ? rows.hevy.changedAt : nil,
            ownHevy: rows.ownHevy?.state
        )
    }
}
