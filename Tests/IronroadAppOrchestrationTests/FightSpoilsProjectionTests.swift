import IronroadCore
import Testing
@testable import IronroadAppOrchestration

struct FightSpoilsProjectionTests {
    /// Coins are retired (Ollie, 24 Sep): `DropRoll` still rolls and logs a
    /// coins stack on the phone's own copy of a win (fingerprint
    /// compatibility — see `DropRoll.swift`), so the SPOILS screen must
    /// filter it out itself rather than trusting the raw log.
    @Test func coinsAreNeverShownAsASpoilEvenWhenTheLogNamesThem() {
        let drops: [ItemStack] = [
            .init(itemID: ItemCatalog.coins, quantity: 6),
            .init(itemID: "bread", quantity: 2)
        ]
        let visible = FightSpoilsProjection.visible(drops)
        #expect(visible == [ItemStack(itemID: "bread", quantity: 2)])
        #expect(!visible.contains { $0.itemID == ItemCatalog.coins })
    }

    @Test func nonCoinDropsAreUnaffectedAndKeepTheirOrder() {
        let drops: [ItemStack] = [
            .init(itemID: "bread", quantity: 2),
            .init(itemID: "stew", quantity: 1)
        ]
        #expect(FightSpoilsProjection.visible(drops) == drops)
        #expect(FightSpoilsProjection.visible([]).isEmpty)
    }
}
