import Foundation
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

/// The server, as the Watch meets it: a box opens once, and a repeat brings the same items.
@MainActor
private final class FakeBoxServer {
    enum Way { case answers, losesTheAnswer, refuses(BoxRefusal), isNotAsked(WatchNotSent) }
    var way = Way.answers
    var items: [SessionDropItemPayload] = [.init(itemID: "lamp_lesser", quantity: 2)]
    var account = "a"
    /// False once the Watch cannot read the server's list.
    var listIsReadable = true
    /// Boxes in the server's order, each with the entry of History it waits on.
    var boxes = [(id: "evening-row", entry: String?.none)]
    var openIDs: Set<String> = []
    private(set) var asked: [String] = []
    private(set) var rereads = 0
    private(set) var listReads = 0
    /// Holds back the answers to `open` and `list` until released.
    let opening = Gate(), listing = Gate()

    private func open(_ dropID: String) async -> WatchActionResult<OpenDropsResponse, BoxRefusal> {
        asked.append(dropID)
        let account = account
        await opening.pass()
        guard account == self.account else { return .superseded }
        switch way {
        case .refuses(let refusal): return .refused(refusal)
        case .isNotAsked(let reason): return .notSent(reason)
        case .answers, .losesTheAnswer: break
        }
        let isRepeat = !openIDs.insert(dropID).inserted
        if case .losesTheAnswer = way { return .unanswered }
        return .done(.init(workoutID: dropID, items: items, opened: true, duplicate: isRepeat,
                           newItemIDs: isRepeat ? [] : items.map(\.itemID)))
    }

    private func list() async throws -> WorkoutLogDrops {
        listReads += 1
        // As it is when asked for, however long the answer takes.
        let list = try listIsReadable ? drops : nil
        await listing.pass()
        guard let list else { throw SkillsAPIError.transport }
        return list
    }

    private var drops: WorkoutLogDrops {
        get throws {
            try WorkoutLogDrops(.init(bundles: boxes.map {
                .init(workoutID: $0.id, parentWorkoutID: $0.entry, occurredAt: Date(timeIntervalSince1970: 100),
                      state: openIDs.contains($0.id) ? .opened : .unopened, items: items)
            }, fragmentSets: []))
        }
    }

    var requests: WatchBoxRequests {
        .init(account: { self.account }, list: { try await self.list() }, open: { await self.open($0) },
              reread: { self.rereads += 1 })
    }
}

/// Lets everything through until it is shut, and then holds it back until it is opened.
@MainActor
final class Gate {
    var isShut = false { didSet { if !isShut { waiting.forEach { $0.resume() }; waiting = [] } } }
    private var waiting: [CheckedContinuation<Void, Never>] = []
    var holds: Int { waiting.count }

    func pass() async {
        guard isShut else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func waitFor(_ count: Int) async throws {
        while waiting.count < count { try await Task.sleep(for: .milliseconds(2)) }
    }
}

/// One tap on the Watch opens a loot box or clue casket, with the Watch's own key.
@MainActor
@Suite("Opening a box on the Watch", .serialized, .timeLimit(.minutes(1)))
final class WatchResultBoxTests {
    private let server = FakeBoxServer()
    private let store: WatchResultBoxStore
    private let box = SealedRewardReveal(sealed: "evening-row")
    private var played: [WatchOutcomeHaptic] = []
    private let twoLamps = [ItemStack(itemID: "lamp_lesser", quantity: 2)]

    init() { store = WatchResultBoxStore(requests: server.requests) }

    /// Nil when the tap asked for nothing.
    private func tap(_ box: SealedRewardReveal? = nil, isOnScreen: Bool = true) -> Task<Void, Never>? {
        store.open(box ?? self.box, isOnScreen: { isOnScreen }, play: { self.played.append($0) })
    }

    private var state: SealedRewardReveal.State { store.current(box).state }
    private func opened(again: Bool) -> SealedRewardReveal.State {
        .opened(.init(workoutID: "evening-row", items: twoLamps, alreadyOpened: again))
    }

