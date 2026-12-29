import Foundation
import GRDB
import IronroadCore
import IronroadServer

public struct SQLiteKineticsStore: KineticsStore {
    private let database: IronroadDatabase
    public init(database: IronroadDatabase) { self.database = database }
    public func wallet(for user: UserID) async throws -> KineticsWallet {
        try await database.writer.read { db in try kineticsWallet(in: db, for: user) }
    }
}

/// Everything ever forged and still standing. Spending is not in it: see
/// `kinetics_ledger` (`KineticsLedger.swift`).
func bankedKineticsUnits(in db: Database, for user: UserID) throws -> Int64 {
    try Int64.fetchOne(db, sql: "SELECT COALESCE(SUM(current_units), 0) FROM kinetics_forge WHERE user_id = ?",
                      arguments: [user.rawValue]) ?? 0
}

/// Called inside the XP writer's transaction. No historical backfill or independent mint endpoint.
@discardableResult
func forgeKinetics(workoutID: String, xp: Double, occurredAt: Date,
                   in db: Database, for user: UserID) throws -> KineticsForgeReceipt? {
    if let receipt = try readKineticsReceipt(workoutID: workoutID, in: db, for: user) { return receipt }
    let cutover = try Double.fetchOne(db, sql: "SELECT enabled_at FROM kinetics_policy WHERE id = 1")!
    guard occurredAt.timeIntervalSince1970 >= cutover else { return nil }
    let receipt = try Kinetics.forge(xp: xp, bankedUnits: bankedKineticsUnits(in: db, for: user),
                                     ledgerThousandths: kineticsLedgerThousandths(in: db, for: user))
    try db.execute(sql: """
        INSERT INTO kinetics_forge
          (user_id, workout_id, current_units, eligible_units, forged, remainder_before, remainder_after, balance_after)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, workoutID, receipt.eligibleUnits, receipt.eligibleUnits,
                           receipt.forged, receipt.remainderBefore, receipt.remainderAfter, receipt.balanceAfter])
    return receipt
}

func readKineticsReceipt(workoutID: String, in db: Database, for user: UserID) throws -> KineticsForgeReceipt? {
    guard let row = try Row.fetchOne(db, sql: "SELECT * FROM kinetics_forge WHERE user_id = ? AND workout_id = ?",
                                    arguments: [user.rawValue, workoutID]) else { return nil }
    let receipt = KineticsForgeReceipt(eligibleUnits: row["eligible_units"], forged: row["forged"],
        remainderBefore: row["remainder_before"], remainderAfter: row["remainder_after"], balanceAfter: row["balance_after"])
    try receipt.validate()
    return receipt
}

/// Same stored, finalized XP as the outcome: progression + muscle memory, then Energy.
///
/// Addendum Task A3: an activity's own id never has a
/// `recovery_energy_xp_outcome` row of its own — that table is keyed by real
/// Hevy workout ids. A Hevy-founded activity's Energy status and multiplier
/// are read from the workout its `energy_workout_id` names instead; a
/// Health-founded activity (that column NULL) matches nothing there, and the
/// multiplier below correctly defaults to the neutral 1.
func kineticsEligibleXP(workoutID: String, in db: Database, for user: UserID) throws -> Double {
    var energyLookupID = workoutID
    if ActivityAwards.isActivityAwardID(workoutID),
       let activityRow = try Row.fetchOne(db, sql: "SELECT energy_workout_id FROM activity WHERE user_id = ? AND activity_id = ?",
                                          arguments: [user.rawValue, workoutID]),
       let energyWorkoutID = activityRow["energy_workout_id"] as String? {
        energyLookupID = energyWorkoutID
    }
    let row = try Row.fetchOne(db, sql: """
        SELECT
          COALESCE((SELECT SUM(xp) FROM xp_event WHERE user_id = ? AND workout_id = ? AND kind = 'earned'), 0) +
          COALESCE((SELECT SUM(xp_bonus) FROM muscle_memory_event WHERE user_id = ? AND workout_id = ?), 0) AS xp,
          (SELECT status FROM recovery_energy_xp_outcome WHERE user_id = ? AND workout_id = ?) AS status,
          (SELECT multiplier_numerator * 1.0 / multiplier_denominator FROM recovery_energy_xp_outcome
            WHERE user_id = ? AND workout_id = ?) AS multiplier
        """, arguments: [user.rawValue, workoutID, user.rawValue, workoutID,
                           user.rawValue, energyLookupID, user.rawValue, energyLookupID])!
    let status: String? = row["status"]
    guard status != "pending" else { return 0 }
    return (row["xp"] as Double) * ((row["multiplier"] as Double?) ?? 1)
}

/// Replays may correct eligible earnings, but never create eligibility or rewrite the original celebration.
/// It never touches `kinetics_ledger`: what was sold and bought stands.
/// An activity's forge was priced once, at settlement, and stands (D5): a
/// later revision moves XP but never reconciles Kinetics already forged.
func reconcileKinetics(in db: Database, for user: UserID) throws {
    let ids = try String.fetchAll(db, sql: """
        SELECT workout_id FROM kinetics_forge WHERE user_id = ? AND workout_id NOT LIKE '\(ActivityAwards.idPrefix)%'
        """, arguments: [user.rawValue])
    for id in ids {
        let units = try Kinetics.units(forXP: kineticsEligibleXP(workoutID: id, in: db, for: user))
        try db.execute(sql: "UPDATE kinetics_forge SET current_units = ? WHERE user_id = ? AND workout_id = ?",
                       arguments: [units, user.rawValue, id])
    }
}
