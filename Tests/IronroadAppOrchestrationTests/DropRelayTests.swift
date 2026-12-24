import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

private let request = DropRelayRequest(dropID: "w1", readScope: "scope-a")

private func answer(_ items: [String] = ["lamp_lesser", "leather_hood"], duplicate: Bool = false,
                    newItemIDs: [String]? = ["leather_hood"]) -> OpenDropsResponse {
    .init(workoutID: "w1", items: items.map { .init(itemID: $0, quantity: 1) }, opened: true,
          duplicate: duplicate, newItemIDs: newItemIDs)
}

/// The Watch holds no write key, so it asks the iPhone to open a loot box and is told what came of it.
@Suite("Opening a loot box through the iPhone")
struct DropRelayTests {
    @Test("Requests and replies survive the WatchConnectivity dictionary")
    func roundTrip() {
        #expect(DropRelayRequest.decode(message: request.message) == request)
        for reply in [DropRelayReply.opened(answer()), .failed(.notFinal), .failed(.phoneNotReady)] {
            #expect(DropRelayReply.decode(reply: reply.message) == reply)
        }
    }

    @Test("Only a named box of the iPhone's own account is opened")
    func onlyTheIPhonesOwnAccount() {
        #expect(request.isValid(expectedScope: "scope-a"))
        #expect(!request.isValid(expectedScope: "scope-b"))
        #expect(!DropRelayRequest(dropID: "", readScope: "scope-a").isValid(expectedScope: "scope-a"))
        #expect(!DropRelayRequest(dropID: " \n", readScope: "scope-a").isValid(expectedScope: "scope-a"))
    }

    @Test("A message with extra keys is not a request")
    func strictMessage() {
        var message = request.message
        #expect(message.count == 1)
        message["requestConnectionConfiguration"] = UUID().uuidString
        #expect(DropRelayRequest.decode(message: message) == nil)
        #expect(LampRelayRequest.decode(message: request.message) == nil, "A lamp's request goes under a key of its own.")
    }

    @Test("A reply the Watch cannot read is unconfirmed, never opened")
    func anUnreadableReplyIsUnconfirmed() throws {
        let unreadable: [[String: Any]] = [[:], [DropRelayReply.replyKey: Data("nonsense".utf8)],
                                           DropRelayReply.failed("a reason of a later iPhone").message]
        for reply in unreadable {
            #expect(throws: DropRelayFailure.unconfirmed) { try DropRelayReply.decode(reply: reply).response() }
        }
        #expect(throws: DropRelayFailure.missing) { try DropRelayReply.failed(.missing).response() }
        #expect(try DropRelayReply.opened(answer()).response() == answer())
    }

    @Test("Each way it can fail says what to do about it", arguments: [
        (DropRelayFailure.phoneAway, "Bring your iPhone closer, then tap again."),
        (.phoneNotReady, "Open Iron Road on your iPhone, then tap again."),
        (.connectionChanged, "Your iPhone's account changed. Tap again."),
        (.writeNotConfigured, "To open loot, reconnect your iPhone with a full setup code in Settings → Connection."),
        (.notFinal, "This loot isn't ready yet. Try again in a moment."),
        (.missing, "This loot is no longer on the server, so it can't be opened."),
        (.unauthorised, "The server rejected the access key. Check it in Settings on your iPhone."),
        (.unconfirmed, "No answer yet. Tap to check.")
    ])
    func everyFailureHasItsWords(failure: DropRelayFailure, words: String) {
        #expect(SealedRewardRevealCopy.watchFailure(failure) == words)
        #expect(SealedRewardRevealCopy.all.contains(words), "The speech rule has to read it too.")
    }

    @Test("Any other error is an answer that never came")
    func anyOtherError() {
        #expect(SealedRewardRevealCopy.watchFailure(CancellationError()) == "No answer yet. Tap to check.")
        #expect(DropRelayFailure.allCases.count == 8, "A new failure needs its words in the table above.")
    }

    @Test("Only the server's own answer names a first find")
    func firstFinds() {
        #expect(WorkoutLogDrops.firstFinds(in: answer(), requestedWorkoutID: "w1") == ["leather_hood"])
        #expect(WorkoutLogDrops.firstFinds(in: answer(newItemIDs: nil), requestedWorkoutID: "w1").isEmpty)
        #expect(WorkoutLogDrops.firstFinds(in: answer(duplicate: true), requestedWorkoutID: "w1").isEmpty)
        #expect(WorkoutLogDrops.firstFinds(in: answer(), requestedWorkoutID: "w2").isEmpty)
        #expect(WorkoutLogDrops.firstFinds(in: answer(newItemIDs: ["crown"]), requestedWorkoutID: "w1").isEmpty)
        #expect(WorkoutLogDrops.firstFinds(in: answer(newItemIDs: ["leather_hood", "leather_hood"]),
                                           requestedWorkoutID: "w1").isEmpty)
    }

    @Test("The button that leads to a box names it as its notification did")
    func openTitle() throws {
        for (casket, clue, title) in [(SealedRewardReveal.Casket.loot, false, "Open loot"), (.clue, true, "Open casket")] {
            #expect(SealedRewardRevealCopy.openTitle(casket) == title)
            #expect(SealedRewardReveal(reward: .sealed(dropID: "w1", clueCasket: clue))?.casket == casket)
            #expect(SealedRewardRevealCopy.all.contains(title))
        }
    }
}