    @Test("One tap opens it: its items, the first find, a click, and what changed is read again")
    func opens() async throws {
        await store.refresh()
        #expect(store.isKnownShut("evening-row"))
        let opening = try #require(tap())
        #expect(state == .opening)
        #expect(tap() == nil, "A second tap while it is opening asks for nothing.")
        await opening.value
        #expect(server.asked == ["evening-row"])
        #expect(state == opened(again: false))
        #expect(store.newItemIDs(in: "evening-row") == ["lamp_lesser"])
        #expect(played == [.smallReward])
        #expect(server.rereads == 1)
        #expect(server.listReads == 2)
        #expect(!store.isKnownShut("evening-row"))
        #expect(tap() == nil)
    }

    @Test("The result it came with then says so, and its button leads to the inventory")
    func itsResult() async throws {
        let outcome = try watchBoxOutcome()
        #expect(store.box(for: outcome).button == .openBox)
        #expect(store.box(for: outcome).words.body == "Evening row brought a loot box.", "The list has not been read.")
        await store.refresh()
        #expect(store.box(for: outcome).words.body == "A loot box from Evening row is waiting.")
        server.listIsReadable = false
        await store.refresh()
        #expect(store.box(for: outcome).words.body == "Evening row brought a loot box.", "It may have been opened since.")
        server.listIsReadable = true
        await tap()?.value
        let box = store.box(for: outcome)
        #expect(box.opened?.items == twoLamps)
        #expect(box.words.body == "The loot box from Evening row is open.")
        #expect(box.button == .inventory && box.buttonTitle == "View inventory")
    }

    @Test("A chest is felt more than everyday items")
    func aChest() async throws {
        await tap(.init(sealed: "evening-row", casket: .clue))?.value
        #expect(played == [.success])
    }

    @Test("What the server refuses, or was never sent, leaves it shut and says why; another tap tries again",
          arguments: [("409", "This loot isn't ready yet. Try again in a moment."),
                      ("404", "This loot is no longer on the server, so it can't be opened."),
                      ("offline", "No signal. Try again when this Watch is online."),
                      ("no key", "Open Ironroad on your iPhone once, then try again."),
                      ("no server", "Can't reach Ironroad. Nothing was sent; try again.")])
    func staysShut(why: String, sentence: String) async throws {
        server.way = switch why {
        case "409": .refuses(.notReady)
        case "404": .refuses(.gone)
        case "offline": .isNotAsked(.noSignal)
        case "no key": .isNotAsked(.noKey)
        default: .isNotAsked(.unreachable)
        }
        await tap()?.value
        #expect(state == .failed(sentence))
        #expect(played == [.refused])
        #expect(server.listReads == 1, "The list is read after every try.")
        // The bag and the results are read after everything but a refusal, which has changed nothing.
        #expect(server.rereads == (["409", "404"].contains(why) ? 0 : 1))
        server.way = .answers
        await tap()?.value
        #expect(server.asked.count == 2)
        #expect(state == opened(again: false))
        #expect(played == [.refused, .smallReward])
    }

    @Test("When only the answer was lost, the server's list shows it open, without a celebration")
    func lostAnswer() async throws {
        server.way = .losesTheAnswer
        await tap()?.value
        #expect(state == opened(again: true))
        #expect(played.isEmpty)
        #expect(server.rereads == 1)
    }

    @Test("Without an answer or a list the page only says that it doesn't know, and a repeat celebrates nothing")
    func noAnswerAtAll() async throws {
        await store.refresh()
        server.way = .losesTheAnswer
        server.listIsReadable = false
        await tap()?.value
        #expect(state == .failed("No answer yet. Tap to check."))
        #expect(!store.isKnownShut("evening-row"), "The list from before the try proves nothing now.")
        // The first try may have arrived, so this must not say that nothing was sent.
        server.way = .isNotAsked(.unreachable)
        await tap()?.value
        #expect(state == .failed("Can't reach Ironroad. Try again."))
        server.way = .answers
        await tap()?.value
        #expect(server.asked.count == 3)
        #expect(state == opened(again: true))
        #expect(store.newItemIDs(in: "evening-row").isEmpty)
        #expect(played == [.refused], "Only the try that certainly failed was felt.")
    }

