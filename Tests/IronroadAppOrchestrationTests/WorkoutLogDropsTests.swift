import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

struct WorkoutLogDropsTests {
    private let at = Date(timeIntervalSince1970: 1_800_000_000)

    private func bundle(_ workoutID: String, _ state: SessionDropBundleState,
                        _ items: [SessionDropItemPayload] = [.init(itemID: "lamp_lesser", quantity: 1)], inside parent: String? = nil)
        -> SessionDropBundlePayload {
        .init(workoutID: workoutID, parentWorkoutID: parent, occurredAt: at, state: state, items: state == .pending ? [] : items)
    }

    @Test func onlyUnopenedBundlesReachTheirOwnRow() throws {
        let drops = try WorkoutLogDrops(SessionDropsPayload(bundles: [
            bundle("w-unopened", .unopened, [.init(itemID: "fragment_iron_frame", quantity: 1),
                                             .init(itemID: "lamp_lesser", quantity: 2)]),
            bundle("w-pending", .pending),
            bundle("w-opened", .opened)
        ], fragmentSets: []))
        #expect(drops.unopened(for: "w-unopened")?.items.map(\.itemID) == ["fragment_iron_frame", "lamp_lesser"])
        #expect(drops.unopened(for: "w-pending") == nil)
        #expect(drops.unopened(for: "w-opened") == nil)
        // A row older than the server's listing limit has no bundle at all.
        #expect(drops.unopened(for: "w-not-listed") == nil)
        #expect(WorkoutLogDrops.none.unopened(for: "w-unopened") == nil)
    }

    @Test func malformedListingsAreRejectedRatherThanGuessed() {
        let malformed: [SessionDropsPayload] = [
            .init(bundles: [bundle("w1", .unopened), bundle("w1", .opened)], fragmentSets: []),
            .init(bundles: [bundle("w1", .unopened, [])], fragmentSets: []),
            .init(bundles: [bundle("w1", .unopened, [.init(itemID: "lamp_lesser", quantity: 0)])], fragmentSets: []),
            .init(bundles: [bundle("w1", .opened, [.init(itemID: "lamp_lesser", quantity: -1)])], fragmentSets: []),
            .init(bundles: [bundle("w1", .unopened, [.init(itemID: "", quantity: 1)])], fragmentSets: []),
            .init(bundles: [bundle("", .unopened)], fragmentSets: [])
        ]
        for payload in malformed {
            #expect(throws: WorkoutLogDrops.InvalidPayload.self) { try WorkoutLogDrops(payload) }
        }
    }

    @Test func openingRemovesOnlyThatWorkoutsDrop() throws {
        var drops = try WorkoutLogDrops(SessionDropsPayload(
            bundles: [bundle("w1", .unopened), bundle("w2", .unopened)], fragmentSets: []))
        drops.markOpened("w1")
        #expect(drops.unopened(for: "w1") == nil)
        #expect(drops.unopened(for: "w2") != nil)
    }

