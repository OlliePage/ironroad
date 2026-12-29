import Foundation
import GRDB
import IronroadCore

// `fi-former-self`: the traveller as they were 90 days ago, waiting on the
// last leg before a region's boss. Nothing is stored for one until it is
// fought: it is worked out from the history, the worn gear record and the walk
// that met it, and a fight then keeps its own copy.

extension SQLiteJourneyStore {
    /// The former self the player's latest walk met, and the leg it was on.
    ///
    /// Everything is judged as of that walk: the walk's own answer, a read
    /// after a lost answer, the card and the fight all have to tell of the same
    /// one. There is none when
    /// - the walk did not cross the leg it waits on,
    /// - what was worn that long ago is not known, or nothing was recorded yet,
    /// - the player's total level is no higher now. It is there to be outgrown,
    ///   so somebody coming back from time off never meets it,
    /// - it has been beaten in this region already.
    func formerSelf(
        _ db: Database, rules: CombatRules = .default, for user: UserID
    ) throws -> (leg: Int, former: FormerSelf)? {
        guard let walk = try journeyLastWalk(db, for: user),
              let leg = constants.formerSelfLeg(for: walk.regionID), walk.fromLeg < leg, leg <= walk.toLeg,
              let day = FormerSelf.day(before: walk.spentAt),
              try !fightBossDefeated(db, boss: FormerSelf.speciesID, regionID: walk.regionID,
                                     before: walk.spentAt.timeIntervalSince1970, for: user),
              let levels = try self.levels(on: day, and: walk.spentAt, in: db, for: user) else { return nil }
        let totalLevel = HeadlineNumbers.totalLevel(levelsBySkill: levels.then)
        let totalLevelNow = HeadlineNumbers.totalLevel(levelsBySkill: levels.now)
        guard totalLevelNow > totalLevel else { return nil }

        let worn = try readWornGear(at: day, in: db, for: user)
        let pieces = (worn?.generic ?? []).map { (slot: $0.slot, itemID: ItemID(rawValue: $0.itemID)) }
        let barbell = EquipmentItemID.ironboundBarbell.rawValue
        let held = pieces.first { $0.slot == WornSlot.weapon.rawValue }?.itemID
            ?? (worn?.legacy.contains { $0.itemID == barbell } == true ? ItemID(rawValue: barbell) : nil)
        // Something the catalogue no longer knows cannot be swung.
        let weapon = DamageSkills.forAttacks(weapon: held) == nil ? nil : held
        return (leg, FormerSelf(
            character: CombatStatistics.project(
                levelsBySkill: levels.then, weapon: weapon,
                bodyMassKilograms: try bodyMassResolver(db, day, user), rules: rules
            ),
            weapon: weapon,
            armourDefence: pieces.filter { $0.slot != WornSlot.weapon.rawValue }
                .compactMap { ItemCatalog.item($0.itemID)?.defence }.reduce(0, +),
            totalLevel: totalLevel, totalLevelNow: totalLevelNow
        ))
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
            let pauses = try rawPauseIntervals(in: db, for: user)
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