    @Test("Until the list has been read, nobody claims that it is shut")
    func unreadList() async throws {
        #expect(!store.isKnownShut("evening-row"))
        server.listIsReadable = false
        await store.refresh()
        #expect(!store.isKnownShut("evening-row"))
        #expect(state == .sealed)
        #expect(WatchBoxChest(reveal: store.current(box), isKnownShut: false, open: {}).line == "Tap to open.")
        server.listIsReadable = true
        await store.refresh()
        #expect(store.isKnownShut("evening-row"))
        #expect(WatchBoxChest(reveal: store.current(box), isKnownShut: true, open: {}).line == "Sealed. Tap to open.")
    }

    @Test("A box opened on the iPhone meanwhile shows open, and a tap asks for nothing")
    func openedOnTheIPhone() async throws {
        await store.refresh()
        #expect(state == .sealed)
        server.openIDs = ["evening-row"]
        await store.refresh()
        #expect(state == opened(again: true))
        #expect(tap() == nil)
        #expect(server.asked.isEmpty)
    }

    @Test("Left before the answer, it is open on return and nothing was played", arguments: [false, true])
    func leftBeforeTheAnswer(cameBack: Bool) async throws {
        let opening = try #require(tap(isOnScreen: cameBack))
        store.leave("evening-row")
        await opening.value
        #expect(state == opened(again: false))
        #expect(!store.isFresh("evening-row"))
        #expect(played.isEmpty)
        store.close("evening-row")
        #expect(state == opened(again: false))
        #expect(tap() == nil)
    }

    @Test("A page that is new, or another result in its place, builds it again from the list, without a celebration")
    func rebuiltFromTheList() async throws {
        await tap()?.value
        #expect(played == [.smallReward])
        let later = WatchResultBoxStore(requests: server.requests)
        #expect(later.current(box).state == .sealed)
        await later.refresh()
        #expect(later.current(box).state == opened(again: true))
        #expect(later.open(box, isOnScreen: { true }, play: { self.played.append($0) }) == nil)
        #expect(played == [.smallReward])
    }

    @Test("A refusal while the page is out of sight is not felt")
    func refusedOutOfSight() async throws {
        server.way = .refuses(.notReady)
        await tap(isOnScreen: false)?.value
        #expect(played.isEmpty)
    }

    @Test("The reason a try failed goes with the page, but not with a dropped wrist")
    func oldReason() async throws {
        server.way = .isNotAsked(.noSignal)
        await tap()?.value
        store.leave("evening-row")
        #expect(state == .failed("No signal. Try again when this Watch is online."))
        store.close("evening-row")
        #expect(state == .sealed)
    }

    @Test("A box with nothing in it says so, and still leads out")
    func emptyBox() async throws {
        server.items = []
        // The server's list never names an empty one, so the Watch cannot learn of it there.
        server.boxes = []
        await tap()?.value
        guard case .opened(let opened) = state else { Issue.record("still shut"); return }
        #expect(SealedRewardRevealCopy.result(for: opened) == "Nothing inside.")
        #expect(try store.box(for: watchBoxOutcome()).button == .inventory)
        #expect(played.isEmpty)
    }

    @Test("An entry offers its own box, then each one kept inside it, and each opens by its own id")
    func oneAfterAnother() async throws {
        server.boxes = [("activity-hevy-w1-0", "w1"), ("w1", nil), ("activity-hevy-w1-3", "w1"), ("w2", nil)]
        await store.refresh()
        var opened: [String] = []
        while let next = store.next(on: "w1") {
            opened.append(next)
            await tap(.init(sealed: next))?.value
            try #require(opened.count < 5)
        }
        #expect(opened == ["w1", "activity-hevy-w1-0", "activity-hevy-w1-3"])
        #expect(server.asked == opened)
        #expect(store.next(on: "w2") == "w2")
        #expect(store.next(on: "w3") == nil)
    }

