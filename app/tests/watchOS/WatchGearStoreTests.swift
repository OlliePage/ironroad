import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// Putting gear on, taking it off and drinking from the Watch itself.
@MainActor
@Suite("Watch gear", .serialized)
struct WatchGearStoreTests {
    private static let hood = WatchGearStore.Piece.bag("leather_hood")
    private static let shake = WatchGearStore.Piece.bag("creatine_shake")

    @Test("A held piece can be put on, and a worn one taken off, and what is read again is what shows")
    func onAndOff() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        await bench.readAll()
        #expect(bench.gear.offer(for: Self.hood)?.title == "Wear")
        #expect(await bench.gear.act(on: Self.hood) == true)
        #expect(bench.bag.worn == [.head: "leather_hood"])
        #expect(bench.gear.offer(for: Self.hood)?.title == "Take off")
        #expect(bench.gear.note(for: Self.hood) == nil)
        #expect(await bench.gear.act(on: Self.hood) == true)
        #expect(bench.bag.worn.isEmpty)
        #expect(bench.writes == ["bag/worn/head leather_hood", "bag/worn/head nothing"])
        // Each change reads both: neither answer tells of the other's slot.
        #expect(Array(bench.reads.dropFirst(2)).sorted() == ["bag", "bag", "equipment", "equipment"])
    }

    @Test("The Barbell goes on and comes off by its own route, and a weapon from the bag takes its place")
    func barbell() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        bench.held["moor_cudgel"] = 1
        await bench.readAll()
        #expect(bench.gear.offer(for: WatchGearBench.barbell)?.title == "Wield")
        #expect(await bench.gear.act(on: WatchGearBench.barbell) == true)
        #expect(bench.gear.offer(for: WatchGearBench.barbell)?.title == "Take off")

        #expect(bench.gear.offer(for: .bag("moor_cudgel"))?.title == "Wield")
        #expect(await bench.gear.act(on: .bag("moor_cudgel")) == true)
        #expect(bench.gear.offer(for: WatchGearBench.barbell)?.title == "Wield", "The Barbell's own record was read again too.")
        #expect(await bench.gear.act(on: WatchGearBench.barbell) == true)
        #expect(bench.bag.worn.isEmpty)
        #expect(await bench.gear.act(on: WatchGearBench.barbell) == true)
        #expect(bench.equipment.equippedItems.isEmpty)
        #expect(bench.writes == ["equipment/slots/weapon ironbound_barbell", "bag/worn/weapon moor_cudgel",
                                 "equipment/slots/weapon ironbound_barbell", "equipment/slots/weapon nothing"])
    }

    @Test("Only what can be worn or drunk has a button, and only while it is held")
    func offers() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        #expect(bench.gear.offer(for: Self.hood) == nil, "Nothing has been read yet.")
        await bench.readAll()
        #expect(bench.gear.offer(for: .bag("bread")) == nil)
        #expect(bench.gear.offer(for: .bag("plate_cuirass")) == nil)
        #expect(bench.gear.offer(for: .barbell(copyID: "ironbound_barbell@another")) == nil)
        #expect(bench.gear.offer(for: Self.shake) == .drink("creatine_shake"))
        #expect(bench.gear.offer(for: Self.shake)?.title == "Drink")
        #expect(await bench.gear.act(on: .bag("bread")) == nil)
        #expect(bench.writes.isEmpty)
    }

    @Test("A broken piece cannot be put on, and says that it is broken and that the iPhone repairs it")
    func broken() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        bench.left = ["leather_hood": 25]
        await bench.readAll()
        #expect(bench.gear.left(for: Self.hood) == 25)
        #expect(bench.gear.left(for: Self.shake) == nil)
        #expect(bench.gear.offer(for: Self.hood)?.title == "Wear")
        #expect(bench.gear.note(for: Self.hood) == nil, "The number says it.")

        bench.left = ["leather_hood": 0, "ironbound_barbell": 0]
        await bench.readAll()
        for piece in [Self.hood, WatchGearBench.barbell] {
            #expect(bench.gear.left(for: piece) == 0)
            #expect(bench.gear.offer(for: piece) == nil)
            #expect(bench.gear.note(for: piece) == "Broken. Repair it on your iPhone.")
            #expect(await bench.gear.act(on: piece) == nil)
        }
        bench.repairsStopped = true
        await bench.readAll()
        #expect(bench.gear.note(for: Self.hood) == "Broken. Repairs are stopped for now.")
        #expect(bench.writes.isEmpty)
    }

    @Test("It broke after the Watch last looked: the server refuses, and the Watch says why")
    func brokeMeanwhile() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        await bench.readAll()
        for (piece, itemID) in [(WatchGearBench.barbell, "ironbound_barbell"), (Self.hood, "leather_hood")] as [(WatchGearStore.Piece, ItemID)] {
            bench.left[itemID] = 0
            bench.answers = [.refuses(409, code: "item_broken", message: GearWearCopy.broken)]
            #expect(await bench.gear.act(on: piece) == false)
            #expect(bench.gear.left(for: piece) == 0)
            #expect(bench.gear.note(for: piece) == "Broken. Repair it on your iPhone.")
        }
    }

    @Test("When the server says no, its own sentence shows until the page is left, and nothing changed")
    func refused() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        await bench.readAll()
        bench.answers = [.refuses(409, code: "requirement_not_met", message: "Needs Endurance 25."),
                         .refuses(404, code: "not_found", message: nil)]
        #expect(await bench.gear.act(on: Self.hood) == false)
        #expect(bench.gear.note(for: Self.hood) == "Needs Endurance 25.")
        #expect(bench.gear.note(for: Self.shake) == nil, "It is about the hood.")
        #expect(bench.gear.offer(for: Self.hood)?.title == "Wear")
        #expect(bench.gear.sending == nil)
        bench.gear.forget(Self.hood)
        #expect(bench.gear.note(for: Self.hood) == nil)
        // The Barbell's route has no words of its own.
        #expect(await bench.gear.act(on: WatchGearBench.barbell) == false)
        #expect(bench.gear.note(for: WatchGearBench.barbell) == "You no longer have this one.")
    }

    @Test("With no signal nothing was sent, nothing is kept to be sent later, and it says so")
    func noSignal() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        await bench.readAll()
        bench.answers = [.fails(.notConnectedToInternet), .fails(.cannotConnectToHost)]
        #expect(await bench.gear.act(on: Self.hood) == false)
        #expect(bench.gear.note(for: Self.hood) == "No signal. Try again when this Watch is online.")
        #expect(await bench.gear.act(on: Self.hood) == false)
        #expect(bench.gear.note(for: Self.hood) == "Can't reach Ironroad. Nothing was sent; try again.")
        for _ in 0..<50 { await Task.yield() }
        #expect(bench.writes.count == 2, "It goes only when it is tapped.")
        #expect(bench.worn.isEmpty)
    }

    @Test("Without a key, or with changes off, nothing leaves the Watch and it says what to do")
    func noKey() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        await bench.readAll()
        bench.giveKey(nil, revision: 2)
        #expect(await bench.gear.act(on: Self.hood) == false)
        #expect(bench.gear.note(for: Self.hood) == "Open Ironroad on your iPhone once, then try again.")
        bench.giveKey(nil, revision: 3, changes: .off)
        #expect(await bench.gear.act(on: Self.hood) == false)
        #expect(bench.gear.note(for: Self.hood) == WatchActionCopy.message(for: .changesOff, isRetry: false))
        #expect(bench.writes.isEmpty)
    }

    @Test("When the answer is lost but what is read shows the change, it is done")
    func lostButDone() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        await bench.readAll()
        bench.answers = [.doneButLost]
        #expect(await bench.gear.act(on: Self.hood) == true)
        #expect(bench.gear.note(for: Self.hood) == nil)
        #expect(bench.gear.offer(for: Self.hood)?.title == "Take off")
        #expect(bench.writes.count == 1)
    }

    @Test("When the answer is lost and nothing shows the change, it asks for a tap, and never says that nothing was sent")
    func lost() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        await bench.readAll()
        bench.answers = [.fails(.timedOut), .fails(.cannotConnectToHost)]
        #expect(await bench.gear.act(on: Self.hood) == false)
        #expect(bench.gear.note(for: Self.hood) == "No answer yet. Tap to check.")
        #expect(bench.gear.offer(for: Self.hood)?.title == "Wear")
        // The first may still have arrived, so this must not claim that nothing did.
        #expect(await bench.gear.act(on: Self.hood) == false)
        #expect(bench.gear.note(for: Self.hood) == "Can't reach Ironroad. Try again.")
        // It is still waiting for its answer when the page is opened again.
        bench.gear.forget(Self.hood)
        #expect(bench.gear.note(for: Self.hood) == "No answer yet. Tap to check.")
        #expect(await bench.gear.act(on: Self.hood) == true)
        #expect(bench.gear.note(for: Self.hood) == nil)
    }

    @Test("A read that comes later settles a change that got no answer")
    func settledByALaterRead() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        await bench.readAll()
        bench.answers = [.doneButLost]
        bench.readsFail = true
        #expect(await bench.gear.act(on: Self.hood) == false)
        #expect(bench.gear.note(for: Self.hood) == "No answer yet. Tap to check.")
        bench.readsFail = false
        await bench.readAll()
        for _ in 0..<50 where bench.gear.note(for: Self.hood) != nil { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(bench.gear.note(for: Self.hood) == nil)
        #expect(bench.gear.offer(for: Self.hood)?.title == "Take off")
    }

    @Test("After a try that never went out the reads are asked again too, which shows that an earlier one landed")
    func readAgainAfterNotSent() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        await bench.readAll()
        bench.answers = [.doneButLost, .fails(.notConnectedToInternet)]
        bench.readsFail = true
        #expect(await bench.gear.act(on: Self.hood) == false)
        bench.readsFail = false
        #expect(await bench.gear.act(on: Self.hood) == false)
        #expect(bench.gear.sending == nil, "The player does not wait for the reads.")
        for _ in 0..<100 where bench.gear.note(for: Self.hood) != nil { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(bench.gear.note(for: Self.hood) == nil)
        #expect(bench.gear.offer(for: Self.hood)?.title == "Take off")
    }

    @Test("One at a time: until what is worn has been read again, no second tap goes out")
    func oneAtATime() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        await bench.readAll()
        var second: Task<Bool?, Never>?
        bench.whileOut = {
            #expect(bench.gear.sending == Self.hood)
            second = Task { await bench.gear.act(on: Self.shake) }
        }
        #expect(await bench.gear.act(on: Self.hood) == true)
        #expect(await second?.value == .some(nil))
        #expect(bench.writes == ["bag/worn/head leather_hood"])
        #expect(bench.gear.sending == nil)
    }

    @Test("An answer that comes after the account changed shows nothing, and the new account can act at once")
    func accountChange() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        await bench.readAll()
        bench.answers = [.refuses(409, code: "requirement_not_met", message: "Needs Endurance 25.")]
        bench.whileOut = { bench.connect("b", generation: 2) }
        #expect(await bench.gear.act(on: Self.hood) == nil)
        #expect(bench.gear.note(for: Self.hood) == nil)
        #expect(bench.gear.sending == nil)
        await bench.readAll()
        bench.giveKey("irw1_fixture-gear-b", revision: 2)
        bench.key = "irw1_fixture-gear-b"
        #expect(await bench.gear.act(on: Self.hood) == true)
    }

    // MARK: - Drinking

    @Test("A drink says what it did in the server's words, also when it was the last one")
    func drink() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        await bench.readAll()
        #expect(await bench.gear.act(on: Self.shake) == true)
        #expect(bench.bag.quantity(for: "creatine_shake") == nil)
        #expect(bench.gear.offer(for: Self.shake) == nil)
        #expect(bench.gear.note(for: Self.shake) == "You drink the creatine shake. Your next lifting XP is 10% higher.")
        // Leaving the page, the boost goes on waiting, and each drink's page says so.
        bench.gear.forget(Self.shake)
        #expect(bench.gear.note(for: Self.shake) == "Your next lifting XP is 10% higher.")
        #expect(bench.gear.note(for: .bag("bonus_xp_potion")) == "Your next lifting XP is 10% higher.")
        #expect(bench.gear.note(for: Self.hood) == nil)
        #expect(Array(bench.reads.dropFirst(2)) == ["bag"], "A drink changes nothing that is worn.")
    }

    @Test("A drink whose answer was lost goes out again under its own ID, so one is drunk and never two")
    func drinkAgain() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        bench.held["creatine_shake"] = 3
        await bench.readAll()
        bench.answers = [.doneButLost]
        bench.readsFail = true
        #expect(await bench.gear.act(on: Self.shake) == false)
        #expect(bench.gear.note(for: Self.shake) == "No answer yet. Tap to check.")
        bench.answers = [.fails(.notConnectedToInternet)]
        #expect(await bench.gear.act(on: Self.shake) == false)
        #expect(bench.gear.note(for: Self.shake) == "No signal. Try again when this Watch is online.")
        bench.readsFail = false
        #expect(await bench.gear.act(on: Self.shake) == true)
        #expect(bench.gear.note(for: Self.shake) == "Your earlier drink had landed. Your next lifting XP is 10% higher.")
        #expect(bench.held["creatine_shake"] == 2)
        #expect(bench.drinkIDs.count == 3 && Set(bench.drinkIDs).count == 1)
        // The next one is another drink.
        bench.waiting = []
        #expect(await bench.gear.act(on: Self.shake) == true)
        #expect(bench.held["creatine_shake"] == 1)
        #expect(Set(bench.drinkIDs).count == 2)
    }

    @Test("A bag that shows the boost waiting answers for a drink whose own answer was lost")
    func drinkSettledByTheBag() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        await bench.readAll()
        bench.answers = [.doneButLost]
        #expect(await bench.gear.act(on: Self.shake) == true)
        #expect(bench.gear.note(for: Self.shake) == "Your next lifting XP is 10% higher.")
        // The boost is used, and the next shake is a new one.
        bench.waiting = []
        bench.held["creatine_shake"] = 1
        await bench.bag.refresh()
        #expect(await bench.gear.act(on: Self.shake) == true)
        #expect(Set(bench.drinkIDs).count == 2)
        #expect(bench.held["creatine_shake"] == 0)
    }

    @Test("A last drink with no answer asks for no tap once the bag has neither the drink nor its boost")
    func nothingLeftToTap() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        await bench.readAll()
        bench.answers = [.doneButLost]
        bench.readsFail = true
        #expect(await bench.gear.act(on: Self.shake) == false)
        #expect(bench.gear.note(for: Self.shake) == "No answer yet. Tap to check.")
        #expect(bench.gear.offer(for: Self.shake)?.title == "Drink", "The bag before it still holds one, so there is a button.")

        // Lifting has used the boost before the bag could be read.
        bench.waiting = []
        bench.readsFail = false
        await bench.bag.refresh()
        #expect(bench.gear.offer(for: Self.shake) == nil)
        for _ in 0..<50 where bench.gear.note(for: Self.shake) != nil { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(bench.gear.note(for: Self.shake) == nil)

        // Another found later is a drink of its own.
        bench.held["creatine_shake"] = 1
        await bench.bag.refresh()
        #expect(await bench.gear.act(on: Self.shake) == true)
        #expect(bench.drinkIDs.count == 2 && Set(bench.drinkIDs).count == 2)
    }

    @Test("A drink the server refuses stays in the bag, and says why")
    func drinkRefused() async {
        let bench = WatchGearBench()
        defer { bench.clean() }
        await bench.readAll()
        let sentence = ItemDrinking.alreadyWaitingMessage(for: "creatine_shake")
        bench.answers = [.refuses(409, code: "drink_waiting", message: sentence)]
        #expect(await bench.gear.act(on: Self.shake) == false)
        #expect(bench.gear.note(for: Self.shake) == sentence)
        #expect(bench.gear.offer(for: Self.shake)?.title == "Drink")
    }
}
