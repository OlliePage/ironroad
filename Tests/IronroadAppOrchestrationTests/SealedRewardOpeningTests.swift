import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

private typealias Casket = SealedRewardReveal.Casket

private let caskets: [Casket] = [.loot, .clue]
private let lamp = OpenedWorkoutDrop(workoutID: "w1", items: [ItemStack(itemID: "lamp_lesser", quantity: 1)],
                                     alreadyOpened: false)
private let refusal = "Couldn't open this drop. Please try again."

private func answer(workoutID: String = "w1", items: [String] = ["lamp_lesser"],
                    duplicate: Bool = false) -> OpenDropsResponse {
    .init(workoutID: workoutID, items: items.map { .init(itemID: $0, quantity: 1) }, opened: true,
          duplicate: duplicate, newItemIDs: duplicate ? [] : items)
}

/// One sequence opens every sealed drop. The workout result, the bag and the
/// Adventure Log all drive `SealedRewardOpening`, so what is pinned here holds
/// on all three screens. Nothing below waits on a clock: what happens "while
/// the server answers" runs inside the request itself.
@MainActor
@Suite("Opening a sealed drop")
struct SealedRewardOpeningTests {
    @Test("A tap opens the chest once and celebrates at the size of what was inside", arguments: caskets)
    func freshOpen(casket: SealedRewardReveal.Casket) async throws {
        let screen = try Screen(casket)
        #expect(screen.chest.reveal.state == .sealed)
        #expect(screen.events.isEmpty, "Showing a sealed chest asks the server for nothing.")

        let opening = try #require(screen.tap(), "The first tap must send the request.")
        #expect(screen.chest.reveal.state == .opening)
        #expect(screen.chest.freshOpenID == nil)
        await opening.value

        #expect(screen.chest.reveal.state == .opened(lamp))
        #expect(screen.chest.freshOpenID == "w1")
        let size: CelebrationSize = casket == .clue ? .medium : .small
        #expect(screen.events == [.request("w1"), .celebrate(size), .opened, .itemLog])
    }

    @Test("A failure says why, stays shut and can be tried again", arguments: caskets)
    func failureThenRetry(casket: SealedRewardReveal.Casket) async throws {
        let screen = try Screen(casket, answers: [.failure(Refused()), .success(answer())])
        let first = try #require(screen.tap(), "The first tap must send the request.")
        await first.value
        #expect(screen.chest.reveal.state == .failed(refusal))
        #expect(screen.chest.freshOpenID == nil)
        #expect(screen.events == [.request("w1"), .itemLog], "Nothing was opened, so nothing leaves the bag.")

        let second = try #require(screen.tap(), "A failed chest must accept another tap.")
        #expect(screen.chest.reveal.state == .opening)
        await second.value
        #expect(screen.chest.reveal.state == .opened(lamp))
        #expect(screen.chest.freshOpenID == "w1")
        #expect(screen.requests == ["w1", "w1"])
    }

    @Test("A second tap sends nothing, before the request leaves, while it is out or after it is answered",
          arguments: caskets)
    func secondTap(casket: SealedRewardReveal.Casket) async throws {
        let screen = try Screen(casket)
        screen.whileAnswering = { $0.tapsAccepted.append($0.tap() != nil) }
        let first = try #require(screen.tap(), "The first tap must send the request.")
        screen.tapsAccepted.append(screen.tap() != nil)
        await first.value
        screen.tapsAccepted.append(screen.tap() != nil)
        #expect(screen.tapsAccepted == [false, false, false])
        #expect(screen.requests == ["w1"])
        #expect(screen.chest.reveal.state == .opened(lamp))
        #expect(screen.chest.freshOpenID == "w1", "A refused tap must not take the celebration away.")
    }

