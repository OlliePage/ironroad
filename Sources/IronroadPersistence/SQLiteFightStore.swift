import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteFightStoreError: Error, Equatable {
    case corruptRow(Int64)
    case invalidDate
}

/// Why an encounter closed without a win, a death or a Flee: the vocabulary
/// of `fight.abandoned_reason`. None is a penalty; an abandoned fight has
/// no outcome, so it is never a death and never a compendium count.
enum FightAbandonment: String {
    /// Left open by the phone before encounters were enforced (v45).
    case preEncounterRule = "pre_encounter_rule"
    /// Opened under rules the engine no longer supports.
    case rulesRetired = "rules_retired"
    /// Its stored input no longer decodes or names a species the registry
    /// knows, so it can be neither resumed nor replayed.
    case unreadable = "unreadable"
    /// Something met on a walk and never fought before the next one. The row
    /// is written closed, and only for the bestiary to count it by.
    case walkedPast = "walked_past"
}

/// Fights, the bag and the pile share one type because a submission writes
/// all three in one transaction.
public struct SQLiteFightStore: FightStore, Sendable {
    let database: IronroadDatabase
    let equipment: any EquipmentStore
    let rules: CombatRules
    /// A won fight may leave a piece of these (`FightGearOdds`). Nil where gear
    /// does not count for XP.
    let outfits: OutfitLadder?
    let regions: SQLiteJourneyRegions
    let gearRoll: @Sendable () -> Double
    /// Whether a creature must have been met on the road to be fought, as it
    /// must in the game (`SQLiteStoreSet`). Off, a test fights what it likes.
    let opensOnlyWhatWasMet: Bool
    /// What the player weighed on a date, for a former self's hit points.
    let bodyMassResolver: ProjectionBodyMassResolver

