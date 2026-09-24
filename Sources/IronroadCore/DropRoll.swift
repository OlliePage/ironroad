import Foundation

/// RuneScape-style: every entry rolls independently at its rate, coins
/// first. No pity, no smoothing — spec invariant 31.
///
/// Coins are retired (Ollie, 24 Sep: "just remove coins from the game now
/// ... we use kinetics here"). The coin draw stays — it is drawn and
/// discarded rather than deleted outright — because a fight's drops are
/// computed live from `SpeciesRegistry` at open, preview and submit time
/// (never frozen into the stored `FightInput`, unlike `CombatRules`).
/// Deleting the draw would shift every stream position after it, so any
/// fight already open when this shipped would reroll its remaining entries
/// differently at submit than the client played, and be rejected as
/// `replay_mismatch`. Keeping the draw's position, only dropping its
/// result, keeps every other entry's roll identical either side of the
/// change — see `DropRollTests`/`FightEngineTests.dropRoll`.
public enum DropRoll {
    public static func roll(table: DropTable, stream: inout SeededStream) -> [ItemStack] {
        var drops: [ItemStack] = []
        if table.coinsMaximum > 0 {
            _ = stream.draw(table.coinsMinimum, table.coinsMaximum)
        }
        for entry in table.entries where stream.passes(perMille: entry.perMille) {
            let quantity = stream.draw(entry.minimum, entry.maximum)
            drops.append(ItemStack(itemID: entry.itemID, quantity: quantity))
        }
        return drops
    }
}
