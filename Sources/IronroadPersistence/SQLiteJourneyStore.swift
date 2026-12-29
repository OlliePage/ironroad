import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteJourneyStoreError: Error, Equatable {
    case invalidDate
    /// A `.gather` leg named in `Journey.Constants.regionNodeKinds` has no
    /// matching entry in `regionGatherTables` (fixer item 2): a
    /// misconfigured constants value the store refuses to paper over with a
    /// bare, tableless patch rather than throw. `Constants.validate()`
    /// catches this ahead of time for any value actually deployed; this is
    /// the store's own last-resort guard.
    case missingGatherTable(regionID: String, leg: Int)
}

/// The map's read model and its two persisted states: the append-only spend
/// log (`journey_spend`, `v13-journey-spend-log`) and the append-only node
/// behaviour audit (`journey_node_event`, `v20-journey-node-event`).
///
/// Move Points and position are both projections, never a second ledger:
/// `awards(for:)` recomputes every workout's Move Points live from its
/// explicit pre-P base award (or the supported legacy trace) and recorded Energy
/// outcome, exactly as `SQLiteStores.readTotals` projects XP totals. Nothing
/// here writes to `xp_event`, `xp_award` or `workout_set_xp`. The position
/// also folds in the knock-outs `SQLiteFightStore` records, read here and
/// never written.
///
/// `spend` also runs whatever behaviour every leg walked through has
/// (Decisions 2–5 of `docs/superpowers/plans/2026-09-06-node-behaviours.md`)
/// inside the same write transaction as the `journey_spend` insert, so a
/// behaviour failure rolls back the spend that reached it along with it.
public struct SQLiteJourneyStore: JourneyStore, Sendable {
    /// Where every player starts, and the one region made by hand. Beating a
    /// boss opens the next (`SQLiteJourneyRegions`).
    static let firstRegionID = "lowlands"

    let database: IronroadDatabase
    /// The first region's, until `on` puts a player's own road in their place.
    private(set) var constants: Journey.Constants
    var regions: SQLiteJourneyRegions
    let nodeRules: JourneyNodeRules
    /// The clue-scroll plan's granting seam (Decision 5): built in parallel
    /// on `v21-clue-scroll` and wired by the architect once both land — this
    /// type never references that plan's own types, only `Database`,
    /// `UserID`, `Date` and a plain `sourceRef` string, and gets back only
    /// the granted scroll's own reference, or nil. `nil` (composition's
    /// default today) falls back to a lamp, so an event node always pays
    /// something even before the seam is wired.
    let grantClueScroll: (@Sendable (_ db: Database, _ user: UserID, _ at: Date, _ sourceRef: String) throws -> String?)?
    /// What the player weighed on a date, for a former self's hit points.
    let bodyMassResolver: ProjectionBodyMassResolver

