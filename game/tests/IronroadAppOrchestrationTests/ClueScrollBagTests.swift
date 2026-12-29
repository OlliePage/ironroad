import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

struct ClueScrollBagTests {
    private static let issued = Date(timeIntervalSince1970: 1_800_000_000)

    private static func scroll(_ id: String, progress: Int = 2, target: Int = 5,
                               completedIn workoutID: String? = nil) -> ClueScrollPayload {
        ClueScrollPayload(
            id: id, template: "sets_above_intensity", conditionText: "Three sets above 85% on any horizontal push",
            skill: "chest", target: target, progress: progress, issuedAt: issued,
            completedAt: workoutID == nil ? nil : issued.addingTimeInterval(86_400),
            completedWorkoutID: workoutID, reward: [.init(itemID: "fragment_iron_frame", quantity: 1)]
        )
    }

    private static func bundle(_ workoutID: String, _ state: SessionDropBundleState) -> SessionDropBundlePayload {
        .init(workoutID: workoutID, occurredAt: issued, state: state,
              items: state == .pending ? [] : [.init(itemID: "fragment_iron_frame", quantity: 1)])
    }

    private static func bag(active: [ClueScrollPayload] = [], completed: [ClueScrollPayload] = [],
                            bundles: [SessionDropBundlePayload] = []) throws -> ClueScrollBag {
        try ClueScrollBag(quests: QuestsPayload(active: active, completed: completed),
                          drops: SessionDropsPayload(bundles: bundles, fragmentSets: []))
    }

    @Test func anActiveScrollIsExactlyOneBagEntry() throws {
        let bag = try Self.bag(active: [Self.scroll("7")])
        #expect(bag.entries.map(\.id) == ["clue:7"])
        #expect(bag.entries.first?.kind == .scroll)
        #expect(bag.isAuthoritative)
        #expect(ClueScrollBag.isClueID("clue:7") && !ClueScrollBag.isClueID("bag:lamp_lesser"))
    }

    @Test func aCompletedScrollIsACasketUnderTheSameIDUntilItsBundleIsOpened() throws {
        let done = Self.scroll("7", progress: 5, completedIn: "w-done")
        for state in [SessionDropBundleState.unopened, .pending] {
            let bag = try Self.bag(completed: [done], bundles: [Self.bundle("w-done", state)])
            #expect(bag.entries.map(\.id) == ["clue:7"])
            #expect(bag.entries.first?.kind == .casket(workoutID: "w-done"))
        }
        #expect(try Self.bag(completed: [done], bundles: [Self.bundle("w-done", .opened)]).entries.isEmpty)
        // Older than the server's drop listing, or never rolled: nothing to open.
        #expect(try Self.bag(completed: [done], bundles: [Self.bundle("w-other", .unopened)]).entries.isEmpty)
    }