    @Test("A connection changed while the server answers shows nothing and celebrates nothing",
          arguments: caskets, [true, false])
    func connectionChangedWhileAnswering(casket: SealedRewardReveal.Casket, succeeds: Bool) async throws {
        let screen = try Screen(casket, answers: [succeeds ? .success(answer()) : .failure(Refused())])
        screen.whileAnswering = { $0.account = "account-b" }
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        await opening.value
        #expect(screen.chest.reveal.state == .opening,
                "Neither the old account's items nor its error belong on this screen.")
        #expect(screen.chest.freshOpenID == nil)
        #expect(screen.chest.newItemIDs.isEmpty)
        #expect(screen.events == [.request("w1")])
    }

    @Test("A connection changed before the request leaves sends nothing")
    func connectionChangedBeforeSending() async throws {
        let screen = try Screen(.loot)
        let opening = try #require(screen.tap(), "The first tap must start the sequence.")
        screen.account = "account-b"
        await opening.value
        #expect(screen.events.isEmpty)
    }

    @Test("An already opened or empty answer celebrates nothing, and the bag still learns it is open",
          arguments: caskets, [["lamp_lesser"], []])
    func nothingNew(casket: SealedRewardReveal.Casket, items: [String]) async throws {
        let screen = try Screen(casket, answers: [.success(answer(items: items, duplicate: !items.isEmpty))])
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        await opening.value
        guard case .opened(let drop) = screen.chest.reveal.state else {
            Issue.record("The chest must still show as open: \(screen.chest.reveal.state)")
            return
        }
        #expect(drop.alreadyOpened == !items.isEmpty)
        #expect(screen.chest.freshOpenID == nil)
        #expect(screen.events == [.request("w1"), .opened, .itemLog])
    }

    @Test("An answer about another workout opens nothing")
    func answerForAnotherWorkout() async throws {
        let screen = try Screen(.clue, answers: [.success(answer(workoutID: "w2"))])
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        await opening.value
        #expect(screen.chest.reveal.state == .failed(SealedRewardRevealCopy.unreadable))
        #expect(screen.events == [.request("w1"), .itemLog])
    }

    @Test("Whether the player is still looking is asked when the answer arrives, not when they tapped",
          arguments: [true, false])
    func visibilityIsReadAtTheAnswer(visibleAtTheAnswer: Bool) async throws {
        let screen = try Screen(.loot)
        screen.isOnScreen = !visibleAtTheAnswer
        screen.whileAnswering = { $0.isOnScreen = visibleAtTheAnswer }
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        await opening.value
        #expect(screen.chest.reveal.state == .opened(lamp))
        #expect(screen.chest.freshOpenID == (visibleAtTheAnswer ? "w1" : nil))
        #expect(screen.events.contains(.celebrate(.small)) == visibleAtTheAnswer)
    }

    @Test("Leaving while it opens keeps the receipt but not the celebration, even for a player who came back")
    func leavingWhileItOpens() async throws {
        let screen = try Screen(.clue)
        // `isOnScreen` stays true: they left and are looking again already.
        screen.whileAnswering = { $0.chest.leave() }
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        await opening.value
        #expect(screen.chest.reveal.state == .opened(lamp))
        #expect(screen.chest.freshOpenID == nil)
        #expect(screen.events == [.request("w1"), .opened, .itemLog])
    }

    @Test("The screen hears of the answer the moment it can be shown, opened or refused, and never of another account's",
          arguments: [true, false], [true, false])
    func theAnswerIsAnnounced(succeeds: Bool, sameAccount: Bool) async throws {
        let screen = try Screen(.loot, answers: [succeeds ? .success(answer()) : .failure(Refused())])
        if !sameAccount { screen.whileAnswering = { $0.account = "account-b" } }
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        #expect(screen.statesWhenAnswered.isEmpty, "There is nothing to show yet.")
        await opening.value
        #expect(screen.statesWhenAnswered == (sameAccount ? [succeeds ? .opened(lamp) : .failed(refusal)] : []))
    }

    @Test("A screen brought back by the answer had already been left, so it shows the receipt without a celebration")
    func anAnswerThatBringsTheScreenBack() async throws {
        let screen = try Screen(.clue)
        screen.whileAnswering = { $0.isOnScreen = false }
        screen.whenAnswered = { $0.isOnScreen = true }
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        await opening.value
        #expect(screen.isOnScreen, "The answer must bring the chest back.")
        #expect(screen.chest.reveal.state == .opened(lamp))
        #expect(screen.chest.freshOpenID == nil)
        #expect(screen.events == [.request("w1"), .opened, .itemLog])
    }

    @Test("Leaving an open chest ends its celebration for good and keeps it open")
    func leavingAfterItOpened() async throws {
        let screen = try Screen(.clue)
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        await opening.value
        #expect(screen.chest.freshOpenID == "w1")
        screen.chest.leave()
        #expect(screen.chest.freshOpenID == nil)
        #expect(screen.chest.reveal.state == .opened(lamp))
    }

    @Test("First finds come from the server's answer, for the account that asked")
    func firstFinds() async throws {
        let screen = try Screen(.loot, answers: [.success(answer(items: ["lamp_lesser", "stack_pin_dirk"]))])
        #expect(screen.chest.newItemIDs.isEmpty)
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        await opening.value
        #expect(screen.chest.newItemIDs == ["lamp_lesser", "stack_pin_dirk"])
    }

    @Test("A chest that arrives open asks for nothing and has no opening to play", arguments: caskets)
    func arrivesOpen(casket: SealedRewardReveal.Casket) {
        let screen = Screen(SealedRewardReveal(opened: lamp, casket: casket))
        let opening = screen.tap()
        #expect(opening == nil)
        #expect(screen.events.isEmpty)
        #expect(screen.chest.freshOpenID == nil)
        #expect(screen.chest.reveal.state == .opened(lamp))
    }
}

