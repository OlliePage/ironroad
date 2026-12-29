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

    private static let droppedAt = Date(timeIntervalSince1970: 1_788_270_000)
    private static let day: TimeInterval = 86_400
    private static let interval = TimeInterval(CombatRules.default.pileRotIntervalDays) * day

    @Test("The pile sheds one unit per interval, the dearest first")
    func rot() {
        let dropped = [ItemStack(itemID: "coins", quantity: 2), ItemStack(itemID: "stew", quantity: 1)]
        func left(after elapsed: TimeInterval) -> [ItemStack] {
            PileRot.remaining(dropped: dropped, droppedAt: Self.droppedAt, now: Self.droppedAt.addingTimeInterval(elapsed))
        }
        #expect(left(after: 0) == dropped)
        #expect(left(after: Self.interval - 1) == dropped)
        #expect(left(after: Self.interval) == [ItemStack(itemID: "coins", quantity: 2)])
        #expect(left(after: Self.interval * 2) == [ItemStack(itemID: "coins", quantity: 1)])
        #expect(left(after: Self.interval * 3) == [])
        #expect(left(after: -Self.day) == dropped)
        #expect(PileRot.nextToGo(from: dropped) == "stew")
        #expect(PileRot.nextToGo(from: []) == nil)

        // The moment the player is told is the moment the next unit goes.
        for elapsed in [-Self.day, 0, Self.interval - 1, Self.interval, Self.interval * 1.5] {
            let now = Self.droppedAt.addingTimeInterval(elapsed)
            let next = PileRot.nextLoss(droppedAt: Self.droppedAt, now: now).timeIntervalSince(Self.droppedAt)
            func units(_ stacks: [ItemStack]) -> Int { stacks.map(\.quantity).reduce(0, +) }
            #expect(units(left(after: next - 1)) == units(left(after: elapsed)))
            #expect(units(left(after: next)) == units(left(after: elapsed)) - 1)
        }
    }

    @Test("Days the pause holds do not rot the pile, and it goes on from there when the pause ends")
    func pausedRot() {
        let dropped = [ItemStack(itemID: "coins", quantity: 2), ItemStack(itemID: "stew", quantity: 1)]
        let begun = Self.droppedAt.addingTimeInterval(Self.day), ended = begun.addingTimeInterval(Self.interval * 2)
        let pauses = [
            SkillDecay.PauseInterval(start: Self.droppedAt.addingTimeInterval(-Self.interval), end: Self.droppedAt),
            SkillDecay.PauseInterval(start: begun, end: ended)
        ]
        func left(at now: Date) -> [ItemStack] {
            PileRot.remaining(dropped: dropped, droppedAt: Self.droppedAt, now: now, pauses: pauses)
        }
        let halfway = begun.addingTimeInterval(Self.interval)
        #expect(left(at: halfway) == dropped)
        #expect(PileRot.nextLoss(droppedAt: Self.droppedAt, now: halfway, pauses: pauses)
            == halfway.addingTimeInterval(Self.interval - Self.day), "one day had gone before the pause")

        let next = PileRot.nextLoss(droppedAt: Self.droppedAt, now: ended, pauses: pauses)
        #expect(next == ended.addingTimeInterval(Self.interval - Self.day))
        #expect(left(at: next.addingTimeInterval(-1)) == dropped)
        #expect(left(at: next) == [ItemStack(itemID: "coins", quantity: 2)])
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
