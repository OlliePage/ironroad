import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// The fourth beat of a workout result (`nt-reward-reveal`): a sealed casket
/// the player opens, once, through the same idempotent route as the log row.
struct SealedRewardRevealTests {
    private let lamp = SessionDropItemPayload(itemID: "lamp_lesser", quantity: 1)

    @Test func onlyASealedRewardHasABeat() {
        #expect(SealedRewardReveal(reward: nil) == nil)
        let loot = SealedRewardReveal(reward: .sealed(dropID: "w1"))
        #expect(loot?.dropID == "w1")
        #expect(loot?.casket == .loot)
        #expect(loot?.state == .sealed)
        #expect(SealedRewardReveal(reward: .sealed(dropID: "w1", clueCasket: true))?.casket == .clue)
    }

    @Test func oneOpenRequestAtATimeAndARetryAfterFailure() throws {
        var reveal = try #require(SealedRewardReveal(reward: .sealed(dropID: "w1")))
        let first = reveal.beginOpening()
        #expect(first)
        #expect(reveal.state == .opening)
        let whileInFlight = reveal.beginOpening()
        #expect(!whileInFlight)
        reveal.fail(message: "Couldn't open this drop. Please try again.")
        #expect(reveal.state == .failed("Couldn't open this drop. Please try again."))
        let retry = reveal.beginOpening()
        #expect(retry)
        reveal.finish(.init(workoutID: "w1", items: [lamp], opened: true, duplicate: false))
        let afterOpening = reveal.beginOpening()
        #expect(!afterOpening)
    }

    @Test func aResponseForAnotherWorkoutIsNeverShownAsThisOne() throws {
        var reveal = try #require(SealedRewardReveal(reward: .sealed(dropID: "w1")))
        _ = reveal.beginOpening()
        reveal.finish(.init(workoutID: "w2", items: [lamp], opened: true, duplicate: false))
        #expect(reveal.state == .failed(SealedRewardRevealCopy.unreadable))

        var notOpened = try #require(SealedRewardReveal(reward: .sealed(dropID: "w1")))
        _ = notOpened.beginOpening()
        notOpened.finish(.init(workoutID: "w1", items: [lamp], opened: false, duplicate: false))
        #expect(notOpened.state == .failed(SealedRewardRevealCopy.unreadable))
    }

    @Test func aLateAnswerAfterNoRequestChangesNothing() throws {
        var reveal = try #require(SealedRewardReveal(reward: .sealed(dropID: "w1")))
        reveal.finish(.init(workoutID: "w1", items: [lamp], opened: true, duplicate: false))
        #expect(reveal.state == .sealed)
    }

    /// A result only ever says "sealed". What became of its box is in the Log's listing.
    @Test func aBoxOpenedSomewhereElseIsOpenOnItsResultToo() throws {
        func listing(_ state: SessionDropBundleState, _ dropID: String = "w1") throws -> WorkoutLogDrops {
            try WorkoutLogDrops(SessionDropsPayload(bundles: [
                .init(workoutID: dropID, occurredAt: Date(timeIntervalSince1970: 100), state: state, items: state == .pending ? [] : [lamp])
            ], fragmentSets: []))
        }
        let clue = try #require(SealedRewardReveal(reward: .sealed(dropID: "w1", clueCasket: true)))
        let opened = clue.asListed(in: try listing(.opened))
        #expect(opened.state == .opened(.init(workoutID: "w1", items: [ItemStack(itemID: "lamp_lesser", quantity: 1)], alreadyOpened: true)))
        #expect(opened.casket == .clue)
        #expect(RewardScreenFlow.resultAction(for: opened) == .storedAction)
        for elsewhere in [WorkoutLogDrops.none, try listing(.unopened), try listing(.pending), try listing(.opened, "w2")] {
            #expect(clue.asListed(in: elsewhere) == clue)
        }

        var failed = clue
        _ = failed.beginOpening()
        let whileOpening = failed.asListed(in: try listing(.opened))
        #expect(whileOpening == failed, "This page is opening it, and shows that itself")
        failed.fail(message: "Couldn't open this drop. Please try again.")
        #expect(failed.asListed(in: .none) == failed)
        #expect(failed.asListed(in: try listing(.opened)) == opened)
    }