    @Test func malformedReadsAreRejectedRatherThanGuessed() {
        let reads: [(QuestsPayload, [SessionDropBundlePayload])] = [
            (.init(active: [Self.scroll("7")], completed: [Self.scroll("7", progress: 5, completedIn: "w1")]), []),
            (.init(active: [Self.scroll("7", completedIn: "w1")], completed: []), []),
            (.init(active: [], completed: [Self.scroll("7")]), []),
            (.init(active: [], completed: [ClueScrollPayload(
                id: "7", template: "t", conditionText: "c", skill: nil, target: 5, progress: 5,
                issuedAt: Self.issued, completedAt: Self.issued, completedWorkoutID: nil, reward: [])]), []),
            (.init(active: [Self.scroll("7", target: 0)], completed: []), []),
            (.init(active: [Self.scroll("7", progress: -1)], completed: []), []),
            (.init(active: [Self.scroll("")], completed: []), []),
            (.init(active: [], completed: []), [Self.bundle("w1", .unopened), Self.bundle("w1", .opened)])
        ]
        for (quests, bundles) in reads {
            #expect(throws: ClueScrollBag.InvalidPayload.self) {
                try ClueScrollBag(quests: quests, drops: SessionDropsPayload(bundles: bundles, fragmentSets: []))
            }
        }
    }

    @Test func progressIsShownOutOfTheTargetAndNeverPastIt() {
        #expect(ClueScrollBag.progress(of: Self.scroll("7", progress: 2, target: 5)) == .init(count: 2, target: 5))
        #expect(ClueScrollBag.progress(of: Self.scroll("7", progress: 9, target: 5)) == .init(count: 5, target: 5))
        #expect(ClueScrollBag.progress(of: Self.scroll("7", progress: 2, target: 5)).fraction == 0.4)
    }

    /// The whole life of one scroll in the real arrangement the bag uses.
    @Test func theScrollKeepsOneSlotFromIssueToCasketAndFreesItOnceOpened() throws {
        var arrangement = InventoryArrangement()
        let others = [InventoryArrangement.currencyID, "bag:lamp_lesser"]

        let active = try Self.bag(active: [Self.scroll("7")])
        arrangement.reconcile(availableIDs: active.reconcilableIDs(others, placed: arrangement.slots))
        #expect(arrangement.slots.filter { $0 == "clue:7" }.count == 1)
        let moved = arrangement.move("clue:7", to: 10)
        #expect(moved)

        let casket = try Self.bag(completed: [Self.scroll("7", progress: 5, completedIn: "w-done")],
                                  bundles: [Self.bundle("w-done", .unopened)])
        arrangement.reconcile(availableIDs: casket.reconcilableIDs(others, placed: arrangement.slots))
        #expect(arrangement.slots[10] == "clue:7")
        #expect(arrangement.slots.filter { $0 == "clue:7" }.count == 1)
        #expect(arrangement.isValid)

        var opened = casket
        opened.markOpened("clue:7")
        arrangement.reconcile(availableIDs: opened.reconcilableIDs(others, placed: arrangement.slots))
        #expect(arrangement.slots[10] == nil)
        #expect(!arrangement.slots.contains("clue:7"))
        #expect(arrangement.slots.contains("bag:lamp_lesser"))
    }

    @Test func aFailedReadCannotFreeTheScrollsSlot() throws {
        var arrangement = InventoryArrangement()
        let active = try Self.bag(active: [Self.scroll("7")])
        arrangement.reconcile(availableIDs: active.reconcilableIDs(["bag:gone"], placed: arrangement.slots))
        let moved = arrangement.move("clue:7", to: 12)
        #expect(moved)

        for unknown in [ClueScrollBag.unavailable, active.losingAuthority()] {
            var next = arrangement
            next.reconcile(availableIDs: unknown.reconcilableIDs([], placed: next.slots))
            #expect(next.slots[12] == "clue:7")
            #expect(next.slots.filter { $0 == "clue:7" }.count == 1)
            // Only the scroll's absence is withheld; other identities follow their own reads.
            #expect(!next.slots.contains("bag:gone"))
        }
    }

    @Test("A scroll no reading has listed yet may still be held, and a casket opened since the last good reading is not")
    func whatMayStillBeHeld() throws {
        #expect(ClueScrollBag.unavailable.mayHold("clue:7"))
        #expect(!ClueScrollBag.unavailable.mayHold("bag:lamp_lesser"))
        #expect(try !Self.bag(active: [Self.scroll("8")]).mayHold("clue:7"))

        var bag = try Self.bag(completed: [Self.scroll("7", progress: 5, completedIn: "w-done")],
                               bundles: [Self.bundle("w-done", .unopened)]).losingAuthority()
        #expect(!bag.mayHold("clue:7"), "It is listed, so there is nothing to wonder about.")
        bag.markOpened("clue:7")
        #expect(!bag.mayHold("clue:7"))
        #expect(bag.mayHold("clue:9"))
        // Its square is free at once, and stays so when the next reading fails too.
        for bag in [bag, bag.losingAuthority()] {
            #expect(bag.reconcilableIDs(["bag:bread"], placed: ["clue:7", "clue:9"]) == ["bag:bread", "clue:9"])
        }
    }

    @Test func openingRemovesOnlyThatCasket() throws {
        var bag = try Self.bag(
            active: [Self.scroll("8")],
            completed: [Self.scroll("7", progress: 5, completedIn: "w-done")],
            bundles: [Self.bundle("w-done", .unopened)]
        )
        bag.markOpened("clue:8")
        #expect(bag.entry(for: "clue:8")?.kind == .scroll, "An active scroll has nothing to open.")
        bag.markOpened("clue:7")
        #expect(bag.entry(for: "clue:7") == nil)
        #expect(bag.entries.map(\.id) == ["clue:8"])
    }
}