private struct Refused: Error {}

/// A screen showing one chest, and a server that answers it as told.
@MainActor
private final class Screen {
    enum Event: Equatable {
        case request(String)
        case celebrate(CelebrationSize)
        case opened
        case itemLog
    }

    let chest: SealedRewardOpening
    var account = "account-a"
    var isOnScreen = true
    var tapsAccepted: [Bool] = []
    /// Runs once the request has left, before its answer arrives.
    var whileAnswering: @MainActor (Screen) -> Void = { _ in }
    /// Runs when the screen hears of the answer, after `statesWhenAnswered` has noted what it could show.
    var whenAnswered: @MainActor (Screen) -> Void = { _ in }
    private(set) var statesWhenAnswered: [SealedRewardReveal.State] = []
    private var answers: [Result<OpenDropsResponse, any Error>]
    private(set) var events: [Event] = []

    var requests: [String] {
        events.compactMap { if case .request(let dropID) = $0 { dropID } else { nil } }
    }

    init(_ reveal: SealedRewardReveal, answers: [Result<OpenDropsResponse, any Error>] = []) {
        chest = SealedRewardOpening(reveal)
        self.answers = answers
    }

    convenience init(_ casket: Casket, answers: [Result<OpenDropsResponse, any Error>] = [.success(answer())]) throws {
        self.init(try #require(SealedRewardReveal(reward: .sealed(dropID: "w1", clueCasket: casket == .clue))),
                  answers: answers)
    }

    func tap() -> Task<Void, Never>? {
        chest.open(
            connection: { self.account },
            request: { dropID in
                self.events.append(.request(dropID))
                self.whileAnswering(self)
                return try self.answers.removeFirst().get()
            },
            failureMessage: { _ in refusal },
            newItems: { response, account in account == "account-a" ? Set(response.newItemIDs ?? []) : [] },
            isOnScreen: { self.isOnScreen },
            celebrate: { self.events.append(.celebrate($0)) },
            answered: {
                self.statesWhenAnswered.append(self.chest.reveal.state)
                self.whenAnswered(self)
            },
            opened: { self.events.append(.opened) },
            refreshItemLog: { self.events.append(.itemLog) }
        )
    }
}
