import Foundation

/// RuneScape-style: every entry rolls independently at its rate, coins
/// first. No pity, no smoothing — spec invariant 31.
///
/// Coins are retired (Ollie, 24 Sep: "just remove coins from the game now
/// ... we use kinetics here"), but this roll — and the `FightLog` it feeds —
/// is deliberately left unchanged. `FightLog.fingerprint()` hashes the whole
/// log, drops included, and the phone computes its own fingerprint with its
/// own compiled copy of this function (`FightSession.swift`) before ever
/// talking to the server; changing what a win rolls would change the
/// fingerprint for every already-installed client, and every one of its
/// in-flight or already-played fights would fail the server's replay with
/// `422 replay_mismatch`. So coins keep rolling here exactly as before —
/// see `FightEngineTests.golden` and `.dropRoll`, which pin the unchanged
/// fingerprint and output. What retires them is that nothing past this
/// roll acts on the result: `SQLiteFightStore.submit` never credits a coins
/// stack to the bag, never records one in `fight_drop`, and never shows one
/// in a submission's response.
public enum DropRoll {
    public static func roll(table: DropTable, stream: inout SeededStream) -> [ItemStack] {
        var drops: [ItemStack] = []
        if table.coinsMaximum > 0 {
            let coins = stream.draw(table.coinsMinimum, table.coinsMaximum)
            if coins > 0 {
                drops.append(ItemStack(itemID: ItemCatalog.coins, quantity: coins))
            }
        }
        for entry in table.entries where stream.passes(perMille: entry.perMille) {
            let quantity = stream.draw(entry.minimum, entry.maximum)
            drops.append(ItemStack(itemID: entry.itemID, quantity: quantity))
        }
        return drops
    }
}
