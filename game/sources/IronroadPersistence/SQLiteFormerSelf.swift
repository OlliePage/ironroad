import Foundation
import GRDB
import IronroadCore

// `fi-former-self`: the traveller as they were 90 days ago, waiting on the
// last leg before a region's boss. Nothing is stored for one until it is
// fought or walked past: it is worked out from the history, the worn gear
// record and the walk that met it, and a fight then keeps its own copy.

extension SQLiteJourneyStore {
    struct FormerSelfMeeting {
        let leg: Int
        let former: FormerSelf
        /// The player's own levels when the two met.
        let levels: [Skill: Int]
    }

    /// The former self the player's latest walk met, and the leg it was on.
    ///
    /// It is there whether the player is stronger than it, level with it or
    /// weaker. Ollie, 28 December 2026: "If you're weaker than you were 90 days
    /// ago, then you should be shown that, and you should be shown that your
    /// weaker version of yourself dominates you. And that's life, kid."
    ///
    /// Everything is judged as of that walk: the walk's own answer, a read
    /// after a lost answer, the card and the fight all have to tell of the same
    /// one. There is none only when
    /// - the walk did not cross the leg it stands on,
    /// - what was worn that long ago is not known, or nothing was recorded yet,
    /// - it has been beaten in this region already.
    func formerSelf(
        _ db: Database, rules: CombatRules = .default, for user: UserID
    ) throws -> FormerSelfMeeting? {
        guard let walk = try journeyLastWalk(db, for: user), let day = FormerSelf.day(before: walk.spentAt) else {
            return nil
        }
        let walkedAt = walk.spentAt.timeIntervalSince1970
        guard let leg = constants.formerSelfLeg(
            for: walk.regionID, after: walk.fromLeg, isOwed: try formerSelfIsOwed(db, before: walkedAt, for: user)
        ), leg <= walk.toLeg,
              try !fightBossDefeated(db, boss: FormerSelf.speciesID, regionID: walk.regionID,
                                     before: walkedAt, for: user),
              let levels = try self.levels(on: day, and: walk.spentAt, in: db, for: user) else { return nil }

        let worn = try readWornGear(at: day, in: db, for: user)
        let pieces = (worn?.generic ?? []).map { (slot: $0.slot, itemID: ItemID(rawValue: $0.itemID)) }
        let barbell = EquipmentItemID.ironboundBarbell.rawValue
        let held = pieces.first { $0.slot == WornSlot.weapon.rawValue }?.itemID
            ?? (worn?.legacy.contains { $0.itemID == barbell } == true ? ItemID(rawValue: barbell) : nil)
        // Something the catalogue no longer knows cannot be swung.
        let weapon = DamageSkills.forAttacks(weapon: held) == nil ? nil : held
        let armour = pieces.filter { $0.slot != WornSlot.weapon.rawValue }
        let former = FormerSelf(
            character: WornFightBonuses.applied(
                to: CombatStatistics.project(
                    levelsBySkill: levels.then, weapon: weapon,
                    bodyMassKilograms: try bodyMassResolver(db, day, user), rules: rules
                ),
                worn: pieces.map(\.itemID), levelsBySkill: levels.then, rules: rules
            ),
            weapon: weapon,
            armourDefence: armour.compactMap { ItemCatalog.item($0.itemID)?.defence }.reduce(0, +),
            totalLevel: HeadlineNumbers.totalLevel(levelsBySkill: levels.then),
            totalLevelNow: HeadlineNumbers.totalLevel(levelsBySkill: levels.now),
            armour: Dictionary(armour.map { ($0.slot, $0.itemID) }, uniquingKeysWith: { first, _ in first }),
            levels: Dictionary(uniqueKeysWithValues: levels.then.map { ($0.key.rawValue, $0.value) })
        )
        return FormerSelfMeeting(leg: leg, former: former, levels: levels.now)
    }

    /// Where the one that has just knocked the player out stands next.
    func formerSelfLegAfterLoss(_ db: Database, for user: UserID) throws -> Int? {
        let regionID = try journeyLastWalk(db, for: user)?.regionID ?? Self.firstRegionID
        let campfire = try standing(db, in: regionID, for: user).respawnLeg ?? Journey.entranceLeg
        return constants.formerSelfLeg(for: regionID, after: campfire, isOwed: true)
    }