    public init(
        database: IronroadDatabase,
        constants: Journey.Constants = .default,
        nodeRules: JourneyNodeRules = .default,
        // `IRONROAD_REGION_TIERS`. Give `SQLiteFightStore` the same.
        regionTiersEnabled: Bool = false,
        grantClueScroll: (@Sendable (_ db: Database, _ user: UserID, _ at: Date, _ sourceRef: String) throws -> String?)? = nil,
        bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil }
    ) {
        self.database = database
        self.constants = constants
        self.regions = SQLiteJourneyRegions(enabled: regionTiersEnabled, constants: constants)
        self.nodeRules = nodeRules
        self.grantClueScroll = grantClueScroll
        self.bodyMassResolver = bodyMassResolver
    }

    public func state(for user: UserID) async throws -> JourneyStatePayload {
        try await database.writer.read { db in
            let road = try self.regions.walkable(db, for: user)
            let store = self.on(road)
            let awards = try store.readAwards(db, for: user)
            let spends = try store.readSpends(db, for: user)
            let standing = Journey.standing(
                in: road.regionID, spends: spends,
                rests: try store.readRests(db, for: user), knockOuts: try store.readKnockOuts(db, for: user)
            )
            let recentGathers = try store.readRecentGathers(db, regionID: road.regionID, for: user)
            let bossDefeated = try store.readBossDefeated(db, regionID: road.regionID, for: user)
            return store.state(
                regionID: road.regionID, awards: awards, spends: spends,
                standing: standing, bossDefeated: bossDefeated, recentGathers: recentGathers,
                recentEncounters: try store.lastWalkEncounters(db, regionID: road.regionID, for: user),
                region: road.region, archive: try self.regions.archive(db, for: user), document: road.document,
                openFight: try fightOnTheRoad(db, for: user), lostFight: try fightLostByLeaving(db, for: user),
                stopRecords: try store.readStopRecords(db, regionID: road.regionID, for: user),
                goneRoundLegs: try store.readGoneRound(db, regionID: road.regionID, for: user)
            )
        }
    }

    public func spend(
        regionID: String,
        fromLeg: Int? = nil,
        toLeg: Int,
        by shortcuts: [String] = [],
        through ways: [String] = [],
        ordinal: Int64,
        at date: Date,
        for user: UserID
    ) async throws -> JourneySpendResult {
        guard date.timeIntervalSince1970.isFinite else {
            throw SQLiteJourneyStoreError.invalidDate
        }
        return try await database.writer.write { db in
            let road = try self.regions.walkable(db, for: user)
            let store = self.on(road)
            guard let legCount = store.constants.regionLegCount(for: regionID) else { return .unknownRegion }
            let awards = try store.readAwards(db, for: user)
            let spends = try store.readSpends(db, for: user)
            let knockOuts = try store.readKnockOuts(db, for: user)
            let position = Journey.standing(
                in: regionID, spends: spends, rests: try store.readRests(db, for: user), knockOuts: knockOuts
            ).position
            let balance = Journey.balance(awards: awards, spends: spends)
            let lastOrdinal = spends.map(\.ordinal).max() ?? 0

            guard ordinal == lastOrdinal + 1 else { return .wrongOrdinal }
            // A knock-out moves the traveller without using an ordinal, so a
            // walk priced from before one would cost more than its card said.
            // It gets the answer that makes the phone read again.
            guard fromLeg == nil || fromLeg == position else { return .wrongOrdinal }
            // After those two, so that a walk already paid for is still told.
            guard try fightOpenEncounter(db, for: user) == nil else { return .fightOpen }
            // Legs are indexed from 0, so the furthest reachable leg is legCount - 1.
            // A walk into a fork says which way it takes, and from here on that
            // way is the road. What is on the other is gone.
            guard toLeg > position, toLeg < legCount, let taken = road.taking(ways, to: toLeg),
                  let route = JourneyRoute(from: position, to: toLeg, on: road.region?.shortcuts ?? [], taking: shortcuts)
            else { return .invalidLeg }

            let cost = route.cost(movePointsPerLeg: store.constants.movePointsPerLeg)
            guard cost <= balance else { return .insufficientMovePoints }

            // Only time orders a walk against a knock-out, and this walk was
            // paid for after every one on record. Stamped a millisecond past
            // the last of them at the earliest, it can never read as undone,
            // even if the clock stopped or went back in between.
            let spentAt = knockOuts.map { $0.occurredAt.addingTimeInterval(0.001) }.reduce(date, max)
            let skipped = route.skippedLegs.isEmpty ? nil : "\(route.skippedLegs)"
            let closing = try ways.isEmpty ? nil : String(decoding: APIJSONCoding.encode(ways), as: UTF8.self)
            try recordWalkedPast(db, at: date, for: user)
            try db.execute(
                sql: """
                    INSERT INTO journey_spend
                        (user_id, ordinal, region_id, from_leg, to_leg, cost, spent_at, skipped_legs, ways)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    user.rawValue, ordinal, regionID, position, toLeg, cost,
                    spentAt.timeIntervalSince1970, skipped, closing
                ]
            )

            // Decision 2: arrival is every node walked through, not only the
            // one landed on, in order, inside this same write transaction —
            // a behaviour failure rolls back the spend that got here too.
            let arrivals = try self.on(taken).runArrivalBehaviours(
                db, regionID: regionID, steps: route.steps, ordinal: ordinal, at: date, for: user
            )

            let newSpends = spends + [
                Journey.Spend(ordinal: ordinal, regionID: regionID, toLeg: toLeg, cost: cost, spentAt: spentAt)
            ]
            let standing = Journey.standing(
                in: regionID, spends: newSpends, rests: try store.readRests(db, for: user), knockOuts: knockOuts
            )
            let state = self.on(taken).state(
                regionID: regionID, awards: awards, spends: newSpends, standing: standing,
                bossDefeated: try store.readBossDefeated(db, regionID: regionID, for: user)
            )
            return .spent(JourneySpendResponsePayload(state: state, arrivals: arrivals))
        }
    }

    private func state(
        regionID: String,
        awards: [Journey.Award],
        spends: [Journey.Spend],
        standing: Journey.Standing,
        bossDefeated: Bool?,
        recentGathers: [JourneyRecentGatherPayload]? = nil,
        recentEncounters: [JourneyRecentEncounterPayload]? = nil,
        region: JourneyRegionPayload? = nil,
        archive: [JourneyArchivedRegionPayload]? = nil,
        document: JourneyRegionDocumentKey? = nil,
        openFight: JourneyOpenFightPayload? = nil, lostFight: JourneyLostFightPayload? = nil,
        stopRecords: [JourneyStopRecordPayload]? = nil, goneRoundLegs: [Int]? = nil
    ) -> JourneyStatePayload {
        let balance = Journey.balance(awards: awards, spends: spends)
        let spendable = constants.movePointsPerLeg > 0
            ? max(0, balance) / constants.movePointsPerLeg
            : 0
        let nodeKind = constants.nodeKind(regionID: regionID, leg: standing.position)?.rawValue
            ?? JourneyNodeKind.waypoint.rawValue
        return JourneyStatePayload(
            balance: balance, position: standing.position, regionID: regionID,
            spendable: spendable, respawnLeg: standing.respawnLeg, nodeKind: nodeKind,
            recentGathers: recentGathers,
            lastSpendOrdinal: spends.map(\.ordinal).max() ?? 0,
            movePointsPerLeg: constants.movePointsPerLeg,
            bossDefeated: bossDefeated, recentEncounters: recentEncounters, region: region,
            furthestLeg: Journey.furthestLeg(in: regionID, spends: spends), archive: archive,
            regionDocument: document, openFight: openFight, lostFight: lostFight,
            stopRecords: stopRecords, goneRoundLegs: goneRoundLegs
        )
    }

    // MARK: The road the player is on

    public func regionDocument(for user: UserID) async throws -> String {
        try await database.writer.read { db in try self.regions.document(db, for: user) }
    }

    /// The kinds of country the player has walked a leg of, on every road of
    /// theirs: `WorldBiome` ids. A region has two to four, and what is only
    /// ahead of them, or was gone round by a short cut, is left out.
    public func walkedBiomes(for user: UserID) async throws -> Set<String> {
        try await database.writer.read { db in
            let walks = try journeyWalks(db, for: user)
            return try self.regions.roads(db, for: user).reduce(into: Set<String>()) { walked, road in
                guard let wilds = road.constants.regionWilds[road.regionID] else { return }
                for walk in walks where walk.regionID == road.regionID {
                    walked.formUnion(walk.steps.map { wilds.country(from: $0.from).biome })
                }
            }
        }
    }

    public func openNextRegion(for user: UserID) async throws {
        try await regions.openNext(in: database, for: user)
    }

    /// Opens what wins have earned and nobody has looked for since: those from
    /// before `IRONROAD_REGION_TIERS` went on, and any the last server left
    /// unmade. For start-up; does nothing while the switch is off. `failed`
    /// counts players whose next region could not be made.
    public func openEarnedRegions() async throws -> (opened: Int, failed: Int) {
        try await regions.openEarned(in: database)
    }

    /// This store with the stops, boss and price of the road the player is on.
    func onCurrentRoad(_ db: Database, for user: UserID) throws -> SQLiteJourneyStore {
        on(try regions.current(db, for: user))
    }

    /// This store with the stops, boss and price of `road`.
    func on(_ road: JourneyRoad) -> SQLiteJourneyStore {
        var store = self
        store.constants = road.constants
        return store
    }

    // MARK: Node behaviours (Decisions 2–5)

    /// Runs every leg's behaviour, in order, and builds the wire-facing
    /// arrival list. Pure orchestration: each behaviour's own persistence
    /// and once-only enforcement lives in `runBehaviour` and the helpers
    /// below it. A wild encounter is only told, never recorded.
    private func runArrivalBehaviours(
        _ db: Database, regionID: String, steps: [JourneyRoute.Step], ordinal: Int64, at date: Date,
        for user: UserID
    ) throws -> [JourneyArrivalPayload] {
        var arrivals: [JourneyArrivalPayload] = []
        arrivals.reserveCapacity(steps.count)
        let formerSelf = try self.formerSelf(db, for: user)
        for step in steps {
            let leg = step.to
            let kind = constants.nodeKind(regionID: regionID, leg: leg) ?? .waypoint
            let outcome = try runBehaviour(
                db, kind: kind, regionID: regionID, leg: leg, ordinal: ordinal, at: date, for: user
            )
            // It waits there, so nothing else steps out on that leg.
            let wild: SpeciesID? = leg == formerSelf?.leg
                ? FormerSelf.speciesID
                : Journey.wildEncounter(
                    regionID: regionID, leg: leg, from: step.from, ordinal: ordinal, constants: constants)
            arrivals.append(JourneyArrivalPayload(
                leg: leg, kind: kind.rawValue, outcome: outcome, wildSpeciesID: wild?.rawValue
            ))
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

        case .gather:
            // No once-only check: gather is once *per arrival*, enforced by
            // `journey_gather`'s own `UNIQUE (user_id, region_id, leg,
            // spend_ordinal)` (Decision 4) rather than the once-per-leg
            // `journey_node_event` index treasure and event use — a later
            // spend at the same leg carries a later ordinal and gathers
            // again.
            return try runGatherBehaviour(db, regionID: regionID, leg: leg, ordinal: ordinal, at: date, for: user)

        case .waypoint, .den, .boss:
            return nil
        }
    }

    /// A gather node's roll (Decision 3 of
    /// `docs/superpowers/plans/2026-09-06-gathering-nodes.md`): every entry
    /// in the node's table rolls independently, over a stream keyed to
    /// (user, region, leg, spend ordinal) — the design's (region seed, node
    /// id, arrival ordinal), the user's own id standing in for the region
    /// seed the server does not yet hold. A roll that yields nothing is
    /// still recorded, with an empty item list — "the patch was bare" is a
    /// gather, not a missing one.
    private func runGatherBehaviour(
        _ db: Database, regionID: String, leg: Int, ordinal: Int64, at date: Date, for user: UserID
    ) throws -> JourneyArrivalOutcomePayload {
        guard let tableID = constants.gatherTableID(regionID: regionID, leg: leg) else {
            throw SQLiteJourneyStoreError.missingGatherTable(regionID: regionID, leg: leg)
        }
        var stream = SeededStream(
            seed: FNV1a64.hash(Array(user.rawValue.utf8)),
            name: GatherTables.streamName(regionID: regionID, nodeID: leg), ordinals: [ordinal]
        )
        let items = GatherTables.roll(tableID: tableID, stream: &stream)
        let itemPayloads = items.map { JourneyArrivalItemPayload(itemID: $0.itemID.rawValue, quantity: $0.quantity) }
        let itemsJSON = String(decoding: try APIJSONCoding.encode(itemPayloads), as: UTF8.self)
        try db.execute(
            sql: """
                INSERT INTO journey_gather
                    (user_id, region_id, leg, table_id, spend_ordinal, items_json, occurred_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                user.rawValue, regionID, leg, tableID, ordinal, itemsJSON, date.timeIntervalSince1970
            ]
        )
        for item in items {
            try bagAdjust(db, item: item.itemID, by: item.quantity, at: date, for: user)
        }
        // `GatherTables.table(tableID)` is expected to resolve — `tableID`
        // came from `constants.gatherTableID`, and `Constants.validate()`
        // checks every gather leg's table id resolves in the registry — but
        // this falls back to the raw id rather than crash if a value that
        // skipped validation ever reaches here.
        let name = GatherTables.table(tableID)?.name ?? tableID
        return .gather(JourneyArrivalGatherPayload(tableID: tableID, name: name, items: itemPayloads))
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

    /// Where the traveller stands now, for a store that needs to know it
    /// inside its own transaction (`SQLiteFightStore`, for the pile).
    func standing(_ db: Database, in regionID: String, for user: UserID) throws -> Journey.Standing {
        Journey.standing(
            in: regionID, spends: try readSpends(db, for: user),
            rests: try readRests(db, for: user), knockOuts: try readKnockOuts(db, for: user)
        )
    }

    /// What the latest walk met and has not fought, rolled again from its own
    /// row, so a phone whose spend answer was lost still meets it. Fought once,
    /// however it ended, it is gone, and a knock-out ends the walk. Nil when
    /// there is none, or the walk was in another region.
    private func lastWalkEncounters(
        _ db: Database, regionID: String, for user: UserID
    ) throws -> [JourneyRecentEncounterPayload]? {
        guard let walk = try walkStillOn(db, for: user), walk.regionID == regionID else { return nil }
        let met = try unfought(on: walk, formerSelf: try formerSelf(db, for: user), db, for: user).map {
            JourneyRecentEncounterPayload(leg: $0.leg, speciesID: $0.speciesID.rawValue, spendOrdinal: walk.ordinal)
        }
        return met.isEmpty ? nil : met
    }

    /// What the latest walk met on the road and has not fought, in the order it
    /// met them. A knock-out ended the walk where it was, so nothing was met
    /// past there. `formerSelf` is the one that walk met, if any.
    func unfought(
        on walk: JourneyWalkRow, formerSelf: FormerSelfMeeting?, _ db: Database, for user: UserID
    ) throws -> [(leg: Int, speciesID: SpeciesID)] {
        // One the server had to close itself was never fought out.
        let fights = try Row.fetchAll(
            db,
            sql: """
                SELECT species_id, leg, outcome FROM fight
                WHERE user_id = ? AND opened_at >= ? AND leg IS NOT NULL AND abandoned_at IS NULL
                ORDER BY id
                """,
            arguments: [user.rawValue, walk.spentAt.timeIntervalSince1970]
        ).map { (speciesID: SpeciesID(rawValue: $0["species_id"]), leg: $0["leg"] as Int, outcome: $0["outcome"] as String?) }
        let end = fights.first { $0.outcome == "knocked_out" }?.leg ?? walk.toLeg
        return walk.steps.filter { $0.to <= end }.compactMap { step in
            let leg = step.to
            let met: SpeciesID? = leg == formerSelf?.leg
                ? FormerSelf.speciesID
                : Journey.wildEncounter(
                    regionID: walk.regionID, leg: leg, from: step.from, ordinal: walk.ordinal, constants: constants)
            guard let met, !fights.contains(where: { $0.leg == leg && $0.speciesID == met }) else { return nil }
            return (leg, met)
        }
    }

    /// The latest walk, unless a knock-out since has taken the traveller off it.
    private func walkStillOn(_ db: Database, for user: UserID) throws -> JourneyWalkRow? {
        guard let walk = try journeyLastWalk(db, for: user),
              try readKnockOuts(db, for: user).allSatisfy({ $0.occurredAt < walk.spentAt })
        else { return nil }
        return walk
    }

    /// Whether `speciesID` waits for the traveller on `leg` of the walk they
    /// are on, or on any leg of it when none is named. A den and a boss wait
    /// however often they are fought; what is met in the wild waits once.
    /// `SQLiteFightStore.open` asks before it opens anything.
    func waits(_ speciesID: SpeciesID, onLeg leg: Int?, _ db: Database, for user: UserID) throws -> Bool {
        guard let walk = try walkStillOn(db, for: user) else { return false }
        let crossed = walk.steps.map(\.to).filter { leg == nil || $0 == leg }
        if crossed.contains(where: { constants.resident(regionID: walk.regionID, leg: $0) == speciesID }) {
            return true
        }
        return try lastWalkEncounters(db, regionID: walk.regionID, for: user)?.contains {
            crossed.contains($0.leg) && $0.speciesID == speciesID.rawValue
        } ?? false
    }

    /// Every campfire rest, in every region: `Journey.standing` picks out the
    /// region it is asked about.
    private func readRests(_ db: Database, for user: UserID) throws -> [Journey.Rest] {
        try Row.fetchAll(
            db,
            sql: """
                SELECT spend_ordinal, region_id, leg FROM journey_node_event
                WHERE user_id = ? AND kind = 'rest'
                """,
            arguments: [user.rawValue]
        ).map { row in
            Journey.Rest(spendOrdinal: row["spend_ordinal"], regionID: row["region_id"], leg: row["leg"])
        }
    }

    /// Every knock-out, from the rows `SQLiteFightStore` writes, in the region
    /// each fight was opened in. One from before fights kept theirs was in the
    /// Lowlands.
    private func readKnockOuts(_ db: Database, for user: UserID) throws -> [Journey.KnockOut] {
        try Row.fetchAll(
            db,
            sql: "SELECT region_id, submitted_at FROM fight WHERE user_id = ? AND outcome = 'knocked_out'",
            arguments: [user.rawValue]
        ).map { row in
            let regionID: String? = row["region_id"]
            return Journey.KnockOut(
                regionID: regionID ?? Self.firstRegionID, occurredAt: Date(timeIntervalSince1970: row["submitted_at"])
            )
        }
    }

    /// Nil for a region whose boss `constants` does not name.
    private func readBossDefeated(_ db: Database, regionID: String, for user: UserID) throws -> Bool? {
        guard let boss = constants.regionBoss(for: regionID) else { return nil }
        return try fightBossDefeated(db, boss: boss, regionID: regionID, for: user)
    }

    /// The stops short of the furthest that short cuts went round on every walk.
    private func readGoneRound(_ db: Database, regionID: String, for user: UserID) throws -> [Int] {
        let steps = try journeyWalks(db, for: user).filter { $0.regionID == regionID }.flatMap(\.steps)
        return Set(steps.flatMap { $0.from + 1..<$0.to }).subtracting(steps.map(\.to)).sorted()
    }

    /// Wins and knock-outs at each den and the boss of a region. The same
    /// creature met in the wild on another leg is no part of a den's score. A
    /// fight from before v109 keeps no leg, and nothing was met in the wild
    /// then, so it was where its creature lives.
    private func readStopRecords(
        _ db: Database, regionID: String, for user: UserID
    ) throws -> [JourneyStopRecordPayload] {
        let residents = (0..<(constants.regionLegCount(for: regionID) ?? 0)).compactMap { leg in
            constants.resident(regionID: regionID, leg: leg).map { (leg: leg, species: $0.rawValue) }
        }
        let scores = try Row.fetchAll(
            db,
            sql: """
                SELECT species_id, leg, SUM(outcome = 'knocked_out') AS lost, SUM(outcome = 'won') AS won
                FROM fight
                WHERE user_id = ? AND COALESCE(region_id, ?) = ? AND outcome IN ('knocked_out', 'won')
                GROUP BY species_id, leg
                """,
            arguments: [user.rawValue, Self.firstRegionID, regionID]
        ).map { row -> (species: String, leg: Int?, lost: Int, won: Int) in
            (row["species_id"], row["leg"], row["lost"], row["won"])
        }
        return residents.compactMap { stop in
            let home = residents.first { $0.species == stop.species }?.leg
            let here = scores.filter { $0.species == stop.species && ($0.leg ?? home) == stop.leg }
            guard !here.isEmpty else { return nil }
            return JourneyStopRecordPayload(
                leg: stop.leg, lost: here.reduce(0) { $0 + $1.lost }, won: here.reduce(0) { $0 + $1.won }
            )
        }
    }

    /// The most recent gathers, newest first, bounded by
    /// `nodeRules.maximumRecentGathersListed` (fixer item 8): read-side
    /// recovery for a client that lost the spend response naming what a
    /// gather rolled. `items_json` decodes as `[JourneyArrivalItemPayload]`,
    /// the exact shape `runGatherBehaviour` wrote it in.
    private func readRecentGathers(
        _ db: Database, regionID: String, for user: UserID
    ) throws -> [JourneyRecentGatherPayload] {
        let rows = try Row.fetchAll(
            db,
            sql: """
                SELECT leg, table_id, spend_ordinal, items_json, occurred_at
                FROM journey_gather
                WHERE user_id = ? AND region_id = ?
                ORDER BY id DESC
                LIMIT ?
                """,
            arguments: [user.rawValue, regionID, nodeRules.maximumRecentGathersListed]
        )
        var result: [JourneyRecentGatherPayload] = []
        result.reserveCapacity(rows.count)
        for row in rows {
            let itemsJSON: String = row["items_json"]
            let items = try APIJSONCoding.decode(
                [JourneyArrivalItemPayload].self, from: Data(itemsJSON.utf8)
            )
            let occurredAt: Double = row["occurred_at"]
            result.append(JourneyRecentGatherPayload(
                leg: row["leg"], tableID: row["table_id"], spendOrdinal: row["spend_ordinal"],
                items: items, occurredAt: Date(timeIntervalSince1970: occurredAt)
            ))
        }
        return result
    }

    // MARK: Move Points read model

    /// One award per workout, excluding any whose Energy outcome is still
    /// `pending` — that exclusion, not a zeroed value, is how a pending
    /// outcome contributes nothing. Each is worth the XP it earned before the
    /// level bonus (`workout_base_award`), joined live to whatever the
    /// workout's outcome currently is. A version 1 workout, which had no level
    /// bonus and no such row, is worth the XP it was paid.
    func readAwards(_ db: Database, for user: UserID) throws -> [Journey.Award] {
        let frozen = try readHistoricalEnergySources(in: db, for: user)
        return try Row.fetchAll(
            db,
            sql: """
                WITH bases AS (
                    SELECT base.user_id, base.workout_id, base.base_xp_before_p AS base_xp
                    FROM workout_base_award base
                    WHERE base.user_id = ? AND base.base_xp_before_p IS NOT NULL
                    UNION ALL
                    SELECT log.user_id, log.workout_id,
                           COALESCE((SELECT SUM(xp.xp) FROM xp_event xp
                                     WHERE xp.user_id = log.user_id AND xp.workout_id = log.workout_id
                                       AND xp.kind = 'earned'),
                                    (SELECT SUM(trace.xp) FROM workout_set_xp trace
                                     WHERE trace.user_id = log.user_id AND trace.workout_id = log.workout_id), 0)
                    FROM workout_log log
                    WHERE log.user_id = ? AND log.scoring_version = 1
                      AND NOT EXISTS (SELECT 1 FROM workout_base_award base
                                      WHERE base.user_id = log.user_id AND base.workout_id = log.workout_id)
                )
                SELECT bases.workout_id, bases.base_xp,
                       CASE WHEN derived.award_id IS NOT NULL THEN 'neutralUnavailable' ELSE outcome.status END AS status,
                       CASE WHEN derived.award_id IS NOT NULL THEN 1 ELSE outcome.multiplier_numerator END AS multiplier_numerator,
                       CASE WHEN derived.award_id IS NOT NULL THEN 1 ELSE outcome.multiplier_denominator END AS multiplier_denominator
                FROM bases
                JOIN workout_log log ON log.user_id = bases.user_id AND log.workout_id = bases.workout_id
                LEFT JOIN recovery_energy_xp_outcome outcome
                  ON \(activityAwareEnergyOutcomeJoinSQL(eventAlias: "bases"))
                LEFT JOIN derived_award derived
                  ON derived.award_id = bases.workout_id AND derived.user_id = bases.user_id
                WHERE log.deleted_at IS NULL
                """,
            arguments: [user.rawValue, user.rawValue]
        ).compactMap { row -> Journey.Award? in
            // Only a terminal outcome contributes. A pending one, and a
            // workout with no outcome row at all, contribute nothing rather
            // than a provisional figure at full multiplier.
            let status: String? = row["status"]
            guard status == RecoveryEnergyXPStatus.applied.rawValue
                || status == RecoveryEnergyXPStatus.neutralUnavailable.rawValue
            else { return nil }
            let workoutID: String = row["workout_id"]
            let original = frozen.first { $0.kind == "award" && $0.id == workoutID }?.display
            if let original, original.journeyBaseXP == nil || original.journeyMultiplierNumerator == nil || original.journeyMultiplierDenominator == nil {
                return nil
            }
            let baseXP: Double = original?.journeyBaseXP ?? row["base_xp"]
            let numerator: Int? = original?.journeyMultiplierNumerator ?? row["multiplier_numerator"]
            let denominator: Int? = original?.journeyMultiplierDenominator ?? row["multiplier_denominator"]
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
                SELECT ordinal, region_id, to_leg, cost, spent_at
                FROM journey_spend
                WHERE user_id = ?
                ORDER BY ordinal ASC
                """,
            arguments: [user.rawValue]
        ).map { row in
            Journey.Spend(
                ordinal: row["ordinal"], regionID: row["region_id"], toLeg: row["to_leg"],
                cost: row["cost"], spentAt: Date(timeIntervalSince1970: row["spent_at"])
            )
        }
    }
}

/// One row of `journey_spend`, as the ground it crossed: every leg after
/// `fromLeg`, up to and including `toLeg`, but for those it went round.
struct JourneyWalkRow: Sendable, Equatable {
    let ordinal: Int64
    let regionID: String
    let fromLeg: Int
    let toLeg: Int
    let skippedLegs: [Int]
    /// The ways it closed the others to.
    let ways: [String]
    let spentAt: Date

    var steps: [JourneyRoute.Step] { JourneyRoute.steps(from: fromLeg, to: toLeg, goingRound: skippedLegs) }

    init(_ row: Row) throws {
        ordinal = row["ordinal"]
        regionID = row["region_id"]
        fromLeg = row["from_leg"]
        toLeg = row["to_leg"]
        spentAt = Date(timeIntervalSince1970: row["spent_at"])
        let skipped: String? = row["skipped_legs"]
        skippedLegs = try skipped.map { try JSONDecoder().decode([Int].self, from: Data($0.utf8)) } ?? []
        let taken: String? = row["ways"]
        ways = try taken.map { try JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? []
    }
}

/// Every walk the player has paid for, oldest first, in one region or in all.
func journeyWalks(_ db: Database, in regionID: String? = nil, for user: UserID) throws -> [JourneyWalkRow] {
    try Row.fetchAll(
        db, sql: "SELECT * FROM journey_spend WHERE user_id = ? AND (? IS NULL OR region_id = ?) ORDER BY ordinal",
        arguments: [user.rawValue, regionID, regionID]
    ).map(JourneyWalkRow.init)
}

/// The player's latest walk, or their latest by `time` when one is given.
/// Shared with `SQLiteFightStore`, which works out from it where a fight is.
func journeyLastWalk(_ db: Database, by time: Double? = nil, for user: UserID) throws -> JourneyWalkRow? {
    try Row.fetchOne(
        db,
        sql: """
            SELECT * FROM journey_spend
            WHERE user_id = ? AND (? IS NULL OR spent_at <= ?)
            ORDER BY ordinal DESC LIMIT 1
            """,
        arguments: [user.rawValue, time, time]
    ).map(JourneyWalkRow.init)
}
