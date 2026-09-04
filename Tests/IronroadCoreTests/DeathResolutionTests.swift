import Foundation
import Testing

@testable import IronroadCore

@Suite("Death resolution")
struct DeathResolutionTests {

    static let bag: [ItemStack] = [
        ItemStack(itemID: "coins", quantity: 500),
        ItemStack(itemID: "iron_maul", quantity: 1),
        ItemStack(itemID: "stew", quantity: 3),
        ItemStack(itemID: "chain_hauberk", quantity: 1)
    ]

    @Test("Three most valuable units are kept, the rest drop, in bag order")
    func keepsThree() {
        let resolution = DeathResolver.resolve(bag: Self.bag, protectItem: false)
        #expect(resolution.kept == [
            ItemStack(itemID: "iron_maul", quantity: 1),
            ItemStack(itemID: "stew", quantity: 1),
            ItemStack(itemID: "chain_hauberk", quantity: 1)
        ])
        #expect(resolution.dropped == [
            ItemStack(itemID: "coins", quantity: 500),
            ItemStack(itemID: "stew", quantity: 2)
        ])
    }

    @Test("Protect Item keeps a fourth")
    func protectItem() {
        let resolution = DeathResolver.resolve(bag: Self.bag, protectItem: true)
        #expect(resolution.kept.first { $0.itemID == "stew" }?.quantity == 2)
    }

    @Test("A purse of coins is coins, one unit each")
    func coinsAreUnits() {
        let resolution = DeathResolver.resolve(
            bag: [ItemStack(itemID: "coins", quantity: 500), ItemStack(itemID: "bread", quantity: 1)],
            protectItem: false
        )
        #expect(resolution.kept == [
            ItemStack(itemID: "coins", quantity: 2),
            ItemStack(itemID: "bread", quantity: 1)
        ])
        #expect(resolution.dropped == [ItemStack(itemID: "coins", quantity: 498)])
    }

    @Test("An empty bag resolves to nothing")
    func empty() {
        let resolution = DeathResolver.resolve(bag: [], protectItem: true)
        #expect(resolution.kept.isEmpty && resolution.dropped.isEmpty)
    }

    @Test("The pile sheds one unit per interval, lowest value first")
    func rot() {
        let dropped = [ItemStack(itemID: "coins", quantity: 2), ItemStack(itemID: "stew", quantity: 1)]
        let droppedAt = Date(timeIntervalSince1970: 1_788_270_000)
        let day: TimeInterval = 86_400
        let interval = TimeInterval(CombatRules.default.pileRotIntervalDays) * day
        #expect(PileRot.remaining(dropped: dropped, droppedAt: droppedAt, now: droppedAt) == dropped)
        #expect(PileRot.remaining(dropped: dropped, droppedAt: droppedAt, now: droppedAt.addingTimeInterval(interval - 1)) == dropped)
        #expect(PileRot.remaining(dropped: dropped, droppedAt: droppedAt, now: droppedAt.addingTimeInterval(interval))
            == [ItemStack(itemID: "coins", quantity: 1), ItemStack(itemID: "stew", quantity: 1)])
        #expect(PileRot.remaining(dropped: dropped, droppedAt: droppedAt, now: droppedAt.addingTimeInterval(interval * 3))
            == [])
        #expect(PileRot.remaining(dropped: dropped, droppedAt: droppedAt, now: droppedAt.addingTimeInterval(-day)) == dropped)
    }

    @Test("Two stacks of one item share that item's budget")
    func duplicateStacksShareTheBudget() {
        let bag = [ItemStack(itemID: "stew", quantity: 3), ItemStack(itemID: "stew", quantity: 3)]
        let resolution = DeathResolver.resolve(bag: bag, protectItem: false)
        #expect(resolution.kept == [ItemStack(itemID: "stew", quantity: 3)])
        #expect(resolution.dropped == [ItemStack(itemID: "stew", quantity: 3)])

        let droppedAt = Date(timeIntervalSince1970: 1_788_270_000)
        let interval = TimeInterval(CombatRules.default.pileRotIntervalDays) * 86_400
        let remaining = PileRot.remaining(
            dropped: [ItemStack(itemID: "coins", quantity: 2), ItemStack(itemID: "coins", quantity: 2)],
            droppedAt: droppedAt, now: droppedAt.addingTimeInterval(interval * 3)
        )
        #expect(remaining == [ItemStack(itemID: "coins", quantity: 1)])
    }
}