    /// Called as a walk sets off: whatever the walk before it met, and nobody
    /// fought, has been walked past. It is written as a fight that never
    /// opened, which is what the bestiary counts, and what puts the next former
    /// self on the next leg that can hold it. That walk may have been on a road
    /// a beaten boss has closed since.
    func recordWalkedPast(_ db: Database, at date: Date, for user: UserID) throws {
        guard let walk = try journeyLastWalk(db, for: user) else { return }
        let store = try regions.roads(db, for: user).first { $0.regionID == walk.regionID }.map { on($0) } ?? self
        let rules = CombatRules.default
        let formerSelf = try store.formerSelf(db, for: user)
        for met in try store.unfought(on: walk, formerSelf: formerSelf, db, for: user) {
            let isFormerSelf = met.speciesID == FormerSelf.speciesID
            // It was never fought, so what the player would have fought it with
            // is not kept: bare hands and an empty bag stand for that.
            let input = FightInput(
                character: CombatStatistics.project(
                    levelsBySkill: isFormerSelf ? formerSelf?.levels ?? [:] : [:], weapon: nil, rules: rules),
                weapon: nil, armourDefence: 0, prayersUnlocked: [], bag: [], speciesID: met.speciesID,
                seed: 0, rulesVersion: rules.schemaVersion, formerSelf: isFormerSelf ? formerSelf?.former : nil
            )
            try db.execute(
                sql: """
                    INSERT INTO fight
                        (user_id, species_id, seed, rules_version, input_json, opened_at, region_id, leg,
                         abandoned_at, abandoned_reason)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    user.rawValue, met.speciesID.rawValue, SeedHex.encode(0), rules.schemaVersion,
                    String(decoding: try APIJSONCoding.encode(input), as: UTF8.self),
                    walk.spentAt.timeIntervalSince1970, walk.regionID, met.leg,
                    date.timeIntervalSince1970, FightAbandonment.walkedPast.rawValue
                ]
            )
        }
    }

    /// True when the last one met before `time` was not beaten: it was walked
    /// past, got away from, or won.
    private func formerSelfIsOwed(_ db: Database, before time: Double, for user: UserID) throws -> Bool {
        let row = try Row.fetchOne(
            db,
            sql: """
                SELECT outcome FROM fight
                WHERE user_id = ? AND species_id = ? AND opened_at < ?
                    AND (outcome IS NOT NULL OR abandoned_reason = ?)
                ORDER BY id DESC LIMIT 1
                """,
            arguments: [user.rawValue, FormerSelf.speciesID.rawValue, time, FightAbandonment.walkedPast.rawValue]
        )
        guard let row else { return false }
        return (row["outcome"] as String?) != "won"
    }

    /// The levels the history gives for each of the two dates, with fading
    /// counted up to it and nothing after it read. Nil when nothing had been
    /// recorded by the first, and for a history that cannot be replayed: a walk
    /// must never fail because there is nobody to meet.
    private func levels(
        on day: Date, and now: Date, in db: Database, for user: UserID
    ) throws -> (then: [Skill: Int], now: [Skill: Int])? {
        do {
            let (entries, _) = try readProjectionStream(from: db, for: user, bodyMassResolver: bodyMassResolver)
            guard entries.contains(where: { $0.occurredAt <= day }) else { return nil }
            let pauses = try skillPauseIntervals(in: db, for: user)
            let speeds = try decaySpeeds(in: db, for: user)
            func standing(at date: Date) throws -> [Skill: Int] {
                try Projection.replay(
                    stream: entries.filter { $0.occurredAt <= date }, versions: ScoringVersion.registry,
                    evaluateDecayThrough: date,
                    decayPauses: SkillDecay.effectiveIntervals(pauses, rules: .default, now: date), decaySpeeds: speeds
                ).totals.mapValues(\.level)
            }
            return (try standing(at: day), try standing(at: now))
        } catch let error as DatabaseError {
            throw error
        } catch {
            return nil
        }
    }
}