    public init(
        database: IronroadDatabase,
        equipment: any EquipmentStore,
        rules: CombatRules = .default,
        outfits: OutfitLadder? = nil,
        // `IRONROAD_REGION_TIERS`. Give `SQLiteJourneyStore` the same.
        regionTiersEnabled: Bool = false,
        gearRoll: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) },
        opensOnlyWhatWasMet: Bool = false,
        bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil }
    ) {
        self.database = database
        self.equipment = equipment
        self.rules = rules
        self.outfits = outfits
        self.regions = SQLiteJourneyRegions(enabled: regionTiersEnabled, constants: .default)
        self.gearRoll = gearRoll
        self.opensOnlyWhatWasMet = opensOnlyWhatWasMet
        self.bodyMassResolver = bodyMassResolver
    }

    // MARK: FightStore

    public func open(
        speciesID: SpeciesID,
        onLeg leg: Int?,
        levelsBySkill: [Skill: Int],
        bodyMassKilograms: Double?,
        rules: CombatRules,
        seed: UInt64,
        at date: Date,
        for user: UserID
    ) async throws -> FightOpening {
        let isFormerSelf = speciesID == FormerSelf.speciesID
        guard let isBoss = isFormerSelf ? true : SpeciesRegistry.species(speciesID)?.isBoss else { return .unknownSpecies }
        guard date.timeIntervalSince1970.isFinite else { throw SQLiteFightStoreError.invalidDate }
        return try await database.writer.write { db in
            try closeUnresumableEncounters(db, at: date, for: user)
            if let open = try fightOpenEncounter(db, for: user) {
                return .encounterOpen(open)
            }
            let road = try regions.current(db, for: user)
            if isBoss {
                // This road's own boss, and the former self on it, are there to
                // be beaten even by a player who has beaten one elsewhere. Any
                // other boss, once beaten, stays dead: a phone that has not read
                // the journey since the win still offers the last region's.
                let isOnThisRoad = isFormerSelf || speciesID == road.boss
                if try fightWon(db, against: speciesID, in: isOnThisRoad ? road.regionID : nil, for: user) != nil {
                    return .bossDefeated
                }
            }
            if opensOnlyWhatWasMet, try !journey.onCurrentRoad(db, for: user).waits(speciesID, onLeg: leg, db, for: user) { return .notMet }
            let input = try snapshotInput(db, speciesID: speciesID, levelsBySkill: levelsBySkill,
                                          bodyMassKilograms: bodyMassKilograms, seed: seed, rules: rules, for: user)
            // Nil only for a former self the latest walk did not meet.
            guard let species = input.opponent(rules: rules) else { return .unknownSpecies }
            let lostAt = OpenFight.lostAt(openedAt: date)
            if let reason = Self.unplayableReason(weapon: input.weapon, character: input.character, rules: rules) {
                throw FightOpenError.unplayable(reason)
            }
            try db.execute(
                sql: """
                    INSERT INTO fight (user_id, species_id, seed, rules_version, input_json, opened_at, region_id, leg,
                        lost_if_open_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    user.rawValue, speciesID.rawValue, SeedHex.encode(seed), rules.schemaVersion,
                    String(decoding: try APIJSONCoding.encode(input), as: UTF8.self),
                    date.timeIntervalSince1970, road.regionID,
                    try legToRecord(db, claimed: leg, in: road.regionID, for: user),
                    lostAt.timeIntervalSince1970
                ]
            )
            return .opened(FightTicket(fightID: db.lastInsertedRowID, input: input, species: species, lostAt: lostAt))
        }
    }

    /// Where a fight opened now is being fought: the leg the phone names if
    /// the latest walk crossed it, and otherwise where the traveller stands.
    /// The walk is paid for whole before the phone shows any of it, so by then
    /// the traveller already stands at its end.
    private func legToRecord(_ db: Database, claimed: Int?, in regionID: String, for user: UserID) throws -> Int {
        if let claimed, let walk = try journeyLastWalk(db, for: user), walk.regionID == regionID,
           walk.steps.contains(where: { $0.to == claimed }) {
            return claimed
        }
        return try journey.standing(db, in: regionID, for: user).position
    }

    /// Only for where the traveller stands and what waits on their road, the
    /// former self the latest walk met included.
    private var journey: SQLiteJourneyStore {
        SQLiteJourneyStore(database: database, regionTiersEnabled: regions.enabled, bodyMassResolver: bodyMassResolver)
    }

    public func openEncounter(for user: UserID) async throws -> FightTicket? {
        try await database.writer.read { db in
            try fightOpenEncounter(db, for: user)
        }
    }

    public func preview(
        speciesID: SpeciesID,
        levelsBySkill: [Skill: Int],
        bodyMassKilograms: Double?,
        rules: CombatRules,
        for user: UserID
    ) async throws -> FightPreviewPayload? {
        try await database.writer.read { db in
            // The snapshot needs a seed; a preview's is discarded unread.
            let input = try snapshotInput(db, speciesID: speciesID, levelsBySkill: levelsBySkill,
                                          bodyMassKilograms: bodyMassKilograms, seed: 0, rules: rules, for: user)
            guard let species = input.opponent(rules: rules) else { return nil }
            return FightPreviewPayload(
                species: species, character: input.character, weapon: input.weapon,
                rulesVersion: input.rulesVersion, formerSelf: input.formerSelf
            )
        }
    }

    /// The fight's inputs as they stand now: the one definition shared by
    /// `open` and `preview`, so the card shows what the fight will use.
    func snapshotInput(
        _ db: Database,
        speciesID: SpeciesID,
        levelsBySkill: [Skill: Int],
        bodyMassKilograms: Double?,
        seed: UInt64,
        rules: CombatRules,
        for user: UserID
    ) throws -> FightInput {
        let barbellEquipped = try readEquipmentState(from: db, includePending: false, for: user)
            .equippedItemIDs.contains(.ironboundBarbell)
        let stacks = try readStacks(db, for: user)
        let wornWeapon = stacks.first { $0.wornSlot == .weapon }?.itemID
        let armourDefence = stacks
            .filter { $0.wornSlot != nil && $0.wornSlot != .weapon }
            .compactMap { ItemCatalog.item($0.itemID)?.defence }
            .reduce(0, +)
        let consumables = stacks
            .filter { [.food, .potion].contains(ItemCatalog.item($0.itemID)?.kind) }
            .map { ItemStack(itemID: $0.itemID, quantity: $0.quantity) }
        let weapon = wornWeapon ?? (barbellEquipped ? ItemID(rawValue: EquipmentItemID.ironboundBarbell.rawValue) : nil)
        let character = WornFightBonuses.applied(
            to: CombatStatistics.project(
                levelsBySkill: levelsBySkill, weapon: weapon, bodyMassKilograms: bodyMassKilograms, rules: rules),
            worn: stacks.filter { $0.wornSlot != nil }.map(\.itemID), levelsBySkill: levelsBySkill, rules: rules)
        let formerSelf = try speciesID == FormerSelf.speciesID
            ? journey.onCurrentRoad(db, for: user).formerSelf(db, rules: rules, for: user)?.former : nil
        return FightInput(
            character: character,
            weapon: weapon,
            armourDefence: armourDefence,
            prayersUnlocked: PrayerRegistry.unlocked(atLevel: character.prayer, rules: rules).map(\.id),
            bag: consumables,
            speciesID: speciesID,
            seed: seed,
            rulesVersion: rules.schemaVersion,
            formerSelf: formerSelf
        )
    }

    /// Nil when `character`'s snapshot is one the engine can actually score.
    /// Under v2 (`rules.damageFromWeaponSkills == false`) every attack still
    /// reads the single `maxHit`, so there is nothing to check. Under v3 the
    /// engine needs one `maxHitByAttack` figure per attack card, snapshotted
    /// from `DamageSkills.forAttacks(weapon:)`; a worn weapon this bag holds
    /// but the catalogue or the damage table no longer names comes back nil,
    /// and would otherwise open a fight the engine could not price a single
    /// attack for.
    static func unplayableReason(
        weapon: ItemID?, character: CombatStatistics, rules: CombatRules
    ) -> FightOpenError.UnplayableReason? {
        guard rules.damageFromWeaponSkills else { return nil }
        let expected = DamageSkills.forAttacks(weapon: weapon)?.count
        guard let figures = character.maxHitByAttack, let expected, !figures.isEmpty, figures.count == expected
        else {
            if let weapon { return .unknownWeapon(weapon) }
            return .missingMaxHitByAttack
        }
        return nil
    }

    /// An open row that cannot be resumed (its rules retired, or its stored
    /// input no longer decodes or names a species the registry knows) can
    /// never end by a win, a death or a Flee, so it would block every fight
    /// after it. It closes as abandoned, without penalty, when the next opens.
    func closeUnresumableEncounters(_ db: Database, at date: Date, for user: UserID) throws {
        for row in try openFightRows(db, for: user) {
            let reason: FightAbandonment
            if CombatRules.supported(schemaVersion: row["rules_version"]) == nil {
                reason = .rulesRetired
            } else if resumableTicket(row) == nil {
                reason = .unreadable
            } else {
                continue
            }
            try db.execute(
                sql: "UPDATE fight SET abandoned_at = ?, abandoned_reason = ? WHERE id = ?",
                arguments: [date.timeIntervalSince1970, reason.rawValue, row["id"] as Int64]
            )
        }
    }

    public func keepPlays(
        fightID: Int64, plays: [FightPlay], at date: Date, for user: UserID
    ) async throws -> FightKeeping {
        guard date.timeIntervalSince1970.isFinite else { throw SQLiteFightStoreError.invalidDate }
        return try await database.writer.write { db in
            let row: Row
            switch try fightToPlay(db, fightID: fightID, for: user) {
            case .open(let open): row = open
            case .ended: return .rejected(.alreadySubmitted)
            case .refused(let rejection): return .rejected(rejection)
            }
            guard let open = resumableTicket(row), let rules = CombatRules.supported(schemaVersion: open.input.rulesVersion)
            else { throw SQLiteFightStoreError.corruptRow(fightID) }
            guard plays.count > open.plays.count, plays.starts(with: open.plays) else { return .kept(open.plays) }

            // What was eaten or drunk is gone from now on, however it ends.
            var used: [ItemID: Int] = [:]
            do {
                var state = try FightState(input: open.input, rules: rules, replaying: open.plays)
                for play in plays.dropFirst(open.plays.count) {
                    try state.apply(play)
                    switch play {
                    case .play(.eat(let item)), .play(.drink(let item)): used[item, default: 0] += 1
                    default: break
                    }
                }
            } catch is FightError {
                return .rejected(.invalidPlays)
            }
            let held = try readStacks(db, for: user)
            for (item, quantity) in used {
                guard (held.first { $0.itemID == item }?.quantity ?? 0) >= quantity else { return .rejected(.invalidPlays) }
            }
            for (item, quantity) in used {
                try adjust(db, item: item, by: -quantity, at: date, for: user)
            }
            try db.execute(
                sql: "UPDATE fight SET open_plays_json = ? WHERE id = ? AND user_id = ?",
                arguments: [String(decoding: try APIJSONCoding.encode(plays), as: UTF8.self), fightID, user.rawValue]
            )
            return .kept(plays)
        }
    }

    private enum FightToPlay {
        case open(Row)
        case ended(Row)
        case refused(FightRejection)
    }

    /// The row of a fight somebody means to play on or to end, and whether it
    /// still can be.
    private func fightToPlay(_ db: Database, fightID: Int64, for user: UserID) throws -> FightToPlay {
        guard let row = try Row.fetchOne(
            db,
            sql: """
                SELECT id, input_json, submitted_at, rules_version, abandoned_at,
                    choices_json, fingerprint, result_json, open_plays_json, lost_if_open_at
                FROM fight WHERE id = ? AND user_id = ?
                """,
            arguments: [fightID, user.rawValue]
        ) else { return .refused(.notFound) }
        // Ahead of the rules check: a rules change between a lost answer
        // and its retry must not cost the player the result.
        if (row["submitted_at"] as Double?) != nil { return .ended(row) }
        guard CombatRules.supported(schemaVersion: row["rules_version"]) != nil else { return .refused(.staleRules) }
        if (row["abandoned_at"] as Double?) != nil { return .refused(.abandoned) }
        return .open(row)
    }

    public func submit(
        fightID: Int64,
        plays: [FightPlay],
        fingerprint: String,
        at date: Date,
        for user: UserID
    ) async throws -> FightSubmission {
        guard date.timeIntervalSince1970.isFinite else { throw SQLiteFightStoreError.invalidDate }
        return try await database.writer.write { db in
            let row: Row
            switch try fightToPlay(db, fightID: fightID, for: user) {
            case .open(let open): row = open
            case .ended(let ended):
                guard let result = storedResult(ended, plays: plays, fingerprint: fingerprint) else {
                    return .rejected(.alreadySubmitted)
                }
                return .accepted(result)
            case .refused(let rejection): return .rejected(rejection)
            }
            guard let open = resumableTicket(row),
                  let storedRules = CombatRules.supported(schemaVersion: open.input.rulesVersion) else {
                throw SQLiteFightStoreError.corruptRow(fightID)
            }
            guard open.plays == plays else { return .rejected(.turnsMissing) }
            let input = open.input
            // The fight replays under the rules it was opened with, never
            // the store's current default.
            let log: FightLog
            do {
                log = try FightEngine.run(input: input, plays: plays, rules: storedRules)
            } catch is FightError {
                return .rejected(.invalidPlays)
            }
            guard try log.fingerprint() == fingerprint else {
                return .rejected(.replayMismatch)
            }
            return .accepted(try settle(db, log, of: open, rules: storedRules, endedAt: date, at: date, for: user))
        }
    }

    public func loseFightLeftOpen(at date: Date, for user: UserID) async throws {
        guard date.timeIntervalSince1970.isFinite else { throw SQLiteFightStoreError.invalidDate }
        @Sendable func leftOpen(_ db: Database) throws -> FightTicket? {
            guard let open = try fightOpenEncounter(db, for: user), let lostAt = open.lostAt, lostAt <= date else { return nil }
            return open
        }
        // Asked at every read of the road, so it writes only when there is one.
        guard try await database.writer.read({ db in try leftOpen(db) }) != nil else { return }
        try await database.writer.write { db in
            guard let open = try leftOpen(db), let lostAt = open.lostAt,
                  let rules = CombatRules.supported(schemaVersion: open.input.rulesVersion) else { return }
            var state = try FightState(input: open.input, rules: rules, replaying: open.plays)
            // One that was over, and only its end never sent, ends as it was played.
            let wasOver = state.isOver
            state.loseByLeaving()
            guard let outcome = state.outcome else { return }
            let log = FightLog(input: open.input, plays: open.plays, events: state.events, outcome: outcome)
            _ = try settle(db, log, of: open, rules: rules, endedAt: lostAt, at: date, leftOpen: !wasOver, for: user)
        }
    }

    /// Pays or takes what the end of a fight brings, and closes it. `endedAt`
    /// is when it ended, which is when the pile began to rot; `date` is now.
    private func settle(
        _ db: Database, _ log: FightLog, of open: FightTicket, rules storedRules: CombatRules,
        endedAt: Date, at date: Date, leftOpen: Bool = false, for user: UserID
    ) throws -> FightResultPayload {
        let fightID = open.fightID, input = open.input
        let computed = try log.fingerprint()
        // What it is worn for ends with the fight, so a piece that breaks
        // here fought to the last blow. Before a knock-out drops anything.
        let broken = try wearGear(readStacks(db, for: user).compactMap { $0.wornSlot == nil ? nil : $0.itemID },
                                  by: .fight, id: "fight-\(fightID)", at: date, in: db, for: user)
        var kept: [ItemStack] = []
        var dropped: [ItemStack] = []
        var lostForGood: [ItemStack]?
        // What the caller sees in the accepted `FightResultPayload`.
        // Equal to `log.outcome` for every outcome except `.won`, whose
        // drops are filtered below.
        var responseOutcome = log.outcome
        let outcomeName: String
        switch log.outcome {
        case .won(let drops):
            outcomeName = "won"
            // Coins are retired (Ollie, 24 Sep): `drops` here still
            // includes a coins stack when the species' table rolled
            // one — `DropRoll` is deliberately unchanged so the
            // fingerprint above, and every already-installed client's
            // replay, keep matching (see `DropRoll.swift`). Nothing
            // past this point credits it, records it in `fight_drop`,
            // or shows it to the player.
            //
            // Outfit pieces go the same way where they count for lifting
            // XP. The species tables still name some, at rates from before
            // they counted; `FightGearOdds` decides those finds instead.
            let creditedDrops = Self.together(
                drops.filter(isCredited) + (try roadFinds(db, from: input.speciesID, fightID: fightID, for: user)))
            for drop in creditedDrops {
                try adjust(db, item: drop.itemID, by: drop.quantity, at: date, for: user)
                try db.execute(
                    sql: "INSERT INTO fight_drop (fight_id, user_id, item_id, quantity) VALUES (?, ?, ?, ?)",
                    arguments: [fightID, user.rawValue, drop.itemID.rawValue, drop.quantity]
                )
            }
            responseOutcome = .won(drops: creditedDrops)
        case .knockedOut:
            outcomeName = "knocked_out"
            // Protect Item is a perk of the prayer level, never lit in a fight.
            let protectItem = input.character.prayer >= storedRules.protectItemPrayerLevel
            let bag = try readStacks(db, for: user).map { ItemStack(itemID: $0.itemID, quantity: $0.quantity) }
            let resolution = DeathResolver.resolve(bag: bag, protectItem: protectItem, rules: storedRules)
            lostForGood = try readFallenPile(db, at: endedAt, for: user)?.items
            kept = resolution.kept
            dropped = resolution.dropped
            for stack in dropped {
                try adjust(db, item: stack.itemID, by: -stack.quantity, at: date, for: user)
                try db.execute(
                    sql: """
                        INSERT INTO pile_item (user_id, fight_id, item_id, quantity, dropped_at)
                        VALUES (?, ?, ?, ?, ?)
                        """,
                    arguments: [user.rawValue, fightID, stack.itemID.rawValue, stack.quantity,
                                endedAt.timeIntervalSince1970]
                )
            }
        case .fled:
            outcomeName = "fled"
        }

        let isLostToFormerSelf = input.speciesID == FormerSelf.speciesID && log.outcome == .knockedOut
        let result = FightResultPayload(
            fightID: fightID, outcome: responseOutcome, turns: log.turns, fingerprint: computed,
            kept: kept, dropped: dropped, lostForGood: lostForGood, bag: try readBag(db, for: user),
            formerSelfLeg: try isLostToFormerSelf ? journey.onCurrentRoad(db, for: user).formerSelfLegAfterLoss(db, for: user) : nil,
            broken: broken.isEmpty ? nil : broken, leftOpen: leftOpen ? true : nil
        )
        // Only time orders a knock-out against a walk, and at the same
        // instant the knock-out comes last (`Journey.standing`). Never
        // stamped before the latest walk on record, so a clock that went
        // back cannot leave the traveller where they fell.
        let latestWalk = try Double.fetchOne(
            db, sql: "SELECT MAX(spent_at) FROM journey_spend WHERE user_id = ?", arguments: [user.rawValue]
        )
        // `choices_json` keeps its v11 name; it holds the plays from here on.
        try db.execute(
            sql: """
                UPDATE fight SET submitted_at = ?, choices_json = ?, outcome = ?, fingerprint = ?, result_json = ?,
                    open_plays_json = NULL
                WHERE id = ? AND user_id = ?
                """,
            arguments: [
                max(endedAt.timeIntervalSince1970, latestWalk ?? -.infinity),
                String(decoding: try APIJSONCoding.encode(log.plays), as: UTF8.self),
                outcomeName, computed,
                String(decoding: try APIJSONCoding.encode(result), as: UTF8.self),
                fightID, user.rawValue
            ]
        )
        if case .won = responseOutcome { try regions.openNextIfEarned(db, at: endedAt, for: user) }
        return result
    }

    /// What this win leaves beside the creature's own drops: an outfit piece
    /// (`FightGearOdds`), and whatever else it had on it (`WildFinds`). Rolled
    /// here and nowhere else, on the server's own chance: the phone holds the
    /// fight's seed, so a roll taken from that could be read before the fight
    /// and tried again.
    ///
    /// Each creature the road holds is rolled for once: on the first win
    /// against it, where it stands, since the walk that met it. On the harder
    /// way of a fork everything is rolled that many times over, the creature's
    /// own table too, which the fight's log has rolled once already.
    private func roadFinds(
        _ db: Database, from speciesID: SpeciesID, fightID: Int64, for user: UserID
    ) throws -> [ItemStack] {
        guard let fight = try Row.fetchOne(db, sql: "SELECT opened_at, leg FROM fight WHERE id = ? AND user_id = ?",
                                            arguments: [fightID, user.rawValue])
        else { return [] }
        // Asked before this win opens the next region, so the road is still the
        // one that was fought on.
        let road = try regions.current(db, for: user)
        guard let leg = fight["leg"] as Int?, let species = SpeciesRegistry.species(speciesID),
              let walk = try journeyLastWalk(db, by: fight["opened_at"], for: user),
              let step = walk.steps.first(where: { $0.to == leg }),
              Journey.roadHolds(species, regionID: walk.regionID, leg: leg, from: step.from, ordinal: walk.ordinal,
                                constants: road.constants)
        else { return [] }
        let wins = try Double.fetchAll(
            db,
            sql: "SELECT opened_at FROM fight WHERE user_id = ? AND species_id = ? AND leg = ? AND outcome = 'won'",
            arguments: [user.rawValue, speciesID.rawValue, leg]
        )
        guard try !wins.contains(where: { try journeyLastWalk(db, by: $0, for: user)?.ordinal == walk.ordinal }) else {
            return []
        }
        return (0..<road.constants.spoils(regionID: walk.regionID, leg: leg)).flatMap { time -> [ItemStack] in
            var again: [ItemStack] = []
            if time > 0 {
                var stream = SeededStream(seed: UInt64(gearRoll() * 0x1p53), name: "harder_way", ordinals: [fightID])
                again = DropRoll.roll(table: species.drops, stream: &stream).filter(isCredited)
            }
            guard let outfits else { return again }
            let piece = FightGearOdds.proposed.find(from: species, in: outfits, findRoll: gearRoll(), pickRoll: gearRoll())
            return again + ((piece.map { [$0] } ?? []) + WildFinds.roll(from: species, nextRoll: gearRoll))
                .map { ItemStack(itemID: $0, quantity: 1) }
        }
    }

    /// Whether what a species' table names is given: `settle` has the reasons.
    private func isCredited(_ drop: ItemStack) -> Bool {
        drop.itemID != ItemCatalog.coins && outfits?.itemIDs.contains(drop.itemID) != true
    }

    /// One stack of each thing, in the order they were found.
    private static func together(_ stacks: [ItemStack]) -> [ItemStack] {
        stacks.reduce(into: []) { all, stack in
            if let known = all.firstIndex(where: { $0.itemID == stack.itemID }) {
                all[known] = ItemStack(itemID: stack.itemID, quantity: all[known].quantity + stack.quantity)
            } else {
                all.append(stack)
            }
        }
    }

    public func hasOpenFight(for user: UserID) async throws -> Bool? {
        try await database.writer.read { db in
            try fightOpenEncounter(db, for: user) != nil
        }
    }

    public func records(for user: UserID) async throws -> [SpeciesRecordCounts] {
        try await database.writer.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT species_id,
                        COUNT(submitted_at) AS fought,
                        SUM(CASE WHEN outcome = 'won' THEN 1 ELSE 0 END) AS killed,
                        SUM(CASE WHEN outcome = 'knocked_out' THEN 1 ELSE 0 END) AS killed_you,
                        SUM(CASE WHEN submitted_at IS NULL THEN 1 ELSE 0 END) AS walked_past
                    FROM fight
                    WHERE user_id = ? AND (submitted_at IS NOT NULL OR abandoned_reason = ?)
                    GROUP BY species_id
                    ORDER BY species_id
                    """,
                arguments: [user.rawValue, FightAbandonment.walkedPast.rawValue]
            )
            var records: [SpeciesRecordCounts] = []
            for row in rows {
                let speciesID: String = row["species_id"]
                let drops = try Row.fetchAll(
                    db,
                    sql: """
                        SELECT DISTINCT drop_row.item_id
                        FROM fight_drop drop_row
                        JOIN fight ON fight.id = drop_row.fight_id
                        WHERE fight.user_id = ? AND fight.species_id = ?
                        ORDER BY drop_row.item_id
                        """,
                    arguments: [user.rawValue, speciesID]
                ).map { ItemID(rawValue: $0["item_id"] as String) }
                records.append(SpeciesRecordCounts(
                    speciesID: SpeciesID(rawValue: speciesID),
                    fought: row["fought"], killed: row["killed"], killedYou: row["killed_you"],
                    dropsSeen: drops, walkedPast: row["walked_past"]
                ))
            }
            return records
        }
    }

    public func formerSelves(for user: UserID) async throws -> [FormerSelfRecordPayload] {
        try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT input_json, outcome, COALESCE(submitted_at, opened_at) AS ended_at FROM fight
                    WHERE user_id = ? AND species_id = ? AND (outcome IS NOT NULL OR abandoned_reason = ?)
                    ORDER BY id
                    """,
                arguments: [user.rawValue, FormerSelf.speciesID.rawValue, FightAbandonment.walkedPast.rawValue]
            ).compactMap { row -> FormerSelfRecordPayload? in
                let input = try APIJSONCoding.decode(FightInput.self, from: Data((row["input_json"] as String).utf8))
                guard let former = input.formerSelf else { return nil }
                let ending: FormerSelfRecordPayload.Ending
                switch row["outcome"] as String? {
                case "won": ending = .won
                case "knocked_out": ending = .lost
                case "fled": ending = .fled
                default: ending = .walkedPast
                }
                return FormerSelfRecordPayload(ending: ending, totalLevel: former.totalLevel,
                                               totalLevelNow: former.totalLevelNow,
                                               date: Date(timeIntervalSince1970: row["ended_at"]))
            }
        }
    }

    // MARK: Rows

    typealias StackRow = BagStackRow

    /// Delegates to the free function beside `bagAdjust` so `SQLiteShopStore`
    /// (`ShopStores.swift`'s own read of `bag_item`, `docs/superpowers/plans/
    /// 2026-09-06-coins-and-shop.md`) shares one definition of this
    /// projection rather than a verbatim copy.
    func readStacks(_ db: Database, for user: UserID) throws -> [StackRow] {
        try bagReadStacks(db, for: user)
    }

    func readBag(_ db: Database, for user: UserID) throws -> BagPayload {
        try bagReadBag(db, for: user)
    }

    /// Adds `delta` units (negative to remove). Shares `bagAdjust`, the one
    /// definition of a bag credit or debit, with any other store that needs
    /// to touch `bag_item` inside its own transaction (`it-drop-table`'s
    /// session drop open route, `SQLiteSessionDropStore.swift`).
    func adjust(_ db: Database, item: ItemID, by delta: Int, at date: Date, for user: UserID) throws {
        try bagAdjust(db, item: item, by: delta, at: date, for: user)
    }

    // MARK: BagStore

    public func bag(for user: UserID) async throws -> BagPayload {
        try await database.writer.read { db in
            try readBag(db, for: user)
        }
    }
}

extension SQLiteFightStore: BagStore {
    public func wear(
        itemID: ItemID?,
        slot: WornSlot,
        levelsBySkill: [Skill: Int],
        at date: Date,
        for user: UserID
    ) async throws -> BagUpdateResult {
        guard date.timeIntervalSince1970.isFinite else { throw SQLiteFightStoreError.invalidDate }
        return try await database.writer.write { db in
            try bagWear(itemID: itemID, slot: slot, levelsBySkill: levelsBySkill,
                        at: date, in: db, for: user)
        }
    }

    public func repair(_ request: GearRepairRequest, at date: Date, for user: UserID) async throws -> GearRepairResult {
        guard date.timeIntervalSince1970.isFinite else { throw SQLiteFightStoreError.invalidDate }
        return try await database.writer.write { db in try repairGear(request, at: date, in: db, for: user) }
    }

    public func pile(at date: Date, for user: UserID) async throws -> PilePayload {
        guard date.timeIntervalSince1970.isFinite else { throw SQLiteFightStoreError.invalidDate }
        return try await database.writer.read { db in
            try readFallenPile(db, at: date, for: user).map { PilePayload($0) } ?? .empty
        }
    }

    /// Only once the traveller has reached it (`FallenPilePayload`). A retry
    /// finds it gone and answers with nothing.
    public func recoverPile(at date: Date, for user: UserID) async throws -> PilePayload {
        guard date.timeIntervalSince1970.isFinite else { throw SQLiteFightStoreError.invalidDate }
        return try await database.writer.write { db in
            guard let pile = try readFallenPile(db, at: date, for: user), pile.isReached else { return .empty }
            for stack in pile.items {
                try adjust(db, item: stack.itemID, by: stack.quantity, at: date, for: user)
            }
            try db.execute(
                sql: "UPDATE pile_item SET recovered_at = ? WHERE user_id = ? AND fight_id = ? AND recovered_at IS NULL",
                arguments: [date.timeIntervalSince1970, user.rawValue, pile.fightID]
            )
            return PilePayload(pile)
        }
    }

    /// What fell at the latest knock-out, rotted since, less the days the
    /// pause toggle held it (invariant 17 of the world map document). Nil once
    /// it has been picked up or the road has taken all of it.
    ///
    /// Only the latest: a knock-out takes for good whatever still lay there
    /// from the one before, even if nothing falls this time. That is told by
    /// the fights themselves, so no late or repeated request can bring an
    /// older pile back. Nil too on a road the traveller has finished: beating
    /// its boss closed it for good, with whatever was left on it.
    private func readFallenPile(_ db: Database, at date: Date, for user: UserID) throws -> FallenPilePayload? {
        let rows = try Row.fetchAll(
            db,
            sql: """
                SELECT pile.fight_id, pile.item_id, pile.quantity, pile.dropped_at,
                    fight.species_id, fight.opened_at, fight.region_id, fight.leg
                FROM pile_item pile JOIN fight ON fight.id = pile.fight_id
                WHERE pile.user_id = :user AND pile.recovered_at IS NULL AND pile.fight_id = (
                    SELECT MAX(id) FROM fight WHERE user_id = :user AND outcome = 'knocked_out'
                )
                ORDER BY pile.id
                """,
            arguments: ["user": user.rawValue]
        )
        guard let first = rows.first else { return nil }
        let droppedAt = Date(timeIntervalSince1970: first["dropped_at"])
        let pauses = SkillDecay.effectiveIntervals(try rawPauseIntervals(in: db, for: user), rules: .default, now: date)
        let items = PileRot.remaining(
            dropped: rows.map { ItemStack(itemID: ItemID(rawValue: $0["item_id"]), quantity: $0["quantity"]) },
            droppedAt: droppedAt, now: date, pauses: pauses, rules: rules
        )
        guard !items.isEmpty else { return nil }
        let place = try fightPlace(
            db, regionID: first["region_id"], openedAt: first["opened_at"], leg: first["leg"], for: user
        )
        guard try place.regionID == regions.current(db, for: user).regionID else { return nil }
        return FallenPilePayload(
            fightID: first["fight_id"], speciesID: first["species_id"], regionID: place.regionID, leg: place.leg,
            isReached: try journey.standing(db, in: place.regionID, for: user).position >= place.leg,
            droppedAt: droppedAt,
            nextLossAt: PileRot.nextLoss(droppedAt: droppedAt, now: date, pauses: pauses, rules: rules),
            isHeld: try decayIsPaused(at: date, in: db, for: user) ? true : nil, items: items
        )
    }
}

/// Both the generic bag endpoint and discovery action use this one authority.
/// Legacy Barbell conflicts are cleared in the same transaction as the wear.
func bagWear(itemID: ItemID?, slot: WornSlot, levelsBySkill: [Skill: Int],
             at date: Date, in db: Database, for user: UserID) throws -> BagUpdateResult {
    if let itemID {
        guard let item = ItemCatalog.item(itemID) else { return .unknownItem }
        guard item.slot == slot else { return .wrongSlot }
        let owned = try bagReadStacks(db, for: user).contains { $0.itemID == itemID }
        guard owned else { return .notOwned }
        if let requirement = item.requirement,
           !ItemCatalog.canEquip(item, levelsBySkill: levelsBySkill) {
            return .requirementNotMet(requirement)
        }
        if try isGearBroken(itemID, in: db, for: user) { return .broken }
    }
    let wornBefore = try equipmentStateJSON(in: db, for: user)
    if itemID != nil && (slot == .weapon || slot == .shield) {
        try db.execute(sql: "UPDATE equipment_drop SET equipped_at = NULL WHERE user_id = ? AND equipped_at IS NOT NULL AND slot = 'weapon'",
                       arguments: [user.rawValue])
    }
    if let itemID, ItemCatalog.item(itemID)?.twoHanded == true {
        try db.execute(sql: "UPDATE bag_item SET worn_slot = NULL, updated_at = ? WHERE user_id = ? AND worn_slot = 'shield'",
                       arguments: [date.timeIntervalSince1970, user.rawValue])
    } else if itemID != nil && slot == .shield {
        let wornWeapon = try String.fetchOne(db, sql: "SELECT item_id FROM bag_item WHERE user_id = ? AND worn_slot = 'weapon' AND quantity > 0",
                                              arguments: [user.rawValue])
        if let wornWeapon, ItemCatalog.item(ItemID(rawValue: wornWeapon))?.twoHanded == true {
            try db.execute(sql: "UPDATE bag_item SET worn_slot = NULL, updated_at = ? WHERE user_id = ? AND worn_slot = 'weapon'",
                           arguments: [date.timeIntervalSince1970, user.rawValue])
        }
    }
    try db.execute(sql: "UPDATE bag_item SET worn_slot = NULL, updated_at = ? WHERE user_id = ? AND worn_slot = ?",
                   arguments: [date.timeIntervalSince1970, user.rawValue, slot.rawValue])
    if let itemID {
        try db.execute(sql: "UPDATE bag_item SET worn_slot = ?, updated_at = ? WHERE user_id = ? AND item_id = ?",
                       arguments: [slot.rawValue, date.timeIntervalSince1970, user.rawValue, itemID.rawValue])
    }
    try recordWornGear(changedFrom: wornBefore, at: date, in: db, for: user)
    return .updated(try bagReadBag(db, for: user))
}

/// The one definition of a bag credit or debit, shared by every store that
/// touches `bag_item` inside its own transaction: a fight's consumption and
/// payout, the pile's recovery (both above, via `SQLiteFightStore.adjust`),
/// and the session drop table's `open(workoutID:at:for:)`, in
/// `SQLiteSessionDropStore.swift` — the free function `writeSessionDrops`
/// there only inserts `session_drop` rows and never touches `bag_item`, so it
/// does not go through this. Adds `delta` units
/// (negative to remove). A debit that reaches zero keeps its row with
/// quantity 0 and loses its worn slot. Debits never go through the upsert:
/// SQLite checks the proposed row against `CHECK (quantity >= 0)` before it
/// detects the conflict, so a negative proposed quantity would be refused
/// outright.
func bagAdjust(_ db: Database, item: ItemID, by delta: Int, at date: Date, for user: UserID) throws {
    if delta >= 0 {
        try db.execute(
            sql: """
                INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                VALUES (?, ?, ?, NULL, ?)
                ON CONFLICT (user_id, item_id) DO UPDATE SET
                    quantity = quantity + excluded.quantity,
                    updated_at = excluded.updated_at
                """,
            arguments: [user.rawValue, item.rawValue, delta, date.timeIntervalSince1970]
        )
    } else {
        // Only a debit can change what is worn: a credit leaves the slot alone.
        let wornBefore = try equipmentStateJSON(in: db, for: user)
        try db.execute(
            sql: """
                UPDATE bag_item SET
                    quantity = quantity + ?,
                    worn_slot = CASE WHEN quantity + ? <= 0 THEN NULL ELSE worn_slot END,
                    updated_at = ?
                WHERE user_id = ? AND item_id = ?
                """,
            arguments: [delta, delta, date.timeIntervalSince1970, user.rawValue, item.rawValue]
        )
        try recordWornGear(changedFrom: wornBefore, at: date, in: db, for: user)
    }
}

/// The user's one open encounter (the unique index allows no second) if it
/// can still be resumed, decoded exactly as it was issued. Shared with
/// `SQLiteShopStore`, which will not sell food or potions the open
/// encounter's board still counts on.
func fightOpenEncounter(_ db: Database, for user: UserID) throws -> FightTicket? {
    try openFightRows(db, for: user).lazy.compactMap(resumableTicket).first
}

/// The fight `fightOpenEncounter` would resume, as the road tells of it. Shared
/// with `SQLiteJourneyStore`, which lets nobody walk while there is one.
func fightOnTheRoad(_ db: Database, for user: UserID) throws -> JourneyOpenFightPayload? {
    guard let open = try fightOpenEncounter(db, for: user),
          let row = try Row.fetchOne(
              db, sql: "SELECT region_id, opened_at, leg FROM fight WHERE user_id = ? AND id = ?",
              arguments: [user.rawValue, open.fightID]
          ) else { return nil }
    let place = try fightPlace(
        db, regionID: row["region_id"], openedAt: row["opened_at"], leg: row["leg"], for: user
    )
    return JourneyOpenFightPayload(speciesID: open.species.id.rawValue, leg: place.leg)
}

/// Whether the player has beaten `boss` in `regionID` (`fi-bosses`). Shared
/// with `SQLiteJourneyStore`, so what the journey says and what `open` refuses
/// cannot disagree. `before` leaves out a fight opened then or later.
func fightBossDefeated(
    _ db: Database, boss: SpeciesID, regionID: String, before: Double? = nil, for user: UserID
) throws -> Bool {
    try fightWon(db, against: boss, in: regionID, before: before, for: user) != nil
}

/// Where a fight was. One from before v108 keeps no region and was in the
/// Lowlands; one from before v109 keeps no leg either, so it is taken to be
/// where the latest walk by then had ended.
private func fightPlace(
    _ db: Database, regionID: String?, openedAt: Double, leg: Int?, for user: UserID
) throws -> (regionID: String, leg: Int) {
    (regionID ?? SQLiteJourneyStore.firstRegionID,
     try leg ?? journeyLastWalk(db, by: openedAt, for: user)?.toLeg ?? Journey.entranceLeg)
}

private func openFightRows(_ db: Database, for user: UserID) throws -> [Row] {
    try Row.fetchAll(
        db,
        sql: """
            SELECT id, rules_version, input_json, open_plays_json, lost_if_open_at FROM fight
            WHERE user_id = ? AND submitted_at IS NULL AND abandoned_at IS NULL
            """,
        arguments: [user.rawValue]
    )
}

/// Nil for a row that can never be resumed. Never throws: an unreadable row
/// must not turn every later fight into a server error.
private func resumableTicket(_ row: Row) -> FightTicket? {
    guard let rules = CombatRules.supported(schemaVersion: row["rules_version"]),
          let input = try? APIJSONCoding.decode(FightInput.self, from: Data((row["input_json"] as String).utf8)),
          let species = input.opponent(rules: rules),
          let plays = try? APIJSONCoding.decode(
              [FightPlay].self, from: Data(((row["open_plays_json"] as String?) ?? "[]").utf8)
          ),
          (try? FightState(input: input, rules: rules, replaying: plays)) != nil else { return nil }
    return FightTicket(fightID: row["id"], input: input, species: species, plays: plays,
                       lostAt: (row["lost_if_open_at"] as Double?).map(Date.init(timeIntervalSince1970:)))
}

/// The last fight, when it was lost by leaving it open and its player has not
/// walked on since. For `SQLiteJourneyStore`, which tells the phone.
func fightLostByLeaving(_ db: Database, for user: UserID) throws -> JourneyLostFightPayload? {
    guard let row = try Row.fetchOne(
        db,
        sql: """
            SELECT id, rules_version, input_json, choices_json AS open_plays_json, lost_if_open_at, result_json, submitted_at
            FROM fight WHERE user_id = ? ORDER BY id DESC LIMIT 1
            """,
        arguments: [user.rawValue]
    ),
        let resultJSON = row["result_json"] as String?,
        let result = try? APIJSONCoding.decode(FightResultPayload.self, from: Data(resultJSON.utf8)), result.leftOpen == true,
        try journeyLastWalk(db, for: user).map({ $0.spentAt.timeIntervalSince1970 <= (row["submitted_at"] as Double) }) ?? true,
        let ticket = resumableTicket(row) else { return nil }
    return JourneyLostFightPayload(ticket: FightTicketPayload(ticket), result: result)
}

/// What the accepted submission of a finished fight was answered with, when
/// this is that submission again: the same plays and the same fingerprint.
/// Nil for any other, and for a fight submitted before v81, which kept no
/// answer. Never throws: a row that no longer reads is simply already played.
private func storedResult(_ row: Row, plays: [FightPlay], fingerprint: String) -> FightResultPayload? {
    guard (row["fingerprint"] as String?) == fingerprint,
          let playsJSON = row["choices_json"] as String?,
          (try? APIJSONCoding.decode([FightPlay].self, from: Data(playsJSON.utf8))) == plays,
          let resultJSON = row["result_json"] as String? else { return nil }
    return try? APIJSONCoding.decode(FightResultPayload.self, from: Data(resultJSON.utf8))
}

/// One `bag_item` row: `SQLiteFightStore.readStacks` and `SQLiteShopStore`'s
/// own read of the bag share this shape rather than each declaring their own.
struct BagStackRow: Sendable, Equatable {
    let itemID: ItemID
    let quantity: Int
    let wornSlot: WornSlot?
}

/// The one definition of "every stack a user holds", shared by
/// `SQLiteFightStore.readStacks` and `SQLiteShopStore` (`ShopStores.swift`),
/// which previously carried a verbatim copy of this query and the one below.
func bagReadStacks(_ db: Database, for user: UserID) throws -> [BagStackRow] {
    try Row.fetchAll(
        db,
        sql: """
            SELECT item_id, quantity, worn_slot FROM bag_item
            WHERE user_id = ? AND quantity > 0
            ORDER BY updated_at, item_id
            """,
        arguments: [user.rawValue]
    ).map { row in
        BagStackRow(
            itemID: ItemID(rawValue: row["item_id"]),
            quantity: row["quantity"],
            wornSlot: (row["worn_slot"] as String?).flatMap(WornSlot.init(rawValue:))
        )
    }
}

/// What a user has on. The table allows one item a slot.
func bagReadWorn(_ db: Database, for user: UserID) throws -> [WornSlot: ItemID] {
    Dictionary(uniqueKeysWithValues: try bagReadStacks(db, for: user).compactMap { stack in
        stack.wornSlot.map { ($0, stack.itemID) }
    })
}

/// The `BagPayload` projection of `bagReadStacks`, shared the same way, with
/// the drinks still waiting for a workout and the gear that has worn.
func bagReadBag(_ db: Database, for user: UserID) throws -> BagPayload {
    let stacks = try bagReadStacks(db, for: user)
    return BagPayload(
        stacks: stacks.map { ItemStack(itemID: $0.itemID, quantity: $0.quantity) },
        worn: stacks.compactMap { stack in
            stack.wornSlot.map { WornItemPayload(slot: $0.rawValue, itemID: stack.itemID.rawValue) }
        },
        coins: stacks.first { $0.itemID == ItemCatalog.coins }?.quantity ?? 0,
        waitingDrinks: try readWaitingDrinks(in: db, for: user),
        gear: try readGear(in: db, for: user)
    )
}
