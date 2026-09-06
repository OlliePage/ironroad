import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteJourneyStoreError: Error, Equatable {
    case invalidDate
}

/// The map's read model and its two persisted states: the append-only spend
/// log (`journey_spend`, `v13-journey-spend-log`) and the append-only node
/// behaviour audit (`journey_node_event`, `v20-journey-node-event`).
///
/// Move Points and position are both projections, never a second ledger:
/// `awards(for:)` recomputes every workout's Move Points live from the
/// immutable `workout_set_xp` trace and that workout's *current* Energy
/// outcome, exactly as `SQLiteStores.readTotals` projects XP totals. Nothing
/// here writes to `xp_event`, `xp_award` or `workout_set_xp`.
///
/// `spend` also runs whatever behaviour every leg walked through has
/// (Decisions 2–5 of `docs/superpowers/plans/2026-09-06-node-behaviours.md`)
/// inside the same write transaction as the `journey_spend` insert, so a
/// behaviour failure rolls back the spend that reached it along with it.
public struct SQLiteJourneyStore: JourneyStore, Sendable {
    /// The MVP's one authored region. A second region turns this into a
    /// per-account "current region" lookup; there is nowhere else to read
    /// one from yet.
    static let currentRegionID = "lowlands"

    let database: IronroadDatabase
    let constants: Journey.Constants
    let nodeRules: JourneyNodeRules
    /// The clue-scroll plan's granting seam (Decision 5): built in parallel
    /// on `v21-clue-scroll` and wired by the architect once both land — this
    /// type never references that plan's own types, only `Database`,
    /// `UserID`, `Date` and a plain `sourceRef` string, and gets back only
    /// the granted scroll's own reference, or nil. `nil` (composition's
    /// default today) falls back to a lamp, so an event node always pays
    /// something even before the seam is wired.
    let grantClueScroll: (@Sendable (_ db: Database, _ user: UserID, _ at: Date, _ sourceRef: String) throws -> String?)?

    public init(
        database: IronroadDatabase,
        constants: Journey.Constants = .default,
        nodeRules: JourneyNodeRules = .default,
        grantClueScroll: (@Sendable (_ db: Database, _ user: UserID, _ at: Date, _ sourceRef: String) throws -> String?)? = nil
    ) {
        self.database = database
        self.constants = constants
        self.nodeRules = nodeRules
        self.grantClueScroll = grantClueScroll
    }

