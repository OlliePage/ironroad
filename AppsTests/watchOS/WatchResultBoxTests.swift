import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// The iPhone, and the server behind it, as the Watch meets them: a box opens once, and a repeat
/// brings the same items.
@MainActor
private final class FakeBoxPhone {
    enum Way { case answers, losesTheAnswer, refuses(DropRelayFailure) }
    var way = Way.answers
    var items: [SessionDropItemPayload] = [.init(itemID: "lamp_lesser", quantity: 2)]
    /// False once the Watch cannot read the server's list.
    var listIsReadable = true
    var isOpen = false
    private(set) var asked: [String] = []
    private(set) var inventoryReads = 0

    private func open(_ dropID: String) throws -> OpenDropsResponse {
        asked.append(dropID)
        if case .refuses(let failure) = way { throw failure }
        let isRepeat = isOpen
        isOpen = true
        if case .losesTheAnswer = way { throw DropRelayFailure.unconfirmed }
        return .init(workoutID: dropID, items: items, opened: true, duplicate: isRepeat,
                     newItemIDs: isRepeat ? [] : items.map(\.itemID))
    }

    private func list() throws -> WorkoutLogDrops {
        guard listIsReadable else { throw SkillsAPIError.transport }
        return try watchBoxList(isOpen ? .opened : .unopened)
    }

    var requests: WatchBoxRequests {
        .init(identity: { .init(scope: "account", configurationVersion: 1) }, list: { try self.list() },
              open: { try self.open($0) }, opened: { self.inventoryReads += 1 })
    }
}

/// One tap on the Watch opens a workout's loot box or clue casket, through the iPhone.
@MainActor
@Suite("Opening a result's box on the Watch", .serialized)
final class WatchResultBoxTests {
    private let phone = FakeBoxPhone()
    private let store: WatchResultBoxStore
    private var played: [WatchOutcomeHaptic] = []
    private let twoLamps = [ItemStack(itemID: "lamp_lesser", quantity: 2)]

    init() { store = WatchResultBoxStore(requests: phone.requests) }

    /// Nil when the tap asked for nothing.
    private func tap(_ outcome: WorkoutOutcomePayload, isOnScreen: Bool = true) -> Task<Void, Never>? {
        store.open(outcome, isOnScreen: { isOnScreen }, play: { self.played.append($0) })
    }

    @Test("One tap opens it: its items, the first find, a click, and the inventory read again")
    func opens() async throws {
        let outcome = try watchBoxOutcome()
        let opening = try #require(tap(outcome))
        #expect(store.box(for: outcome).reveal?.state == .opening)
        #expect(tap(outcome) == nil)
        await opening.value
        let box = store.box(for: outcome)
        #expect(phone.asked == ["evening-row"])
        #expect(box.reveal?.state == .opened(.init(workoutID: "evening-row", items: twoLamps, alreadyOpened: false)))
        #expect(box.newItemIDs == ["lamp_lesser"])
        #expect(played == [.smallReward])
        #expect(phone.inventoryReads == 1)
        #expect(box.words.body == "The loot box from Evening row is open.")
        #expect(box.button == .inventory && box.buttonTitle == "View inventory")
        #expect(tap(outcome) == nil)
    }

    @Test("A chest is felt more than everyday items")
    func aChest() async throws {
        await tap(try watchBoxOutcome(clue: true))?.value
        #expect(played == [.success])
    }

    @Test("With the iPhone out of reach it stays shut and says why, and another tap tries again")
    func phoneAway() async throws {
        let outcome = try watchBoxOutcome()
        phone.way = .refuses(.phoneAway)
        await tap(outcome)?.value
        #expect(store.box(for: outcome).reveal?.state == .failed("Bring your iPhone closer, then tap again."))
        #expect(store.box(for: outcome).button == .openBox)
        #expect(played == [.refused])
        #expect(phone.inventoryReads == 0)
        phone.way = .answers
        await tap(outcome)?.value
        #expect(phone.asked.count == 2)
        #expect(store.box(for: outcome).reveal?.isShut == false)
        #expect(played == [.refused, .smallReward])
    }

    @Test("When only the answer was lost, the server's list shows it open, without a celebration")
    func lostAnswer() async throws {
        let outcome = try watchBoxOutcome()
        phone.way = .losesTheAnswer
        await tap(outcome)?.value
        #expect(store.box(for: outcome).reveal?.state
            == .opened(.init(workoutID: "evening-row", items: twoLamps, alreadyOpened: true)))
        #expect(played.isEmpty)
    }

    @Test("Without an answer or a list the page only says that it doesn't know, and a tap asks again")
    func noAnswerAtAll() async throws {
        let outcome = try watchBoxOutcome()
        phone.way = .losesTheAnswer
        phone.listIsReadable = false
        await tap(outcome)?.value
        #expect(store.box(for: outcome).reveal?.state == .failed("No answer yet. Tap to check."))
        phone.way = .answers
        await tap(outcome)?.value
        #expect(phone.asked.count == 2)
        #expect(store.box(for: outcome).reveal?.state
            == .opened(.init(workoutID: "evening-row", items: twoLamps, alreadyOpened: true)))
        #expect(played.isEmpty)
    }

    @Test("A box opened on the iPhone meanwhile shows open, and a tap asks for nothing")
    func openedOnTheIPhone() async throws {
        let outcome = try watchBoxOutcome()
        await store.refresh()
        #expect(store.box(for: outcome).reveal?.isShut == true)
        phone.isOpen = true
        await store.refresh()
        #expect(store.box(for: outcome).reveal?.isShut == false)
        #expect(tap(outcome) == nil)
        #expect(phone.asked.isEmpty)
    }

    @Test("Left before the answer, it is open on return and nothing was played", arguments: [false, true])
    func leftBeforeTheAnswer(cameBack: Bool) async throws {
        let outcome = try watchBoxOutcome()
        let opening = try #require(tap(outcome, isOnScreen: cameBack))
        store.leave()
        await opening.value
        #expect(store.box(for: outcome).reveal?.isShut == false)
        #expect(played.isEmpty)
    }

    @Test("A refusal while the page is out of sight is not felt")
    func refusedOutOfSight() async throws {
        phone.way = .refuses(.notFinal)
        await tap(try watchBoxOutcome(), isOnScreen: false)?.value
        #expect(played.isEmpty)
    }

    @Test("A box with nothing in it says so, and still leads out")
    func emptyBox() async throws {
        let outcome = try watchBoxOutcome()
        phone.items = []
        await tap(outcome)?.value
        let box = store.box(for: outcome)
        guard case .opened(let opened)? = box.reveal?.state else { Issue.record("still shut"); return }
        #expect(SealedRewardRevealCopy.result(for: opened) == "Nothing inside.")
        #expect(box.button == .inventory)
        #expect(played.isEmpty)
    }

    @Test("Nothing leaves the Watch while no iPhone is in reach")
    func noPhoneInReach() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://box-watch-test.invalid"
        settings.readKey = "read-key"
        await #expect(throws: DropRelayFailure.phoneAway) { try await settings.relayOpenDrop("evening-row") }
    }
}
