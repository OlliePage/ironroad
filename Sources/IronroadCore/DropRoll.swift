import Foundation

/// RuneScape-style: every entry rolls independently at its rate, coins
/// first. No pity, no smoothing — spec invariant 31.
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
