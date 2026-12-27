import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Logging

/// The phone's derived Energy timeline. All acceptance, comparison and pruning
/// share one writer transaction, including competing PUTs for the same ID.
public struct SQLiteRecoveryEnergySnapshotStore: RecoveryEnergySnapshotStore {
    private let database: IronroadDatabase
    private let logger: Logger

    public init(database: IronroadDatabase, logger: Logger = Logger(label: "ironroad.energy-snapshots")) {
        self.database = database
        self.logger = logger
    }

    public func store(_ payload: RecoveryEnergySnapshotUploadPayload, body: Data, receivedAt: Date,
                      for user: UserID) async throws -> RecoveryEnergySnapshotStoreResult {
        try await database.writer.write { db in
            do { try payload.validated() }
            catch RecoveryEnergySnapshotValidationError.unsupportedSchemaVersion,
                  RecoveryEnergySnapshotValidationError.unsupportedEnergyRulesVersion {
                return rejected("version")
            } catch { return rejected("structure") }
            // Limit timestamps to RFC 3339's four-digit year range. Merely
            // finite extremes can overflow tick indexes when this cache is read.
            guard Self.isRepresentable(payload.asOf), Self.isRepresentable(payload.passiveAnchor) else {
                return rejected("structure")
            }
            guard body.count <= 4 * 1024 else { return rejected("size") }
            let digest = SHA256.hexDigest(Array(body))
            if let existing = try Row.fetchOne(db, sql: """
                SELECT body_sha256, received_at FROM recovery_energy_snapshot
                WHERE user_id = ? AND snapshot_id = ?
                """, arguments: [user.rawValue, payload.snapshotID]) {
                guard existing["body_sha256"] as String == digest else { return .conflict }
                let originalDate = Date(timeIntervalSince1970: existing["received_at"])
                try logAccepted("duplicate", payload: payload, receivedAt: receivedAt, user: user, in: db)
                // No UPDATE or prune: an aged retry retains its original receipt.
                return .duplicate(.init(snapshotID: payload.snapshotID, disposition: .duplicate, receivedAt: originalDate))
            }
            guard Self.isRepresentable(receivedAt) else { return rejected("clock skew") }
            let age = receivedAt.timeIntervalSince(payload.asOf)
            guard age >= -300, age <= 3600 else { return rejected("clock skew") }
            let highWater = try Self.highWater(for: user, in: db)
            guard payload.workoutCursor <= highWater else { return rejected("cursor ahead") }
            // A claim to have applied a revision that does not exist yet would
            // mark this reading clean of revisions recorded later.
            if let revisionCursor = payload.costRevisionCursor {
                let revisionHighWater = try Int64.fetchOne(db, sql: """
                    SELECT COALESCE(MAX(sequence), 0) FROM recovery_energy_debit_revision WHERE user_id = ?
                    """, arguments: [user.rawValue]) ?? 0
                guard revisionCursor <= revisionHighWater else { return rejected("cursor ahead") }
            }
            try db.execute(sql: """
                INSERT INTO recovery_energy_snapshot (
                    user_id, snapshot_id, schema_version, store_instance_id, ledger_revision,
                    energy_rules_version, balance, as_of, workout_cursor, passive_anchor, received_at, body_sha256,
                    sleep_source, time_zone_identifier, cost_revision_cursor
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, payload.snapshotID, payload.schemaVersion, payload.storeInstanceID,
                    payload.ledgerRevision, payload.energyRulesVersion, payload.balance, payload.asOf.timeIntervalSince1970,
                    payload.workoutCursor, payload.passiveAnchor.timeIntervalSince1970, receivedAt.timeIntervalSince1970, digest,
                    payload.sleepSource?.rawValue, payload.timeZoneIdentifier, payload.costRevisionCursor])
            try Self.prune(for: user, receivedAt: receivedAt, in: db)
            try logAccepted("stored", payload: payload, receivedAt: receivedAt, user: user, in: db)
            return .stored(.init(snapshotID: payload.snapshotID, disposition: .stored, receivedAt: receivedAt))
        }
    }

    /// Keep snapshots referenced by cached outcomes or immutable check evidence.
    /// Fourteen days is a cache pruning threshold, not when a reading stops
    /// counting: that is `longestUsableEnergyReading` before the workout began,
    /// or never for a phone with Sleep recovery off.
    static func prune(for user: UserID, receivedAt: Date, in db: Database) throws {
        try db.execute(sql: """
            DELETE FROM recovery_energy_snapshot
            WHERE user_id = ? AND as_of < ?
              AND id <> (SELECT id FROM recovery_energy_snapshot WHERE user_id = ?
                         ORDER BY as_of DESC, id DESC LIMIT 1)
              AND NOT EXISTS (SELECT 1 FROM recovery_energy_xp_outcome outcome
                              WHERE outcome.user_id = recovery_energy_snapshot.user_id
                                AND outcome.energy_snapshot_row = recovery_energy_snapshot.id)
              AND NOT EXISTS (SELECT 1 FROM recovery_energy_check check_row
                              WHERE check_row.user_id = recovery_energy_snapshot.user_id
                                AND check_row.snapshot_row = recovery_energy_snapshot.id)
            """, arguments: [user.rawValue, receivedAt.timeIntervalSince1970 - 14 * 86400, user.rawValue])
    }

    private static func isRepresentable(_ date: Date) -> Bool {
        let value = date.timeIntervalSince1970
        return value.isFinite && value >= -62_135_596_800 && value < 253_402_300_800
    }

    private static func highWater(for user: UserID, in db: Database) throws -> Int64 {
        try Int64.fetchOne(db, sql: "SELECT COALESCE(MAX(sequence), 0) FROM recovery_energy_workout_debit WHERE user_id = ?",
                          arguments: [user.rawValue]) ?? 0
    }

    private func logAccepted(_ disposition: String, payload: RecoveryEnergySnapshotUploadPayload,
                             receivedAt: Date, user: UserID, in db: Database) throws {
        let gap = max(0, try Self.highWater(for: user, in: db) - payload.workoutCursor)
        let age = receivedAt.timeIntervalSince(payload.asOf)
        logger.info("Energy snapshot stored", metadata: [
            "disposition": .string(disposition), "age_seconds": .string(age.isFinite ? String(age) : "unavailable"),
            "cursor_gap": .string(String(gap))
        ])
    }

    private func rejected(_ reason: String) -> RecoveryEnergySnapshotStoreResult {
        logger.warning("Energy snapshot rejected", metadata: ["reason": .string(reason)])
        return .invalid(reason)
    }
}
