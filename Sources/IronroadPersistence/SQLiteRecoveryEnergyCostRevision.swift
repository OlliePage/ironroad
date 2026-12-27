import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// How a debit is priced now. A cost revision (v76) replaces the stored cost
/// everywhere the server derives a balance or shows a workout's cost; only the
/// immutable debit feed keeps the original. Migration suites still score
/// workouts on schemas older than v76, so those read the stored cost.
struct EffectiveDebitCostSQL {
    let join: String
    let cost: String
    let formulaVersion: String
    let originalCostWhenRevised: String

    init(debit alias: String = "debit", in db: Database) throws {
        if try db.tableExists("recovery_energy_debit_revision") {
            join = """
                LEFT JOIN recovery_energy_debit_revision revision
                  ON revision.user_id = \(alias).user_id AND revision.workout_id = \(alias).workout_id
                """
            cost = "COALESCE(revision.revised_cost, \(alias).cost)"
            formulaVersion = "COALESCE(revision.formula_version, \(alias).formula_version)"
            originalCostWhenRevised = "CASE WHEN revision.workout_id IS NULL THEN NULL ELSE \(alias).cost END"
        } else {
            join = ""
            cost = "\(alias).cost"
            formulaVersion = "\(alias).formula_version"
            originalCostWhenRevised = "NULL"
        }
    }
}

/// How long before a workout began a reading can have been taken and still say
/// what the player started with. Energy comes from the iPhone, and with it left
/// at home or unopened the server sees every cost but none of the sleep since,
/// so the older the reading, the further its estimate falls below the truth.
let longestUsableEnergyReading: TimeInterval = 72 * 60 * 60

/// The reading a workout is scored from: the newest usable one before
/// `startedAt`, or nil if there is none or it is too old. First scoring, the
/// sweep and the re-price all ask here, so none of them undoes another.
///
/// The age is tested after the newest is found, never in the query, so an older
/// reading cannot step forward in its place. It runs to the workout's start,
/// which stays put however late the workout arrives or the sweep looks again.
func cachedEnergySnapshotRow(before startedAt: Date, for user: UserID, in db: Database) throws -> Row? {
    guard let row = try newestCleanEnergySnapshotRow(before: startedAt, for: user, in: db),
          !isTooOld(row, for: startedAt) else { return nil }
    return row
}

/// For the log, when a workout found no reading because it was too old: how
/// long before the start that reading was taken, and the iPhone's newest by
/// then. They differ only when newer readings were passed over for holding an
/// old price. Nil when age was not the reason.
func tooOldEnergyReading(before startedAt: Date, for user: UserID,
                         in db: Database) throws -> (age: TimeInterval, newestAge: TimeInterval)? {
    guard let row = try newestCleanEnergySnapshotRow(before: startedAt, for: user, in: db),
          isTooOld(row, for: startedAt),
          let newest = try Double.fetchOne(db, sql: """
              SELECT MAX(as_of) FROM recovery_energy_snapshot WHERE user_id = ? AND as_of < ?
              """, arguments: [user.rawValue, startedAt.timeIntervalSince1970]) else { return nil }
    let start = startedAt.timeIntervalSince1970
    return (age: start - (row["as_of"] as Double), newestAge: start - newest)
}

/// With Sleep recovery off the server adds a standard night for each morning,
/// so those readings keep up however old they are. Without a time zone it knows
/// it cannot, and they go old like the rest.
private func isTooOld(_ row: Row, for startedAt: Date) -> Bool {
    let reading = rollForwardSnapshot(from: row)
    return reading.assumedNightTimeZone == nil
        && startedAt.timeIntervalSince(reading.asOf) > longestUsableEnergyReading
}

/// The newest phone reading strictly before `startedAt` that is a valid
/// starting balance for a server replay, whatever its age.
///
/// A reading taken after a debit was synced holds that debit's cost baked in,
/// already clamped at the floor. If the debit is later re-priced and the phone
/// had not applied the revision when it took the reading, no arithmetic can
/// recover the true balance (13 Oct: 78 - 107 clamped at -25 lost 4 points, so
/// adding back 87 overstates it). Such a reading is skipped, and the replay
/// starts from the last reading before the re-priced debit instead.
private func newestCleanEnergySnapshotRow(before startedAt: Date, for user: UserID, in db: Database) throws -> Row? {
    let clean = try db.tableExists("recovery_energy_debit_revision") ? """
        AND NOT EXISTS (
            SELECT 1 FROM recovery_energy_debit_revision revision
            JOIN recovery_energy_workout_debit debit
              ON debit.user_id = revision.user_id AND debit.workout_id = revision.workout_id
            WHERE revision.user_id = snapshot.user_id
              AND debit.sequence <= snapshot.workout_cursor
              AND revision.sequence > COALESCE(snapshot.cost_revision_cursor, 0))
        """ : ""
    return try Row.fetchOne(db, sql: """
        SELECT snapshot.* FROM recovery_energy_snapshot snapshot
        WHERE snapshot.user_id = ? AND snapshot.as_of < ? \(clean)
        ORDER BY snapshot.as_of DESC, snapshot.id DESC LIMIT 1
        """, arguments: [user.rawValue, startedAt.timeIntervalSince1970])
}

