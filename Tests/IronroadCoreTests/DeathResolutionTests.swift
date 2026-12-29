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

    @Test("What is always kept never drops, and takes none of the three places")
    func alwaysKept() {
        let resolution = DeathResolver.resolve(bag: Self.bag, protectItem: false, alwaysKept: ["chain_hauberk"])
        #expect(resolution.kept == [
            ItemStack(itemID: "iron_maul", quantity: 1),
            ItemStack(itemID: "stew", quantity: 2),
            ItemStack(itemID: "chain_hauberk", quantity: 1)
        ])
        #expect(resolution.dropped == [
            ItemStack(itemID: "coins", quantity: 500),
            ItemStack(itemID: "stew", quantity: 1)
        ])
        let spares = DeathResolver.resolve(bag: [ItemStack(itemID: "iron_maul", quantity: 9)], protectItem: false,
                                           alwaysKept: ["iron_maul"])
        #expect(spares.kept == [ItemStack(itemID: "iron_maul", quantity: 9)] && spares.dropped.isEmpty)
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

        // The moment the player is told is the moment the next unit goes.
        for elapsed in [-day, 0, interval - 1, interval, interval * 1.5] {
            let now = droppedAt.addingTimeInterval(elapsed)
            let next = PileRot.nextLoss(droppedAt: droppedAt, now: now)
            func units(_ at: Date) -> Int {
                PileRot.remaining(dropped: dropped, droppedAt: droppedAt, now: at).map(\.quantity).reduce(0, +)
            }
            #expect(units(next.addingTimeInterval(-1)) == units(now))
            #expect(units(next) == units(now) - 1)
        }
    }

    @Test("A lamp (sellPrice 0) is the bag's least valuable unit and drops before anything with a price")
    func lampFollowsTheBagsOwnRule() {
        // Decision 6 of `it-drop-table`: nothing new to build for death, only
        // to pin — a lamp, potion or fragment is ordinary bag content, valued
        // at its `sellPrice` exactly like any other item.
        #expect(ItemCatalog.item("lamp_lesser")?.sellPrice == 0)

        let bag = [
            ItemStack(itemID: "iron_maul", quantity: 1),
            ItemStack(itemID: "stew", quantity: 3),
            ItemStack(itemID: "lamp_lesser", quantity: 1)
        ]
        let resolution = DeathResolver.resolve(bag: bag, protectItem: false)
        #expect(resolution.kept.first { $0.itemID == "lamp_lesser" } == nil)
        #expect(resolution.dropped.contains(ItemStack(itemID: "lamp_lesser", quantity: 1)))

        // Protect Item's extra slot is filled by the next most valuable
        // stack, not the lamp: the higher-value units already exhaust it.
        let protected = DeathResolver.resolve(bag: bag, protectItem: true)
        #expect(protected.kept.first { $0.itemID == "lamp_lesser" } == nil)
        #expect(protected.dropped.contains(ItemStack(itemID: "lamp_lesser", quantity: 1)))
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