    @Test("A list asked for before the opening does not offer the box again")
    func olderList() async throws {
        await store.refresh()
        server.listing.isShut = true
        let older = Task { await self.store.refresh() }
        try await server.listing.waitFor(1)
        let opening = try #require(tap())
        try await server.listing.waitFor(2)
        #expect(store.next(on: "evening-row") == nil, "It is open before the list has been read again.")
        server.listing.isShut = false
        await older.value
        await opening.value
        #expect(store.next(on: "evening-row") == nil)
        #expect(state == opened(again: false))
        // One that comes back alone and late says nothing of the opening either.
        server.openIDs = []
        await store.refresh()
        #expect(store.next(on: "evening-row") == nil)
    }

    @Test("Another account shows none of it, whatever was on its way; the same one connected again loses nothing")
    func anotherAccount() async throws {
        await store.refresh()
        server.opening.isShut = true
        let opening = try #require(tap())
        try await server.opening.waitFor(1)
        store.accountMayHaveChanged()
        #expect(state == .opening, "The connection was only saved again.")
        server.account = "b"
        store.accountMayHaveChanged()
        #expect(state == .sealed)
        #expect(!store.isKnownShut("evening-row"))
        #expect(store.next(on: "evening-row") == nil)
        let reads = server.listReads
        server.opening.isShut = false
        await opening.value
        #expect(state == .sealed)
        #expect(played.isEmpty)
        #expect(server.listReads == reads && server.rereads == 0)
    }

    // MARK: - What the pages draw

    @Test("Everyday items are listed without the chest, as on the iPhone; anything else comes out of it")
    func chestOrList() {
        func shows(_ itemID: String, _ casket: SealedRewardReveal.Casket = .loot) -> Bool {
            WatchBoxContents(opened: .init(workoutID: "w1", items: [.init(itemID: ItemID(rawValue: itemID), quantity: 1)],
                                           alreadyOpened: false),
                             casket: casket, newItemIDs: []) { _ in EmptyView() }.showsChest
        }
        #expect(!shows("lamp_lesser"))
        #expect(shows("lamp_lesser", .clue))
        #expect(shows("lamp_radiant"))
    }

    @Test("Gear leads to its own page. A lamp or a potion does not")
    func gearLeadsOn() {
        typealias Contents = WatchBoxContents<EmptyView>
        #expect(["leather_hood", "stack_pin_dirk", "ironbound_headguard"].allSatisfy { Contents.isGear(ItemID(rawValue: $0)) })
        #expect(!["lamp_lesser", "bonus_xp_potion", "fragment_iron_frame", "unknown"].contains { Contents.isGear(ItemID(rawValue: $0)) })
    }

    @Test("A first find is marked, and only that one")
    func firstFindIsMarked() throws {
        func picture(new: Set<String>) throws -> Data {
            let opened = OpenedWorkoutDrop(workoutID: "w1", items: [.init(itemID: "lamp_lesser", quantity: 2),
                                                                    .init(itemID: "leather_hood", quantity: 1)], alreadyOpened: false)
            let renderer = ImageRenderer(content: WatchBoxContents(opened: opened, casket: .loot, newItemIDs: new) { _ in EmptyView() }
                .frame(width: 154).background(.black).environment(\.colorScheme, .dark))
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            return try #require(image.dataProvider?.data) as Data
        }
        let marksIt = try picture(new: ["leather_hood"]) != picture(new: [])
        let marksWhatIsNotThere = try picture(new: ["lamp_radiant"]) != picture(new: [])
        #expect(marksIt && !marksWhatIsNotThere)
    }
}