    @Test func theResultLineSaysWhetherTheBagGainedAnything() throws {
        var fresh = try #require(SealedRewardReveal(reward: .sealed(dropID: "w1")))
        _ = fresh.beginOpening()
        fresh.finish(.init(workoutID: "w1", items: [lamp], opened: true, duplicate: false))
        let opened = OpenedWorkoutDrop(workoutID: "w1", items: [ItemStack(itemID: "lamp_lesser", quantity: 1)],
                                       alreadyOpened: false)
        #expect(fresh.state == .opened(opened))
        #expect(SealedRewardRevealCopy.result(for: opened) == "Added to your inventory.")

        var repeated = try #require(SealedRewardReveal(reward: .sealed(dropID: "w1")))
        _ = repeated.beginOpening()
        repeated.finish(.init(workoutID: "w1", items: [lamp], opened: true, duplicate: true))
        guard case .opened(let again) = repeated.state else {
            Issue.record("A repeat open is still an opened drop"); return
        }
        #expect(again.alreadyOpened)
        #expect(SealedRewardRevealCopy.result(for: again) == "Already opened. These items are in your inventory.")

        let empty = OpenedWorkoutDrop(workoutID: "w1", items: [], alreadyOpened: false)
        #expect(SealedRewardRevealCopy.result(for: empty) == "Nothing inside.")
    }

    @Test func theResultLineSaysWhatAFoundOutfitPieceDoes() {
        let line = "Ironbound Headguard: +20% XP from every lift. Requires any lifting skill at level 20 to equip."
        let items = [ItemStack(itemID: "lamp_lesser", quantity: 1), ItemStack(itemID: "ironbound_headguard", quantity: 1)]
        #expect(SealedRewardRevealCopy.result(for: .init(workoutID: "w1", items: items, alreadyOpened: false))
            == "Added to your inventory.\n" + line)
        #expect(SealedRewardRevealCopy.result(for: .init(workoutID: "w1", items: items, alreadyOpened: true))
            == "Already opened. These items are in your inventory.\n" + line)
        #expect(SealedRewardRevealCopy.all.contains(line), "The speech rule has to read it too")
    }

    @Test func theRevealCopyIsRegisteredAndPassesTheSpeechRule() {
        SealedRewardRevealCopy.registerDisplayStrings()
        let entries = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "sealedRewardReveal" }.map(\.text)
        for expected in ["LOOT BOX", "CLUE CASKET", "Open loot", "Open casket", "Tap to open.", "NEW", "Open the next one",
                         "View inventory", SealedRewardRevealCopy.unreadable] {
            #expect(entries.contains(expected), "\(expected) is not registered")
        }
        for text in entries {
            #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)")
        }
    }

    @Test func theButtonThatLeadsToABoxNamesItAsItsNotificationDid() {
        for (clue, title, name) in [(false, "Open loot", "Loot box"), (true, "Open casket", "Clue casket")] {
            let casket = SealedRewardReveal(reward: .sealed(dropID: "w1", clueCasket: clue))?.casket
            #expect(casket.map(SealedRewardRevealCopy.openTitle) == title)
            #expect(casket.map(SealedRewardRevealCopy.name) == name)
        }
    }

    @Test func theResultLeadsToTheRewardScreenUntilTheDropIsOpen() throws {
        #expect(RewardScreenFlow.resultAction(for: nil) == .storedAction)
        var reveal = try #require(SealedRewardReveal(reward: .sealed(dropID: "w1")))
        #expect(RewardScreenFlow.resultAction(for: reveal) == .continueToReward)
        #expect(!RewardScreenFlow.offersDone(reveal))
        _ = reveal.beginOpening()
        #expect(RewardScreenFlow.resultAction(for: reveal) == .continueToReward)
        reveal.fail(message: "again")
        #expect(RewardScreenFlow.resultAction(for: reveal) == .continueToReward)
        #expect(!RewardScreenFlow.offersDone(reveal))
        _ = reveal.beginOpening()
        reveal.finish(.init(workoutID: "w1", items: [lamp], opened: true, duplicate: false))
        #expect(RewardScreenFlow.resultAction(for: reveal) == .storedAction)
        #expect(RewardScreenFlow.offersDone(reveal))
    }
}
