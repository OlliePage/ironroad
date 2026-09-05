import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteJourneyStoreError: Error, Equatable {
    case invalidDate
}

/// The map's read model and its one genuinely new persisted state.
///
/// Move Points and position are both projections, never a second ledger:
/// `awards(for:)` recomputes every workout's Move Points live from the
/// immutable `workout_set_xp` trace and that workout's *current* Energy
/// outcome, exactly as `SQLiteStores.readTotals` projects XP totals. Nothing
/// here writes to `xp_event`, `xp_award` or `workout_set_xp`; the only table
/// this store ever inserts into is the append-only `journey_spend` log.
public struct SQLiteJourneyStore: JourneyStore, Sendable {
    /// The MVP's one authored region. A second region turns this into a
    /// per-account "current region" lookup; there is nowhere else to read
    /// one from yet.
    static let currentRegionID = "lowlands"

    let database: IronroadDatabase
    let constants: Journey.Constants

    public init(
        database: IronroadDatabase,
        constants: Journey.Constants = .default
    ) {
        self.database = database
        self.constants = constants
    }

    public func state(for user: UserID) async throws -> JourneyStatePayload {
        try await database.writer.read { db in
            let awards = try self.readAwards(db, for: user)
            let spends = try self.readSpends(db, for: user)
            return self.state(
                regionID: Self.currentRegionID, awards: awards, spends: spends
            )
        }
    }

    public func spend(
        regionID: String,
        toLeg: Int,
        ordinal: Int64,
        at date: Date,
        for user: UserID
    ) async throws -> JourneySpendResult {
        guard date.timeIntervalSince1970.isFinite else {
            throw SQLiteJourneyStoreError.invalidDate
        }
        guard let legCount = constants.regionLegCount(for: regionID) else {
            return .unknownRegion
        }
        return try await database.writer.write { db in
            let awards = try self.readAwards(db, for: user)
            let spends = try self.readSpends(db, for: user)
            let position = Journey.position(spends: spends)
            let balance = Journey.balance(awards: awards, spends: spends)
            let lastOrdinal = spends.map(\.ordinal).max() ?? 0

            guard ordinal == lastOrdinal + 1 else { return .wrongOrdinal }
            // Legs are indexed from 0, so the furthest reachable leg is legCount - 1.
            guard toLeg > position, toLeg < legCount else { return .invalidLeg }

            let cost = (toLeg - position) * constants.movePointsPerLeg
            guard cost <= balance else { return .insufficientMovePoints }

            try db.execute(
                sql: """
                    INSERT INTO journey_spend
                        (user_id, ordinal, region_id, from_leg, to_leg, cost, spent_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    user.rawValue, ordinal, regionID, position, toLeg, cost,
                    date.timeIntervalSince1970
                ]
            )

            let newSpends = spends + [
                Journey.Spend(ordinal: ordinal, legs: toLeg - position, cost: cost)
            ]
            return .spent(self.state(
                regionID: regionID, awards: awards, spends: newSpends
            ))
        }
    }

    private func state(
        regionID: String,
        awards: [Journey.Award],
        spends: [Journey.Spend]
    ) -> JourneyStatePayload {
        let balance = Journey.balance(awards: awards, spends: spends)
        let position = Journey.position(spends: spends)
        let spendable = constants.movePointsPerLeg > 0
            ? balance / constants.movePointsPerLeg
            : 0
        return JourneyStatePayload(
            balance: balance, position: position, regionID: regionID,
            spendable: spendable
        )
    }

    /// One award per workout that has ever contributed set XP, excluding any
    /// workout whose Energy outcome is still `pending` — that exclusion,
    /// not a zeroed value, is how a pending outcome contributes nothing.
    /// Reprocessing a workout replays into the same figure because the fold
    /// is over `workout_set_xp`, an immutable append-only trace, joined
    /// live to whatever the workout's outcome currently is.
    func readAwards(_ db: Database, for user: UserID) throws -> [Journey.Award] {
        try Row.fetchAll(
            db,
            sql: """
                SELECT ws.workout_id AS workout_id,
                       SUM(ws.xp) AS base_xp,
                       outcome.status AS status,
                       outcome.multiplier_numerator AS multiplier_numerator,
                       outcome.multiplier_denominator AS multiplier_denominator
                FROM workout_set_xp ws
                LEFT JOIN recovery_energy_xp_outcome outcome
                  ON outcome.workout_id = ws.workout_id
                 AND outcome.user_id = ws.user_id
                WHERE ws.user_id = ?
                GROUP BY ws.workout_id
                """,
            arguments: [user.rawValue]
        ).compactMap { row -> Journey.Award? in
            // Only a terminal outcome contributes. A pending one, and a
            // workout with no outcome row at all, contribute nothing rather
            // than a provisional figure at full multiplier.
            let status: String? = row["status"]
            guard status == RecoveryEnergyXPStatus.applied.rawValue
                || status == RecoveryEnergyXPStatus.neutralUnavailable.rawValue
            else { return nil }
            let workoutID: String = row["workout_id"]
            let baseXP: Double = row["base_xp"]
            let numerator: Int? = row["multiplier_numerator"]
            let denominator: Int? = row["multiplier_denominator"]
            let multiplier: Double
            if let numerator, let denominator, denominator != 0 {
                multiplier = Double(numerator) / Double(denominator)
            } else {
                multiplier = 1.0
            }
            let movePoints = Journey.movePoints(
                baseSessionXP: baseXP, multiplier: multiplier, constants: constants
            )
            return Journey.Award(workoutID: workoutID, movePoints: movePoints)
        }
    }

    func readSpends(_ db: Database, for user: UserID) throws -> [Journey.Spend] {
        try Row.fetchAll(
            db,
            sql: """
                SELECT ordinal, from_leg, to_leg, cost
                FROM journey_spend
                WHERE user_id = ?
                ORDER BY ordinal ASC
                """,
            arguments: [user.rawValue]
        ).map { row in
            let fromLeg: Int = row["from_leg"]
            let toLeg: Int = row["to_leg"]
            return Journey.Spend(
                ordinal: row["ordinal"], legs: toLeg - fromLeg, cost: row["cost"]
            )
        }
    }
}
