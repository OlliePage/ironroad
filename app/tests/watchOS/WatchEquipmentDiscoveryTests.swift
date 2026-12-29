import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Watch equipment discovery", .serialized)
struct WatchEquipmentDiscoveryTests {
    private func store(_ bench: WatchGearBench, find: EquipmentDiscoveryPayload,
                       later: EquipmentDiscoveryPayload? = nil) -> EquipmentDiscoveryStore {
        let reads = FindReads(first: find, later: later ?? find)
        return EquipmentDiscoveryStore(settings: bench.settings, actions: bench.actions,
            list: { _, _, _, _ in .init(items: [find]) }, detail: { _, _, _ in await reads.next() },
            operationPersistence: .init(defaults: bench.defaults))
    }

    private func kept(_ find: EquipmentDiscoveryPayload, owned: Int = 1) -> EquipmentDiscoveryPayload {
        .init(id: find.id, workoutID: find.workoutID, item: find.item, rarity: find.rarity, acquiredAt: find.acquiredAt,
              finalizedAt: find.finalizedAt, seenAt: find.acquiredAt, quantityOwned: owned,
              currentSlotItemID: find.currentSlotItemID, equipmentStateToken: find.equipmentStateToken)
    }

    @Test("A choice that settled nothing is kept, on disk too, and goes out again as the same operation",
          arguments: [WatchGearBench.Answer.fails(.notConnectedToInternet), .fails(.timedOut),
                      .refuses(401, code: "unauthorised", message: nil), .refuses(403, code: "forbidden", message: nil),
                      .refuses(500, code: "server_error", message: nil)])
    func keptAcrossALaunch(answer: WatchGearBench.Answer) async throws {
        let bench = WatchGearBench()
        defer { bench.clean() }
        let find = try #require(EquipmentDiscoveryProof.finds.first)
        bench.find = kept(find)
        bench.answers = [answer]
        let first = store(bench, find: find)
        await first.open(id: find.id)
        #expect(await first.choose(.keep) == false)
        #expect(first.selected?.seenAt == nil, "Only the server's own answer may say that it is kept.")
        #expect(first.errorMessage != nil)

        let reopened = store(bench, find: find)
        await reopened.open(id: find.id)
        #expect(await reopened.choose(.keep) == true)
        #expect(reopened.errorMessage == nil)
        #expect(reopened.selected?.seenAt != nil)
        #expect(bench.finds.count == 2 && bench.finds[0] == bench.finds[1])

        // It is settled, so the next choice is an operation of its own.
        #expect(await reopened.choose(.equip) == true)
        #expect(bench.finds.last?.operationID != bench.finds[0].operationID)
    }

    @Test("A key the server has ended keeps the choice until the iPhone has brought another")
    func keyReplaced() async throws {
        let bench = WatchGearBench()
        defer { bench.clean() }
        let find = try #require(EquipmentDiscoveryProof.finds.first)
        bench.find = kept(find)
        bench.key = "irw1_fixture-second"
        let page = store(bench, find: find)
        await page.open(id: find.id)
        #expect(await page.choose(.keep) == false)
        #expect(page.errorMessage == "Open Ironroad on your iPhone once, then try again.")
        bench.giveKey("irw1_fixture-second", revision: 2)
        #expect(await page.choose(.keep) == true)
        #expect(bench.finds.count == 2 && bench.finds[0] == bench.finds[1])
    }

    @Test("A choice that settled nothing never stands in the way of the other one, also after a restart and once the item has gone",
          arguments: [WatchGearBench.Answer.fails(.notConnectedToInternet), .fails(.timedOut),
                      .refuses(401, code: "unauthorised", message: nil), .refuses(403, code: "forbidden", message: nil)])
    func theOtherChoice(answer: WatchGearBench.Answer) async throws {
        for restarts in [false, true] {
            let bench = WatchGearBench()
            defer { bench.clean() }
            let find = try #require(EquipmentDiscoveryProof.finds.first)
            // Sold on the iPhone since, so Keep is all that the page still offers.
            bench.find = kept(find, owned: 0)
            bench.answers = [answer, .fails(.cannotConnectToHost)]
            var page = store(bench, find: find)
            await page.open(id: find.id)
            #expect(await page.choose(.equip) == false)
            if restarts {
                page = store(bench, find: find)
                await page.open(id: find.id)
            }
            #expect(await page.choose(.keep) == false)
            #expect(page.errorMessage == "Can't reach Ironroad. Nothing was sent; try again.", "Keep had not been tried before.")
            #expect(await page.choose(.keep) == true)
            #expect(page.errorMessage == nil)
            #expect(page.selected?.seenAt != nil && page.selected?.quantityOwned == 0)
            try #require(bench.finds.map(\.choice) == [.equip, .keep, .keep])
            #expect(bench.finds[1] == bench.finds[2] && bench.finds[0].operationID != bench.finds[1].operationID)
        }
    }

    @Test("Each try says what stopped it, and a second one never says that nothing was sent")
    func words() async throws {
        let bench = WatchGearBench()
        defer { bench.clean() }
        let find = try #require(EquipmentDiscoveryProof.finds.first)
        let page = store(bench, find: find)
        await page.open(id: find.id)
        bench.answers = [.fails(.cannotConnectToHost), .fails(.timedOut), .fails(.cannotConnectToHost)]
        #expect(await page.choose(.equip) == false)
        #expect(page.errorMessage == "Can't reach Ironroad. Nothing was sent; try again.")
        #expect(await page.choose(.equip) == false)
        #expect(page.errorMessage == "No answer yet. Tap to check.")
        #expect(await page.choose(.equip) == false)
        #expect(page.errorMessage == "Can't reach Ironroad. Try again.")
    }