    public func state(for user: UserID) async throws -> JourneyStatePayload {
        try await database.writer.read { db in
            let awards = try self.readAwards(db, for: user)
            let spends = try self.readSpends(db, for: user)
            let respawnLeg = try self.readRespawnLeg(db, regionID: Self.currentRegionID, for: user)
            return self.state(
                regionID: Self.currentRegionID, awards: awards, spends: spends,
                respawnLeg: respawnLeg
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

            // Decision 2: arrival is every node walked through, not only the
            // one landed on, in order, inside this same write transaction —
            // a behaviour failure rolls back the spend that got here too.
            let legs = Journey.arrivals(from: position, to: toLeg)
            let arrivals = try self.runArrivalBehaviours(
                db, regionID: regionID, legs: legs, ordinal: ordinal, at: date, for: user
            )

            let newSpends = spends + [
                Journey.Spend(ordinal: ordinal, legs: toLeg - position, cost: cost)
            ]
            let respawnLeg = try self.readRespawnLeg(db, regionID: regionID, for: user)
            let state = self.state(
                regionID: regionID, awards: awards, spends: newSpends, respawnLeg: respawnLeg
            )
            return .spent(JourneySpendResponsePayload(state: state, arrivals: arrivals))
        }
    }

    private func state(
        regionID: String,
        awards: [Journey.Award],
        spends: [Journey.Spend],
        respawnLeg: Int?
    ) -> JourneyStatePayload {
        let balance = Journey.balance(awards: awards, spends: spends)
        let position = Journey.position(spends: spends)
        let spendable = constants.movePointsPerLeg > 0
            ? balance / constants.movePointsPerLeg
            : 0
        let nodeKind = constants.nodeKind(regionID: regionID, leg: position)?.rawValue
            ?? JourneyNodeKind.waypoint.rawValue
        return JourneyStatePayload(
            balance: balance, position: position, regionID: regionID,
            spendable: spendable, respawnLeg: respawnLeg, nodeKind: nodeKind
        )
    }

    // MARK: Node behaviours (Decisions 2–5)

    /// Runs every leg's behaviour, in order, and builds the wire-facing
    /// arrival list. Pure orchestration: each behaviour's own persistence
    /// and once-only enforcement lives in `runBehaviour` and the helpers
    /// below it.
    private func runArrivalBehaviours(
        _ db: Database, regionID: String, legs: [Int], ordinal: Int64, at date: Date,
        for user: UserID
    ) throws -> [JourneyArrivalPayload] {
        var arrivals: [JourneyArrivalPayload] = []
        arrivals.reserveCapacity(legs.count)
        for leg in legs {
            let kind = constants.nodeKind(regionID: regionID, leg: leg) ?? .waypoint
            let outcome = try runBehaviour(
                db, kind: kind, regionID: regionID, leg: leg, ordinal: ordinal, at: date, for: user
            )
            arrivals.append(JourneyArrivalPayload(leg: leg, kind: kind.rawValue, outcome: outcome))
        }
        return arrivals
    }

    /// One node's behaviour (Decision 3). `waypoint`, `den` and `boss`
    /// record nothing — dens and bosses have their own systems — and return
    /// nil so the arrival carries no `outcome` at all, distinct from an
    /// outcome payload whose fields all happen to be empty.
    private func runBehaviour(
        _ db: Database, kind: JourneyNodeKind, regionID: String, leg: Int, ordinal: Int64,
        at date: Date, for user: UserID
    ) throws -> JourneyArrivalOutcomePayload? {
        switch kind {
        case .campfire:
            // Repeats on every pass: the respawn point is simply the leg of
            // whichever `rest` row is most recent, so writing one every time
            // needs no uniqueness of its own.
            try insertNodeEvent(
                db, user: user, regionID: regionID, leg: leg, kind: "rest", ordinal: ordinal,
                itemID: nil, quantity: nil, clueScrollRef: nil, at: date
            )
            return .rest

        case .treasure:
            guard try !nodeEventAlreadyClaimed(db, user: user, regionID: regionID, leg: leg, kind: "treasure")
            else { return .alreadyClaimed }
            var stream = SeededStream(
                seed: FNV1a64.hash(Array(user.rawValue.utf8)),
                name: "treasure:\(regionID)", ordinals: [Int64(leg)]
            )
            let stack = TreasureTable.pick(stream: &stream)
            try insertNodeEvent(
                db, user: user, regionID: regionID, leg: leg, kind: "treasure", ordinal: ordinal,
                itemID: stack.itemID.rawValue, quantity: stack.quantity, clueScrollRef: nil, at: date
            )
            try bagAdjust(db, item: stack.itemID, by: stack.quantity, at: date, for: user)
            return .item(JourneyArrivalItemPayload(itemID: stack.itemID.rawValue, quantity: stack.quantity))

        case .event:
            guard try !nodeEventAlreadyClaimed(db, user: user, regionID: regionID, leg: leg, kind: "event")
            else { return .alreadyClaimed }
            return try runEventBehaviour(db, regionID: regionID, leg: leg, ordinal: ordinal, at: date, for: user)

        case .merchant:
            try insertNodeEvent(
                db, user: user, regionID: regionID, leg: leg, kind: "visit", ordinal: ordinal,
                itemID: nil, quantity: nil, clueScrollRef: nil, at: date
            )
            return .shop

        case .waypoint, .den, .boss:
            return nil
        }
    }

    /// A fresh event node's pay-out (never called once already claimed —
    /// the caller checks first): a lamp at `nodeRules.eventLampPerMille`, a
    /// clue scroll through the granting seam otherwise, and a lamp again if
    /// the seam is absent or has nothing to grant, so the node always pays
    /// (Decision 3, **Assumption**).
    private func runEventBehaviour(
        _ db: Database, regionID: String, leg: Int, ordinal: Int64, at date: Date, for user: UserID
    ) throws -> JourneyArrivalOutcomePayload {
        var stream = SeededStream(
            seed: FNV1a64.hash(Array(user.rawValue.utf8)),
            name: "event:\(regionID)", ordinals: [Int64(leg)]
        )
        if stream.passes(perMille: nodeRules.eventLampPerMille) {
            return try payEventLamp(db, stream: &stream, regionID: regionID, leg: leg, ordinal: ordinal, at: date, for: user)
        }
        // `"<region>:<leg>"`, matching `v21-clue-scroll`'s own comment
        // (`Database.swift`) for `source_ref` on an event-granted scroll —
        // fixer pass L6: the two plans must agree on one literal format,
        // not each invent their own.
        let sourceRef = "\(regionID):\(leg)"
        if let grantClueScroll, let ref = try grantClueScroll(db, user, date, sourceRef) {
            try insertNodeEvent(
                db, user: user, regionID: regionID, leg: leg, kind: "event", ordinal: ordinal,
                itemID: nil, quantity: nil, clueScrollRef: ref, at: date
            )
            return .clueScroll(ref)
        }
        return try payEventLamp(db, stream: &stream, regionID: regionID, leg: leg, ordinal: ordinal, at: date, for: user)
    }

    private func payEventLamp(
        _ db: Database, stream: inout SeededStream, regionID: String, leg: Int, ordinal: Int64,
        at date: Date, for user: UserID
    ) throws -> JourneyArrivalOutcomePayload {
        let stack = TreasureTable.pick(stream: &stream, entries: TreasureTable.lampWeights)
        try insertNodeEvent(
            db, user: user, regionID: regionID, leg: leg, kind: "event", ordinal: ordinal,
            itemID: stack.itemID.rawValue, quantity: stack.quantity, clueScrollRef: nil, at: date
        )
        try bagAdjust(db, item: stack.itemID, by: stack.quantity, at: date, for: user)
        return .item(JourneyArrivalItemPayload(itemID: stack.itemID.rawValue, quantity: stack.quantity))
    }

    private func insertNodeEvent(
        _ db: Database, user: UserID, regionID: String, leg: Int, kind: String, ordinal: Int64,
        itemID: String?, quantity: Int?, clueScrollRef: String?, at date: Date
    ) throws {
        try db.execute(
            sql: """
                INSERT INTO journey_node_event
                    (user_id, region_id, leg, kind, spend_ordinal, item_id, quantity,
                     clue_scroll_ref, occurred_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                user.rawValue, regionID, leg, kind, ordinal, itemID, quantity, clueScrollRef,
                date.timeIntervalSince1970
            ]
        )
    }

    /// The check that makes a repeated treasure or event report
    /// `alreadyClaimed` instead of rolling again. The partial unique index
    /// on `journey_node_event` is the actual constraint (once-only by
    /// schema, not only by this check); this query is what lets the store
    /// answer "already claimed" without relying on that constraint ever
    /// throwing.
    private func nodeEventAlreadyClaimed(
        _ db: Database, user: UserID, regionID: String, leg: Int, kind: String
    ) throws -> Bool {
        let count = try Int.fetchOne(
            db,
            sql: """
                SELECT COUNT(*) FROM journey_node_event
                WHERE user_id = ? AND region_id = ? AND leg = ? AND kind = ?
                """,
            arguments: [user.rawValue, regionID, leg, kind]
        ) ?? 0
        return count > 0
    }

    /// The leg of the most recently recorded `rest` in `regionID`, in
    /// insertion order — the respawn point. Nil until a campfire has ever
    /// been rested at in that region. Filters `region_id` as well as
    /// `user_id` (fixer pass L3): a second authored region's own rest rows
    /// must never surface as the respawn leg for a region the player has
    /// never rested in.
    private func readRespawnLeg(_ db: Database, regionID: String, for user: UserID) throws -> Int? {
        try Int.fetchOne(
            db,
            sql: """
                SELECT leg FROM journey_node_event
                WHERE user_id = ? AND region_id = ? AND kind = 'rest'
                ORDER BY id DESC LIMIT 1
                """,
            arguments: [user.rawValue, regionID]
        )
    }

    // MARK: Move Points read model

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
