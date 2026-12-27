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

    @Test("A window that changes its layout while the chest opens still celebrates; one that puts it away does not",
          arguments: [true, false])
    func layoutChangesWhileItOpens(anotherPanelTakesIt: Bool) async throws {
        let screen = try Screen(.clue), first = UUID(), second = UUID()
        screen.chest.shown(in: first)
        // Both wait their turn: the first panel's going is looked at before the answer comes.
        let hiding = screen.chest.hidden(in: first)
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        if anotherPanelTakesIt { screen.chest.shown(in: second) }
        await hiding.value
        #expect(screen.chest.isOnShow == anotherPanelTakesIt)
        await opening.value
        #expect(screen.chest.reveal.state == .opened(lamp))
        #expect(screen.events.contains(.celebrate(.medium)) == anotherPanelTakesIt)
    }

    @Test("A drop opened with nobody looking is unseen until somebody does", arguments: [true, false])
    func unseen(isWatched: Bool) async throws {
        let screen = try Screen(.loot)
        screen.isOnScreen = isWatched
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        #expect(!screen.chest.isUnseen, "There is nothing to look into yet.")
        await opening.value
        #expect(screen.chest.isUnseen == !isWatched)
        screen.chest.seen()
        #expect(!screen.chest.isUnseen)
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

/// The opening is played from the drop's own clock, so a view drawn afresh, as
/// an iPad's is when its window is turned or resized, can only carry on with it.
@MainActor
@Suite("Opening a sealed drop, however often its view is drawn")
struct SealedRewardShowTests {
    private static let prize = "plate_gauntlets"

    /// A chest whose answer brought something worth a chest.
    private func opened(_ casket: Casket, after seconds: Double = 0) async throws -> Screen {
        let screen = try Screen(casket, answers: [.success(answer(items: [Self.prize]))])
        screen.whileAnswering = { $0.time += seconds }
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        await opening.value
        return screen
    }

    @Test("Loot starts at its answer, lid first, and its items follow once the lid is up")
    func lootClock() async throws {
        let screen = try await opened(.loot, after: 3)
        #expect(screen.chest.show.isPlaying)
        #expect(screen.clock.lidAge == 0)
        #expect(screen.clock.itemsAge == -ChestOpeningTimeline.lidUpMS)
        screen.time += 1
        #expect(abs(screen.clock.lidAge - 1_000) < 0.01)
        #expect(abs((screen.clock.itemsAge ?? 0) - 300) < 0.01)
    }

    @Test("A clue casket's lid starts at the tap and is not shut again by the answer")
    func clueClock() async throws {
        let screen = try Screen(.clue, answers: [.success(answer(items: [Self.prize]))])
        screen.whileAnswering = {
            $0.time += 3
            #expect(abs($0.clock.lidAge - 3_000) < 0.01, "It lifts while the server is still being asked.")
            #expect($0.clock.itemsAge == nil)
            #expect($0.chest.show.isMoving($0.chest.reveal, at: $0.now))
        }
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        await opening.value
        #expect(abs(screen.clock.lidAge - 3_000) < 0.01)
        #expect(abs(screen.clock.itemsAge ?? 1) < 0.01, "With the lid already up, the items start at once.")
    }

    @Test("A view drawn afresh half way through carries on, and one drawn after the end has nothing to play",
          arguments: caskets)
    func drawnAfresh(casket: SealedRewardReveal.Casket) async throws {
        let screen = try await opened(casket)
        screen.chest.appeared()
        screen.time += 0.9
        let before = screen.clock
        // The window crossed 700 points: a new view, the same drop.
        screen.chest.appeared()
        #expect(screen.clock == before)
        #expect(screen.chest.show.isPlaying)

        screen.time += 1
        screen.chest.finishShow()
        screen.chest.appeared()
        #expect(!screen.chest.show.isPlaying, "Nothing plays a second time.")
        #expect(screen.chest.freshOpenID == "w1", "It is still the drop this screen opened.")
        #expect(!screen.chest.show.isMoving(screen.chest.reveal, at: screen.now))
        #expect((screen.clock.itemsAge ?? 0) > 50_000 && screen.clock.lidAge > 50_000, "Everything is at rest.")
    }

    @Test("A player who left and came back finds the chest open, not opening", arguments: caskets)
    func leftHalfWay(casket: SealedRewardReveal.Casket) async throws {
        let screen = try await opened(casket)
        screen.time += 0.5
        screen.chest.leave()
        screen.chest.appeared()
        #expect(!screen.chest.show.isPlaying)
        #expect(screen.chest.reveal.isShut == false)
    }

    @Test("Looking away does not shut a lid that is waiting for its answer")
    func lookingAwayWhileItOpens() async throws {
        let screen = try Screen(.clue, answers: [.success(answer(items: [Self.prize]))])
        screen.whileAnswering = {
            $0.time += 1
            $0.chest.leave()
            $0.chest.finishShow()
            #expect(abs($0.clock.lidAge - 1_000) < 0.01)
        }
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        await opening.value
        #expect(!screen.chest.show.isPlaying)
        #expect((screen.clock.itemsAge ?? 0) > 50_000)
    }

    @Test("A refusal shakes the chest once, and a second try starts clean", arguments: caskets)
    func refused(casket: SealedRewardReveal.Casket) async throws {
        let screen = try Screen(casket, answers: [.failure(Refused()), .success(answer(items: [Self.prize]))])
        let first = try #require(screen.tap(), "The first tap must send the request.")
        await first.value
        screen.time += 0.1
        #expect(abs((screen.clock.failAge ?? 0) - 100) < 0.01)
        #expect(screen.clock.lidAge == 0)
        #expect(screen.chest.show.isMoving(screen.chest.reveal, at: screen.now))
        screen.chest.appeared()
        #expect(screen.clock.failAge != nil, "A view drawn afresh finishes the same shake.")
        screen.time += 1
        #expect(!screen.chest.show.isMoving(screen.chest.reveal, at: screen.now))

        let second = try #require(screen.tap(), "A failed chest must accept another tap.")
        await second.value
        #expect(screen.chest.show.isPlaying)
        #expect(screen.clock.failAge == nil)
    }

    @Test("Everyday items have a notice for two seconds in place of a chest, and it comes once")
    func everydayNotice() async throws {
        let screen = try Screen(.loot)
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        await opening.value
        #expect(!screen.chest.show.isPlaying)
        #expect(screen.chest.notice?.id == "common-drop:w1")
        #expect(screen.chest.notice?.configurationVersion == 7)
        #expect(screen.chest.noticeEndsAt == screen.now.addingTimeInterval(SealedRewardOpening.noticeSeconds))

        screen.time += 1.5
        screen.chest.appeared()
        #expect(screen.chest.notice != nil, "A view drawn afresh keeps what is left of it.")
        screen.time += 0.5
        await screen.chest.dismissNoticeInTime()
        #expect(screen.chest.notice == nil)
        screen.chest.appeared()
        #expect(screen.chest.notice == nil)
    }

    @Test("Nothing is played for a drop nobody saw open", arguments: caskets, [true, false])
    func unseen(casket: SealedRewardReveal.Casket, isDuplicate: Bool) async throws {
        let screen = try Screen(casket, answers: [.success(answer(items: [Self.prize], duplicate: isDuplicate))])
        screen.isOnScreen = isDuplicate
        let opening = try #require(screen.tap(), "The first tap must send the request.")
        await opening.value
        #expect(!screen.chest.show.isPlaying)
        #expect(screen.chest.notice == nil)
        #expect((screen.clock.itemsAge ?? 0) > 50_000)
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

    private(set) var chest: SealedRewardOpening
    /// Seconds since this screen was first shown. Only a test moves it.
    var time = 0.0
    var now: Date { Date(timeIntervalSinceReferenceDate: 1_000 + time) }
    var clock: ChestOpeningShow.Clock { chest.show.clock(for: chest.reveal.state, at: now) }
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
        chest = SealedRewardOpening(reveal, now: { [unowned self] in now })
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
            refreshItemLog: { self.events.append(.itemLog) },
            configurationVersion: { 7 }
        )
    }
}
