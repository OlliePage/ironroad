import GRDB

/// Chests for activities already recorded. Each stored its loot rolls when it
/// settled, but until now no replay wrote what they won. This pays them once,
/// from those same rolls: an activity without any (backpay) wins nothing, and
/// a deleted one stays gone. A chest already opened, for a clue reward, is left
/// as it is, because everything in a chest is opened together.
///
/// Literal on purpose, the odds included: a migration must never follow later
/// tables. They are `SessionDropTable.original`'s, the only table any activity
/// here was rolled on because v84 ships in the same deploy, and
/// `GearDropTable`'s on 22 December 2026.
func migrateActivityChests(in db: Database) throws {
    let fragments = ["fragment_iron_frame", "fragment_ash_icons", "fragment_moor_palette"]
    let entries: [(item: String?, bestChance: Double, baseXPPerChance: Double)] = [
        (nil, 0.50, 2_500), ("preservation_potion", 0.10, 12_500), ("bonus_xp_potion", 0.10, 12_500),
        ("lamp_lesser", 0.20, 6_250), ("lamp_standard", 0.08, 15_625), ("lamp_greater", 0.03, 41_667),
        ("lamp_radiant", 0.005, 250_000)
    ]
    let activities = try Row.fetchAll(db, sql: """
        SELECT settlement.user_id, settlement.activity_id, settlement.loot_base_xp, activity.occurred_at
        FROM activity_settlement settlement
        JOIN activity ON activity.user_id = settlement.user_id AND activity.activity_id = settlement.activity_id
        JOIN workout_log entry ON entry.user_id = settlement.user_id AND entry.workout_id = settlement.activity_id
        WHERE entry.deleted_at IS NULL AND NOT EXISTS (
            SELECT 1 FROM session_drop opened WHERE opened.user_id = settlement.user_id
              AND opened.workout_id = settlement.activity_id AND opened.opened_at IS NOT NULL)
        ORDER BY activity.occurred_at, settlement.user_id, settlement.activity_id
        """)
    for activity in activities {
        let user: String = activity["user_id"], id: String = activity["activity_id"]
        let base: Double = activity["loot_base_xp"], occurredAt: Double = activity["occurred_at"]
        var wins: [(item: String, roll: Double, chance: Double)] = []
        // One roll for each entry, one that picks the fragment, one for a clue.
        let rolls = try Double.fetchAll(db, sql: """
            SELECT roll FROM session_drop_roll WHERE user_id = ? AND workout_id = ? ORDER BY entry_index
            """, arguments: [user, id])
        if rolls.count == entries.count + 2 {
            let fragment = fragments[min(fragments.count - 1, Int(rolls[entries.count] * Double(fragments.count)))]
            for (entry, roll) in zip(entries, rolls) {
                let chance = min(entry.bestChance, base / entry.baseXPPerChance)
                if roll < chance { wins.append((entry.item ?? fragment, roll, chance)) }
            }
        }
        for gear in try Row.fetchAll(db, sql: """
            SELECT item_id, roll, one_in FROM gear_drop_roll WHERE user_id = ? AND workout_id = ? ORDER BY item_id
            """, arguments: [user, id]) {
            let chance = min(1, base / 1_250) / (gear["one_in"] as Double)
            if (gear["roll"] as Double) < chance { wins.append((gear["item_id"], gear["roll"], chance)) }
        }
        for win in wins {
            // An unopened clue reward may already have put the same item there.
            try db.execute(sql: """
                INSERT INTO session_drop (user_id, workout_id, item_id, quantity, roll, chance, occurred_at, opened_at)
                VALUES (?, ?, ?, 1, ?, ?, ?, NULL)
                ON CONFLICT (user_id, workout_id, item_id) DO UPDATE SET
                    quantity = quantity + 1, roll = excluded.roll, chance = excluded.chance, occurred_at = excluded.occurred_at
                """, arguments: [user, id, win.item, win.roll, win.chance, occurredAt])
        }
    }
}
