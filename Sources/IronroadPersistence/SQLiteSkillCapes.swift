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

/// What still lies in the piles nobody has gone back for.
private func itemsStillFallen(_ db: Database, at date: Date, for user: UserID) throws -> Set<ItemID> {
    let rows = try Row.fetchAll(
        db,
        sql: "SELECT fight_id, item_id, quantity, dropped_at FROM pile_item WHERE user_id = ? AND recovered_at IS NULL",
        arguments: [user.rawValue]
    )
    var left: Set<ItemID> = []
    for (_, pile) in Dictionary(grouping: rows, by: { $0["fight_id"] as Int64 }) {
        let dropped = pile.map { ItemStack(itemID: ItemID(rawValue: $0["item_id"]), quantity: $0["quantity"]) }
        let droppedAt = Date(timeIntervalSince1970: pile[0]["dropped_at"])
        left.formUnion(PileRot.remaining(dropped: dropped, droppedAt: droppedAt, now: date).map(\.itemID))
    }
    return left
}