/// The roll-forward starting point a stored reading describes. A v3 phone
/// with Sleep recovery off credits a standard night each local 07:00, which
/// the server adds as surely as passive ticks. A zone this host cannot
/// resolve falls back to no nights, the conservative lower bound.
func rollForwardSnapshot(from row: Row) -> RecoveryEnergyRollForward.Snapshot {
    let source: String? = row["sleep_source"]
    let zone = source == RecoveryEnergySnapshotUploadPayload.SleepSource.assumed.rawValue
        ? (row["time_zone_identifier"] as String?).flatMap(TimeZone.init(identifier:)) : nil
    return RecoveryEnergyRollForward.Snapshot(balance: row["balance"],
        asOf: Date(timeIntervalSince1970: row["as_of"]), workoutCursor: row["workout_cursor"],
        passiveAnchor: Date(timeIntervalSince1970: row["passive_anchor"]), assumedNightTimeZone: zone)
}

/// Every debit a reading does not yet contain that falls between its passive
/// anchor and the workout's start, priced as the server prices it now. The
/// rows double as the calculation receipt's record of what was used.
func readRollForwardDebitRows(after cursor: Int64, excluding workoutID: String, from anchor: Date,
                              before startedAt: Date, for user: UserID, in db: Database) throws -> [Row] {
    let effective = try EffectiveDebitCostSQL(in: db)
    return try Row.fetchAll(db, sql: """
        SELECT debit.sequence, debit.workout_id, debit.occurred_at, \(effective.cost) AS cost,
               \(effective.formulaVersion) AS formula_version,
               \(effective.originalCostWhenRevised) AS revised_from_cost
        FROM recovery_energy_workout_debit debit
        \(effective.join)
        WHERE debit.user_id = ? AND debit.sequence > ? AND debit.workout_id <> ?
          AND debit.occurred_at >= ? AND debit.occurred_at < ?
        ORDER BY debit.sequence
        """, arguments: [user.rawValue, cursor, workoutID, anchor.timeIntervalSince1970, startedAt.timeIntervalSince1970])
}

public enum SQLiteRecoveryEnergyCostRevisionError: Error, Equatable {
    case invalidCursor(Int64)
    case invalidLimit(Int)
    case invalidStoredRevision(sequence: Int64)
}

/// The insertion-cursor feed of workout cost revisions, read by phones that
/// know rules v3. It never changes the debit feed older phones read.
public struct SQLiteRecoveryEnergyCostRevisionStore: WorkoutEnergyCostRevisionStore {
    private let database: IronroadDatabase
    private let constants: WorkoutEnergyDebitConstants

    public init(database: IronroadDatabase, constants: WorkoutEnergyDebitConstants = .default) {
        self.database = database
        self.constants = constants
    }

    public func revisions(after sequence: Int64, limit: Int,
                          for user: UserID) async throws -> RecoveryEnergyWorkoutCostRevisionPagePayload {
        guard sequence >= 0 else { throw SQLiteRecoveryEnergyCostRevisionError.invalidCursor(sequence) }
        guard (1...constants.maximumLimit).contains(limit) else {
            throw SQLiteRecoveryEnergyCostRevisionError.invalidLimit(limit)
        }
        let fetched = try await database.writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT sequence, workout_id, revised_cost, formula_version
                FROM recovery_energy_debit_revision
                WHERE user_id = ? AND sequence > ?
                ORDER BY sequence LIMIT ?
                """, arguments: [user.rawValue, sequence, limit + 1]).map { row in
                let revision = RecoveryEnergyWorkoutCostRevisionPayload(sequence: row["sequence"],
                    workoutID: row["workout_id"], cost: row["revised_cost"], formulaVersion: row["formula_version"])
                do { return try revision.validated() } catch {
                    throw SQLiteRecoveryEnergyCostRevisionError.invalidStoredRevision(sequence: revision.sequence)
                }
            }
        }
        let page = Array(fetched.prefix(limit))
        return RecoveryEnergyWorkoutCostRevisionPagePayload(revisions: page,
            nextCursor: page.last?.sequence ?? sequence, hasMore: fetched.count > limit)
    }
}
