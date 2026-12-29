import Foundation
import GRDB
import IronroadCore

/// Gives the capes (`SkillCapes`) that somebody's levels have earned and who has
/// none. Called wherever XP changes, inside the same write, with the levels as
/// they stand after it.
///
/// A cape is an ordinary piece of armour once it is given. A lost fight can take
/// it, and the road can take the pile it fell in. Only then is there another,
/// the next time XP arrives and the skill still stands at 99.
func giveSkillCapes(levelsBySkill: [Skill: Int], at date: Date, in db: Database, for user: UserID) throws {
    guard !SkillCapes.due(levelsBySkill: levelsBySkill, held: []).isEmpty else { return }
    let held = try Set(bagReadStacks(db, for: user).map(\.itemID)).union(itemsStillFallen(db, at: date, for: user))
    for cape in SkillCapes.due(levelsBySkill: levelsBySkill, held: held) {
        try bagAdjust(db, item: cape, by: 1, at: date, for: user)
    }
}

/// What still lies on the road from the last lost fight, by the rule
/// `SQLiteFightStore.pile` shows it by: a later knock-out takes the pile before
/// it for good, and so does the boss that falls and closes the road it lies on.
private func itemsStillFallen(_ db: Database, at date: Date, for user: UserID) throws -> Set<ItemID> {
    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT item_id, quantity, dropped_at FROM pile_item
            WHERE user_id = :user AND recovered_at IS NULL AND fight_id = (
                SELECT MAX(id) FROM fight WHERE user_id = :user AND outcome = 'knocked_out'
            ) AND (SELECT COALESCE(region_id, :first) FROM fight WHERE id = pile_item.fight_id) = COALESCE((
                SELECT region_id FROM journey_region WHERE user_id = :user ORDER BY region_index DESC LIMIT 1
            ), :first)
            """,
        arguments: ["user": user.rawValue, "first": SQLiteJourneyStore.firstRegionID]
    )
    guard let first = rows.first else { return [] }
    let pauses = SkillDecay.effectiveIntervals(try rawPauseIntervals(in: db, for: user), rules: .default, now: date)
    return Set(PileRot.remaining(
        dropped: rows.map { ItemStack(itemID: ItemID(rawValue: $0["item_id"]), quantity: $0["quantity"]) },
        droppedAt: Date(timeIntervalSince1970: first["dropped_at"]), now: date, pauses: pauses
    ).map(\.itemID))
}