    /// An activity kept inside a Hevy workout has no row of its own, so its
    /// chest is offered on the workout's, and still opened by its own id.
    @Test func anActivitysChestIsOfferedOnTheWorkoutThatHoldsIt() throws {
        let run = bundle("activity-hevy-w-4", .unopened, [.init(itemID: "fragment_iron_frame", quantity: 1)], inside: "w")
        var drops = try WorkoutLogDrops(SessionDropsPayload(bundles: [run, bundle("w", .unopened), bundle("x", .opened)], fragmentSets: []))
        #expect(drops.unopened(for: "x") == nil)

        // The workout's own first, then what it holds, one at a time.
        #expect(drops.unopened(for: "w")?.workoutID == "w")
        drops.markOpened("w")
        let waiting = try #require(drops.unopened(for: "w"))
        #expect(waiting == run)
        let chest = try #require(drops.reveal(for: waiting.workoutID))
        #expect(chest.dropID == "activity-hevy-w-4", "The server opens a chest by its own id.")
        #expect(chest.state == .sealed)
        #expect(drops.row(of: chest.dropID) == "w")

        // A chest on screen while it was opened somewhere else shows what it
        // held, not the next one waiting on the same row.
        #expect(!drops.isUnopened("w") && drops.isUnopened("activity-hevy-w-4"))
        #expect(drops.reveal(for: "w")?.state == .opened(.init(
            workoutID: "w", items: [.init(itemID: "lamp_lesser", quantity: 1)], alreadyOpened: true)))

        drops.markOpened("activity-hevy-w-4")
        #expect(drops.unopened(for: "w") == nil)
        #expect(drops.reveal(for: "activity-hevy-w-4")?.state == .opened(.init(
            workoutID: "activity-hevy-w-4", items: [.init(itemID: "fragment_iron_frame", quantity: 1)], alreadyOpened: true)))
    }

    @Test func aRowsDropArrivesSealedOrAlreadyOpen() throws {
        let inside: [SessionDropItemPayload] = [.init(itemID: "fragment_iron_frame", quantity: 1),
                                                .init(itemID: "lamp_lesser", quantity: 2)]
        var drops = try WorkoutLogDrops(SessionDropsPayload(bundles: [
            bundle("w-unopened", .unopened, inside), bundle("w-opened", .opened, inside), bundle("w-pending", .pending)
        ], fragmentSets: []))
        let sealed = try #require(drops.reveal(for: "w-unopened"), "An unopened drop has a chest to show.")
        #expect(sealed.dropID == "w-unopened")
        #expect(sealed.casket == .loot)
        #expect(sealed.state == .sealed, "The chest must not know what is inside before it is opened.")

        let items: [ItemStack] = [.init(itemID: "fragment_iron_frame", quantity: 1), .init(itemID: "lamp_lesser", quantity: 2)]
        let earlier = try #require(drops.reveal(for: "w-opened"), "A drop opened before still has a chest to show.")
        #expect(earlier.state == .opened(.init(workoutID: "w-opened", items: items, alreadyOpened: true)))
        #expect(OpenedDropCelebration.event(for: earlier) == nil)

        drops.markOpened("w-unopened")
        let since = try #require(drops.reveal(for: "w-unopened"))
        #expect(since.state == .opened(.init(workoutID: "w-unopened", items: items, alreadyOpened: true)))
        #expect(drops.unopened(for: "w-unopened") == nil)

        #expect(drops.reveal(for: "w-pending") == nil)
        #expect(drops.reveal(for: "w-not-listed") == nil)
    }

    @Test func anOpenResponseMustAnswerTheWorkoutThatWasTapped() throws {
        let response = OpenDropsResponse(workoutID: "w1", items: [
            .init(itemID: "lamp_lesser", quantity: 1), .init(itemID: "preservation_potion", quantity: 1)
        ], opened: true, duplicate: false)
        let opened = try WorkoutLogDrops.opened(response, requestedWorkoutID: "w1")
        #expect(opened.id == "w1")
        #expect(opened.items == [.init(itemID: "lamp_lesser", quantity: 1),
                                 .init(itemID: "preservation_potion", quantity: 1)])
        #expect(opened.alreadyOpened == false)
        let repeatOpen = OpenDropsResponse(workoutID: "w1", items: response.items, opened: true, duplicate: true)
        #expect(try WorkoutLogDrops.opened(repeatOpen, requestedWorkoutID: "w1").alreadyOpened)

        for bad in [
            OpenDropsResponse(workoutID: "w2", items: response.items, opened: true, duplicate: false),
            OpenDropsResponse(workoutID: "w1", items: response.items, opened: false, duplicate: false),
            OpenDropsResponse(workoutID: "w1", items: [.init(itemID: "lamp_lesser", quantity: 0)],
                              opened: true, duplicate: false)
        ] {
            #expect(throws: WorkoutLogDrops.InvalidPayload.self) {
                try WorkoutLogDrops.opened(bad, requestedWorkoutID: "w1")
            }
        }
    }

    @Test func onlyTheServersOwnAnswerNamesAFirstFind() {
        func finds(_ newItemIDs: [String]?, duplicate: Bool = false, asking dropID: String = "w1") -> Set<String> {
            WorkoutLogDrops.firstFinds(in: OpenDropsResponse(workoutID: "w1", items: [
                .init(itemID: "lamp_lesser", quantity: 2), .init(itemID: "leather_hood", quantity: 1)
            ], opened: true, duplicate: duplicate, newItemIDs: newItemIDs), requestedWorkoutID: dropID)
        }
        #expect(finds(["leather_hood"]) == ["leather_hood"])
        // An older server names none, and a repeat found nothing.
        #expect(finds(nil).isEmpty)
        #expect(finds(["leather_hood"], duplicate: true).isEmpty)
        // An answer that is not this drop's, or does not add up.
        #expect(finds(["leather_hood"], asking: "w2").isEmpty)
        #expect(finds(["crown"]).isEmpty)
        #expect(finds(["leather_hood", "leather_hood"]).isEmpty)
    }
}