    @Test("When the answer is lost but the find shows the choice was made, it is made")
    func lostButDone() async throws {
        let bench = WatchGearBench()
        defer { bench.clean() }
        let find = try #require(EquipmentDiscoveryProof.finds.first)
        bench.answers = [.fails(.timedOut)]
        let page = store(bench, find: find, later: kept(find))
        await page.open(id: find.id)
        #expect(await page.choose(.keep) == true)
        #expect(page.errorMessage == nil)
        #expect(page.selected?.seenAt != nil)
    }

    @Test("What the server refuses is over, in the find's own words, and the slot as it is now shows")
    func refused() async throws {
        let bench = WatchGearBench()
        defer { bench.clean() }
        let find = try #require(EquipmentDiscoveryProof.finds.first)
        bench.find = find
        bench.answers = [.refuses(409, code: "stale_slot", message: nil)]
        let page = store(bench, find: find, later: kept(find))
        await page.open(id: find.id)
        #expect(await page.choose(.equip) == false)
        #expect(page.errorMessage == EquipmentDiscoveryClientError.staleSlot.errorDescription)
        #expect(page.selected?.seenAt != nil, "It was read again.")
        #expect(await page.choose(.equip) == true)
        #expect(bench.finds.count == 2 && bench.finds[0].operationID != bench.finds[1].operationID)
    }

    @Test("An answer that comes after the account changed is dropped, and the choice waits with its own account")
    func accountChange() async throws {
        let bench = WatchGearBench()
        defer { bench.clean() }
        let find = try #require(EquipmentDiscoveryProof.finds.first)
        bench.find = kept(find)
        let scope = ReadRequestIdentity.current(bench.settings).scope
        let page = store(bench, find: find)
        await page.open(id: find.id)
        bench.whileOut = { bench.connect("b", generation: 2) }
        #expect(await page.choose(.keep) == false)
        page.connectionDidChange()
        #expect(page.selected == nil && page.errorMessage == nil)
        let waiting = EquipmentDiscoveryOperationPersistence(defaults: bench.defaults).load(scope: scope, id: find.id)
        #expect(waiting != nil && waiting == bench.finds.first)
    }

    @Test("A list that could not be read is not an empty one")
    func listNotRead() async throws {
        let bench = WatchGearBench()
        defer { bench.clean() }
        let reads = ListReads()
        let page = EquipmentDiscoveryStore(settings: bench.settings, actions: bench.actions,
            list: { _, _, _, _ in try await reads.next() }, operationPersistence: .ephemeral)
        #expect(!page.listCouldNotBeRead)
        await page.refresh()
        #expect(page.listCouldNotBeRead && page.items.isEmpty)
        await page.refresh()
        #expect(!page.listCouldNotBeRead && page.items.isEmpty)
    }

    @Test("A list with a find this app does not know is not an empty one either")
    func listNotUnderstood() async throws {
        let bench = WatchGearBench()
        defer { bench.clean() }
        let known = try #require(EquipmentDiscoveryProof.finds.first)
        let unknown = EquipmentDiscoveryPayload(id: known.id, workoutID: "", item: known.item, rarity: known.rarity,
            acquiredAt: known.acquiredAt, finalizedAt: known.finalizedAt, seenAt: nil, quantityOwned: 1,
            currentSlotItemID: nil, equipmentStateToken: known.equipmentStateToken)
        let page = EquipmentDiscoveryStore(settings: bench.settings, actions: bench.actions,
            list: { _, _, _, _ in .init(items: [unknown]) }, operationPersistence: .ephemeral)
        await page.refresh()
        #expect(page.listCouldNotBeRead && page.items.isEmpty)
    }

    @Test("Proof data shows the real six catalogue names and item benefits")
    func proofCopyComesFromFrozenDefinitions() throws {
        #expect(EquipmentDiscoveryProof.finds.count == 6)
        let axe = try #require(EquipmentDiscoveryProof.finds.first)
        #expect(axe.item.name == "Woodcutter's Axe")
        #expect(EquipmentBoostSummary.facts(axe.item, liftingXPMultiplier: axe.liftingXPMultiplier).contains("Chop: 9 power"))
        #expect(EquipmentBoostSummary.facts(axe.item, liftingXPMultiplier: axe.liftingXPMultiplier).contains("Cleave: 11 power"))
        #expect(EquipmentDiscoveryPresentation.replacementWarning(axe) == "Replaces any worn weapon.")
        let equipped = EquipmentDiscoveryPayload(id: axe.id, workoutID: axe.workoutID,
            item: axe.item, rarity: axe.rarity, acquiredAt: axe.acquiredAt,
            finalizedAt: axe.finalizedAt, seenAt: axe.seenAt, quantityOwned: 1,
            currentSlotItemID: axe.item.id, equipmentStateToken: axe.equipmentStateToken)
        #expect(EquipmentDiscoveryPresentation.replacementWarning(equipped) == nil)
        let amulet = try #require(EquipmentDiscoveryProof.finds.last)
        #expect(EquipmentBoostSummary.facts(amulet.item, liftingXPMultiplier: amulet.liftingXPMultiplier).contains("+2 defence"))
    }
}

private actor FindReads {
    private let first: EquipmentDiscoveryPayload, later: EquipmentDiscoveryPayload
    private var isFirst = true
    init(first: EquipmentDiscoveryPayload, later: EquipmentDiscoveryPayload) { self.first = first; self.later = later }
    func next() -> EquipmentDiscoveryPayload {
        defer { isFirst = false }
        return isFirst ? first : later
    }
}

/// Fails once, then has nothing in it.
private actor ListReads {
    private var hasFailed = false
    func next() throws -> EquipmentDiscoveryPage {
        guard hasFailed else { hasFailed = true; throw EquipmentDiscoveryClientError.transport }
        return .init(items: [])
    }
}
