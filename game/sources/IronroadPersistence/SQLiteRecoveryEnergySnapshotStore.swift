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
            if let keeper = try energyKeeper(for: user, in: db), keeper.storeInstanceID != payload.storeInstanceID {
                let silence = receivedAt.timeIntervalSince(keeper.heardFromAt)
                if let continues = payload.continuesSnapshotID {
                    let newest = try Double.fetchOne(db,
                        sql: "SELECT MAX(as_of) FROM recovery_energy_snapshot WHERE user_id = ?", arguments: [user.rawValue])
                    guard RecoveryEnergyKeeping.mayTakeOver(claimant: payload.sleepSource, keeper: keeper.sleepSource,
                                                            keeperSilentFor: silence),
                          let base = try energyReadingToCarryOn(for: user, in: db),
                          base["snapshot_id"] as String == continues,
                          let newest, payload.asOf.timeIntervalSince1970 > newest
                    else { return keptElsewhere(claimed: true) }
                    // Fewer workouts than its own starting point would charge some twice.
                    guard payload.workoutCursor >= base["workout_cursor"] as Int64 else { return rejected("cursor behind") }
                } else if silence < RecoveryEnergyKeeping.longSilence {
                    // A build from before keepers cannot carry a reading on, so it
                    // waits until the keeper is plainly gone.
                    return keptElsewhere(claimed: false)
                }
                logger.info("Energy changed keeper", metadata: [
                    "carried_on": .string(String(payload.continuesSnapshotID != nil)), "silent_seconds": .string(String(silence))
                ])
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

    public func reading(for user: UserID) async throws -> RecoveryEnergyReadingPayload {
        try await database.writer.read { db in
            guard let keeper = try energyKeeper(for: user, in: db),
                  let row = try energyReadingToCarryOn(for: user, in: db) else { return .init(keeper: nil, reading: nil) }
            let asOf = Date(timeIntervalSince1970: row["as_of"])
            let passiveAnchor = Date(timeIntervalSince1970: row["passive_anchor"])
            let receivedAt = Date(timeIntervalSince1970: row["received_at"])
            let reading = RecoveryEnergyReadingPayload.Reading(
                snapshotID: row["snapshot_id"], storeInstanceID: row["store_instance_id"],
                energyRulesVersion: row["energy_rules_version"], balance: row["balance"], asOf: asOf,
                workoutCursor: row["workout_cursor"], passiveAnchor: passiveAnchor, sleepSource: sleepSource(of: row),
                timeZoneIdentifier: row["time_zone_identifier"], costRevisionCursor: row["cost_revision_cursor"],
                receivedAt: receivedAt)
            return .init(keeper: .init(storeInstanceID: keeper.storeInstanceID, sleepSource: keeper.sleepSource,
                                       heardFromAt: keeper.heardFromAt), reading: reading)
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

    private func keptElsewhere(claimed: Bool) -> RecoveryEnergySnapshotStoreResult {
        // Expected whenever two devices are in use, so not a warning.
        logger.info("Energy snapshot kept elsewhere", metadata: ["claimed": .string(String(claimed))])
        return .keptElsewhere
    }

    private func rejected(_ reason: String) -> RecoveryEnergySnapshotStoreResult {
        logger.warning("Energy snapshot rejected", metadata: ["reason": .string(reason)])
        return .invalid(reason)
    }
}

/// The ledger that keeps a player's Energy. Only the keeper's readings are
/// ever stored, so the newest row names it; there is nothing else to record.
struct EnergyKeeper {
    let storeInstanceID: String
    let sleepSource: RecoveryEnergySnapshotUploadPayload.SleepSource?
    let heardFromAt: Date
}

/// Nil before a player's first reading, and on the schemas older than v69
/// that some migration tests still score on.
func energyKeeper(for user: UserID, in db: Database) throws -> EnergyKeeper? {
    guard try db.tableExists("recovery_energy_snapshot"),
          let row = try Row.fetchOne(db, sql: """
              SELECT * FROM recovery_energy_snapshot WHERE user_id = ? ORDER BY id DESC LIMIT 1
              """, arguments: [user.rawValue]) else { return nil }
    return EnergyKeeper(storeInstanceID: row["store_instance_id"],
        sleepSource: sleepSource(of: row), heardFromAt: Date(timeIntervalSince1970: row["received_at"]))
}

private func sleepSource(of row: Row) -> RecoveryEnergySnapshotUploadPayload.SleepSource? {
    (row["sleep_source"] as String?).flatMap(RecoveryEnergySnapshotUploadPayload.SleepSource.init(rawValue:))
}

/// The reading another device carries on from: the newest that holds no
/// workout at a price since revised, or the newest of all if every one does.
/// Unlike `cachedEnergySnapshotRow` this has no age limit: an old reading is a
/// poor basis for a score but still a far better start than 100.
func energyReadingToCarryOn(for user: UserID, in db: Database) throws -> Row? {
    try Row.fetchOne(db, sql: """
        SELECT snapshot.*, EXISTS (
            SELECT 1 FROM recovery_energy_debit_revision revision
            JOIN recovery_energy_workout_debit debit
              ON debit.user_id = revision.user_id AND debit.workout_id = revision.workout_id
            WHERE revision.user_id = snapshot.user_id
              AND debit.sequence <= snapshot.workout_cursor
              AND revision.sequence > COALESCE(snapshot.cost_revision_cursor, 0)) AS holds_old_price
        FROM recovery_energy_snapshot snapshot
        WHERE snapshot.user_id = ?
        ORDER BY holds_old_price, snapshot.as_of DESC, snapshot.id DESC LIMIT 1
        """, arguments: [user.rawValue])
}
