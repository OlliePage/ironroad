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

    /// The server rolls for armour itself and holds back what the old tables
    /// name, so the phone's own log is right only until it has answered.
    @Test func theServersListIsShownOnceItHasAnswered() {
        let played: [ItemStack] = [.init(itemID: "leather_jerkin", quantity: 1), .init(itemID: "bread", quantity: 2)]
        let credited: [ItemStack] = [.init(itemID: "bread", quantity: 2), .init(itemID: "leather_hood", quantity: 1)]
        let result = FightResultPayload(fightID: 1, outcome: .won(drops: credited), turns: 3, fingerprint: "", kept: [], dropped: [],
                                        bag: .empty)
        #expect(FightSpoilsProjection.visible(played, credited: result) == credited)
        #expect(FightSpoilsProjection.visible(played, credited: nil) == played)
    }
}
