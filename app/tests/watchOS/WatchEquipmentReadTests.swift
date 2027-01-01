import Foundation
import ImageIO
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

@MainActor
@Suite("Watch equipment reads", .serialized)
struct WatchEquipmentReadTests {
    @Test("Inventory and worn items are the same server-owned read without app-write credentials")
    func canonicalOwnedAndWornItemsShareRead() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let requests = EquipmentRequestRecorder()
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { url, key in await requests.record(url, key); return equipmentFixture(equipped: true) })
        #expect(!model.hasLoadedOnce)
        await model.refresh()
        #expect(model.state == equipmentFixture(equipped: true))
        #expect(model.items == model.equippedItems)
        #expect(model.item(copyID: equipmentFixtureCopyID)?.item.xpBoosts == EquipmentCatalog.ironboundBarbell.xpBoosts)
        #expect(model.failure == nil)
        #expect(await requests.values() == ["https://equipment-a.invalid|equipment-read-a"])
        #expect(fixture.settings.appWriteKey.isEmpty)
    }

    @Test("A successful equipment read survives offline reconstruction with its original timestamp")
    func cacheSurvivesOfflineRelaunch() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let updated = Date(timeIntervalSince1970: 1_800_000_000)
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            now: { updated }, request: { _, _ in equipmentFixture(equipped: true) })
        await model.refresh()
        let restored = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw SkillsAPIError.transport })
        #expect(restored.state == model.state)
        await restored.refresh()
        #expect(restored.state == model.state)
        #expect(restored.lastSuccessfulUpdate == updated)
        #expect(restored.failure == .unavailable)
        #expect(restored.hasLoadedOnce)
    }

    @Test("An old account's held equipment read cannot populate the new account or either cache")
    func heldReadCannotCrossConnection() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let held = HeldRead(equipmentFixture(equipped: true))
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in await held.get() })
        let task = Task { await model.refresh() }
        try await held.waitUntilCalled()
        fixture.configure(host: "b")
        model.configurationDidChange()
        await held.release()
        await task.value
        #expect(model.state == nil)
        #expect(model.item(copyID: equipmentFixtureCopyID) == nil)
        #expect(model.failure == nil)
        #expect(!model.isLoading)
        let newAccount = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root)
        #expect(newAccount.state == nil)
        fixture.configure(host: "a")
        let oldAccount = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root)
        #expect(oldAccount.state == nil)
    }

    @Test("Leaving the Watch read owner retires publication and persistence even if transport returns")
    func cancelledOwnerCannotSaveLateRead() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let held = HeldRead(equipmentFixture(equipped: true))
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in await held.get() })
        let task = Task { await model.refresh() }
        try await held.waitUntilCalled()
        model.cancelRefresh()
        await held.release()
        await task.value
        #expect(model.state == nil)
        #expect(!model.isLoading)
        #expect(WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root).state == nil)
    }

    @Test("A replacement same-account read stays current after the older equipped result completes")
    func newerReadWinsAndSurvivesRelaunch() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let reads = ReplacingEquipmentRead()
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in await reads.get() })
        let old = Task { await model.refresh() }
        try await reads.waitUntilFirstRead()
        await model.refresh()
        #expect(model.state == equipmentFixture(equipped: false))
        await reads.releaseFirst()
        await old.value
        #expect(model.state == equipmentFixture(equipped: false))
        #expect(model.equippedItems.isEmpty)
        let restored = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root)
        #expect(restored.state == equipmentFixture(equipped: false))
    }

    @Test("Malformed ownership and catalog effects cannot replace the last successful equipment state")
    func malformedPayloadPreservesSavedFacts() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let item = equipmentFixture(equipped: true).items[0]
        let changedEffect = EquipmentItemDefinition(id: item.item.id, name: item.item.name, lore: item.item.lore,
            slot: item.item.slot, rarity: item.item.rarity, assetName: item.item.assetName,
            xpBoosts: [.init(skill: .chest, exerciseTag: "barbell", multiplierNumerator: 200, multiplierDenominator: 0)])
        let invalid: [EquipmentStatePayload] = [
            .init(items: [item, item]),
            .init(items: [.init(item: item.item, sourceWorkoutID: " ", acquiredAt: item.acquiredAt, isEquipped: true)]),
            .init(items: [.init(item: item.item, sourceWorkoutID: item.sourceWorkoutID,
                               acquiredAt: Date(timeIntervalSince1970: .infinity), isEquipped: true)]),
            .init(items: [.init(item: changedEffect, sourceWorkoutID: item.sourceWorkoutID,
                               acquiredAt: item.acquiredAt, isEquipped: true)])
        ]
        let values = EquipmentReadSequence([equipmentFixture(equipped: true)] + invalid)
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in await values.next() })
        await model.refresh()
        for _ in invalid {
            await model.refresh()
            #expect(model.state == equipmentFixture(equipped: true))
            #expect(model.failure == .invalidResponse)
            #expect(WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root).state == equipmentFixture(equipped: true))
        }
    }

    @Test("No successful response is distinguished from a genuinely empty inventory")
    func unavailableDoesNotClaimEmptyInventory() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let values = EquipmentReadSequence([.empty])
        let unavailable = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw SkillsAPIError.transport })
        await unavailable.refresh()
        #expect(!unavailable.hasLoadedOnce)
        #expect(unavailable.state == nil)
        #expect(unavailable.failure == .unavailable)
        let empty = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in await values.next() })
        await empty.refresh()
        #expect(empty.hasLoadedOnce)
        #expect(empty.state == .empty)
        #expect(empty.failure == nil)
    }

    @Test("First gear demand reads through the existing hub and joins its later cadence")
    func firstDemandUsesSharedHubCadence() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let recorder = EquipmentRequestRecorder()
        let equipment = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { url, key in await recorder.record(url, key); return equipmentFixture(equipped: true) })
        let coordinator = WatchNotificationCoordinator(center: WatchNotificationCenterFake(state: .denied),
            application: WatchRemoteApplicationFake(), haptics: WatchHapticFake(),
            installation: .init(platform: .watchos, storage: WatchMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "test", receiptStorage: .memory())
        let api = WatchOutcomeAPIFake()
        coordinator.configure(settings: fixture.settings, clientFactory: { _, _, _ in api }, retryImmediately: false)
        let payload = SkillsPayload(skills: Skill.allCases.map {
            .init(skill: $0.rawValue, displayName: $0.displayName, level: 1, earnedXP: 0,
                  grantedXP: 0, totalXP: 0, xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: 0), progress: 0)
        }, totalLevel: 15)
        let page = try APIJSONCoding.decode(WorkoutOutcomeListPayload.self,
            from: Data(#"{"schemaVersion":1,"items":[],"outcomes":[],"unseenCount":0,"hasMore":false}"#.utf8))
        let hub = WatchWorkoutHub(settings: fixture.settings, notifications: coordinator,
            skills: .init(settings: fixture.settings, cache: .skills(rootURL: fixture.root),
                          request: { _, _ in payload }),
            history: .init(settings: fixture.settings, cache: .history(rootURL: fixture.root),
                           request: { _, _ in .init(workouts: []) }),
            source: .init(settings: fixture.settings, cache: .syncStatus(rootURL: fixture.root),
                          validate: ReadPayloadValidation.syncStatus,
                          request: { _, _ in .init(configured: false) }),
            results: .init(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in page }),
            equipment: equipment, sleep: { _ in try await Task.sleep(for: .seconds(60)) })
        hub.setActive(true)
        defer { hub.setActive(false) }
        await hub.refresh()
        #expect(await recorder.values().isEmpty)
        await hub.refreshEquipment()
        #expect(equipment.state == equipmentFixture(equipped: true))
        #expect(await recorder.values().count == 1)
        await hub.refresh()
        #expect(await recorder.values().count == 2)
        hub.setActive(false)
        await hub.refreshEquipment()
        #expect(await recorder.values().count == 2)
    }

    @Test("Export actual server-backed item presentation for small and wide Watch review")
    func exportEquipmentPresentation() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            now: { Date(timeIntervalSince1970: 1_800_000_000) },
            request: { _, _ in equipmentFixture(equipped: true) })
        await model.refresh()
        let bag = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in
            .init(stacks: [.init(itemID: "leather_hood", quantity: 2), .init(itemID: "road_amulet", quantity: 1)],
                  worn: [.init(slot: "head", itemID: "leather_hood"), .init(slot: "neck", itemID: "road_amulet")], coins: 0)
        })
        await bag.refresh()
        let item = try #require(model.item(copyID: equipmentFixtureCopyID))
        for (name, width): (String, CGFloat) in [("small", 162), ("wide", 198)] {
            try export(VStack(alignment: .leading, spacing: 8) {
                WatchWornPieces(model: model, bag: bag, gear: fixture.gear(model, bag), selected: .constant(.head), refresh: {})
            }, width: width, name: "watch-equipment-\(name).png")
            try export(WatchBagItemFacts(itemID: "leather_hood", spare: 1, isWorn: true),
                       width: width, name: "watch-bag-item-\(name).png")
            try export(WatchEquipmentItemFacts(item: item),
                       width: width, name: "watch-equipment-detail-\(name).png")
        }
    }

    private func export<Content: View>(_ content: Content, width: CGFloat, name: String) throws {
        // These are real production components with controlled catalog facts.
        // Native routes/scrolling and live account contents are separate proof.
        let renderer = ImageRenderer(content: content.padding(2).frame(width: width)
            .background(WatchWorkoutStyle.background).environment(\.colorScheme, .dark))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let directory = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let output = directory.appendingPathComponent(name)
        let destination = try #require(CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }
}

/// The Inventory page's 28 spaces (`sh-watch-inventory-grid`), asked of the real
/// screen over real reads: what each space holds, in the order it is drawn.
@MainActor
@Suite("Watch inventory at full capacity", .serialized)
struct WatchInventoryCapacityTests {
    @Test("Twenty-eight different things each have their own space, and a refresh moves none of them")
    func fullBagShowsEverything() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        // The phone's saved bag: the coins, every kind of stack and a clue scroll.
        // The Watch's own read then finds enough equipment to fill the rest.
        let stacks = ItemCatalog.all.filter { $0.ledgerSide && $0.slot == nil }.map { BagInventoryProjection.Row.id(for: $0.id) }
        let saved = [InventoryArrangement.currencyID] + stacks + [ClueScrollBag.idPrefix + "scroll"]
        var layout = InventoryArrangement()
        layout.reconcile(availableIDs: saved)
        fixture.settings.saveInventoryArrangement(layout)
        let copies = equipmentCopies(InventoryArrangement.capacity - saved.count)
        let owned = saved + copies.map(\.id)
        try #require(copies.count > 1 && Set(owned).count == 28)

        let reads = EquipmentReadSequence([.init(items: copies), .init(items: copies.reversed())])
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in await reads.next() })
        await model.refresh()
        let slots = inventory(model, fixture).slots
        #expect(slots.count == 28)
        #expect(slots.compactMap { $0 }.sorted() == owned.sorted())
        await model.refresh()
        #expect(inventory(model, fixture).slots == slots)
    }

    @Test("With no saved order the spaces fill by id, and what is left over is listed after them")
    func leftOverWithNoSavedOrder() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let copies = equipmentCopies(28)
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in .init(items: copies.reversed()) })
        #expect(inventory(model, fixture).overflow.isEmpty, "Before the first read nothing is known to be left over.")
        await model.refresh()
        let page = inventory(model, fixture)
        #expect(page.slots.compactMap { $0 } == [InventoryArrangement.currencyID] + copies.dropLast().map(\.id))
        #expect(page.overflow == copies.suffix(1).map(\.id))
    }

    /// The iPhone saves its order, so on most Watches every space is spoken for
    /// and the thing with no space is the newest find, wherever its id sorts.
    @Test("With all 28 spaces saved, a new find is listed after them wherever its id sorts")
    func leftOverWithAFullSavedOrder() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let copies = equipmentCopies(28)
        let find = copies[0], held = copies.dropFirst()
        var layout = InventoryArrangement()
        layout.reconcile(availableIDs: [InventoryArrangement.currencyID] + held.map(\.id))
        fixture.settings.saveInventoryArrangement(layout)
        let reads = EquipmentReadSequence([.init(items: Array(held)), .init(items: copies)])
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in await reads.next() })
        await model.refresh()
        let slots = inventory(model, fixture).slots
        try #require(slots.compactMap { $0 }.count == 28)
        #expect(inventory(model, fixture).overflow.isEmpty)
        await model.refresh()
        #expect(inventory(model, fixture).slots == slots)
        #expect(inventory(model, fixture).overflow == [find.id])
    }

    /// Lamps, potions and fragments are stacks, which only the bag's own read
    /// knows about. Two are held here, and the saved order has a space for one.
    @Test("A stack with no space is listed after them too, and one that has a space is not listed twice")
    func leftOverStack() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let copies = equipmentCopies(27)
        var layout = InventoryArrangement()
        layout.reconcile(availableIDs: [InventoryArrangement.currencyID, "bag:bonus_xp_potion"] + copies.dropLast().map(\.id))
        fixture.settings.saveInventoryArrangement(layout)
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in .init(items: copies) })
        let bag = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in .init(stacks: [.init(itemID: "lamp_lesser", quantity: 2), .init(itemID: "bonus_xp_potion", quantity: 1)],
                                     worn: [], coins: 0) })
        await model.refresh()
        try #require(inventory(model, fixture, bag: bag).slots.compactMap { $0 }.count == 28)
        #expect(inventory(model, fixture, bag: bag).overflow == copies.suffix(1).map(\.id))
        await bag.refresh()
        #expect(inventory(model, fixture, bag: bag).overflow == copies.suffix(1).map(\.id) + ["bag:lamp_lesser"])
    }

    /// The iPhone may be at home: a lamp from a box opened here cannot wait for its Inventory to be opened.
    @Test("What this Watch brought in has a space at once, before the iPhone has given it one")
    func aNewStackHasASpaceWithoutTheIPhone() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let copy = equipmentCopies(1)[0]
        var layout = InventoryArrangement()
        layout.reconcile(availableIDs: [InventoryArrangement.currencyID, copy.id, "bag:bread"])
        fixture.settings.saveInventoryArrangement(layout)
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in .init(items: [copy]) })
        let bag = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in
            .init(stacks: [.init(itemID: "bread", quantity: 1), .init(itemID: "lamp_standard", quantity: 1),
                           .init(itemID: "leather_hood", quantity: 1)], worn: [], coins: 0)
        })
        await model.refresh()
        await bag.refresh()
        let page = inventory(model, fixture, bag: bag)
        #expect(Array(page.slots.prefix(6)) == ["kinetics", copy.id, "bag:bread", "bag:lamp_standard", "bag:leather_hood", nil])
        #expect(page.overflow.isEmpty)
        #expect(fixture.settings.inventoryArrangement == layout, "Only a move is saved. Looking at the page is not one.")

        // The other spaces stay as they were drawn when something is moved.
        page.move(copy.id, to: 5)
        #expect(Array(inventory(model, fixture, bag: bag).slots.prefix(6))
            == ["kinetics", nil, "bag:bread", "bag:lamp_standard", "bag:leather_hood", copy.id])
    }

    @Test("A tap opens whatever a space holds, and nothing only where there is nothing")
    func everythingHeldOpens() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let copy = equipmentCopies(1)[0]
        // Everything a bag can hold: not the retired coins, nor the Barbell, which has a record of its own.
        let held = ItemCatalog.all.filter { $0.id != ItemCatalog.coins && $0.id.rawValue != EquipmentItemID.ironboundBarbell.rawValue }
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in .init(items: [copy]) })
        let bag = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in .init(stacks: held.map { .init(itemID: $0.id, quantity: 1) }, worn: [], coins: 0) })
        await model.refresh()
        #expect(inventory(model, fixture, bag: bag).opening(for: "bag:lamp_lesser") == .stack("lamp_lesser"),
                "There is nothing to rub until the Watch has read the stack.")
        await bag.refresh()
        let page = inventory(model, fixture, bag: bag)
        #expect(page.opening(for: nil) == nil)
        #expect(page.opening(for: "clue:abc") == nil, "A clue scroll has a link of its own.")
        #expect(page.opening(for: "ironbound_barbell@unread") == nil)
        #expect(page.opening(for: InventoryArrangement.currencyID) == .kinetics)
        #expect(page.opening(for: copy.id) == .equipment(copy.id))
        for item in held {
            let expected = LampGrade(itemID: item.id).map(WatchInventoryOpening.lamp) ?? .stack(item.id)
            #expect(page.opening(for: BagInventoryProjection.Row.id(for: item.id)) == expected, "\(item.name)")
        }
    }

    @Test("A stack that is used up or worn leaves its space once the bag has answered without it, and the rest stay put")
    func goneStacksLeaveTheirSpaces() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        var arrangement = InventoryArrangement()
        arrangement.reconcile(availableIDs: ["bag:lamp_lesser", "bag:leather_hood", "bag:bread", "clue:abc"])
        fixture.settings.saveInventoryArrangement(arrangement)
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in .empty })
        let bag = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in
            .init(stacks: [.init(itemID: "leather_hood", quantity: 1), .init(itemID: "bread", quantity: 2)],
                  worn: [.init(slot: "head", itemID: "leather_hood")], coins: 0)
        })
        await model.refresh()
        let saved: [String?] = ["bag:lamp_lesser", "bag:leather_hood", "bag:bread", "clue:abc", "kinetics"]
        #expect(inventory(model, fixture, bag: bag).slots.prefix(5) == saved[...])
        await bag.refresh()
        #expect(Array(inventory(model, fixture, bag: bag).slots.prefix(5)) == [nil, nil, "bag:bread", "clue:abc", "kinetics"])

        let relaunched = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw SkillsAPIError.transport })
        await relaunched.refresh()
        try #require(relaunched.hasLoadedOnce)
        #expect(inventory(model, fixture, bag: relaunched).slots.prefix(5) == saved[...],
                "A copy from an earlier launch does not say that anything is gone.")
    }

    /// The lamp may have been the last one, and since the Watch sends its own rubs no other device knows of this one.
    @Test("A rub the player has not heard the end of has a way back, also after a restart and with no lamp left")
    func aRubThatWaitsHasAWayBack() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in .empty })
        let bag = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in .init(stacks: [], worn: [], coins: 0) })
        await model.refresh()
        await bag.refresh()
        let first = WatchLampRitualStore(settings: fixture.settings, defaults: fixture.defaults) { _ in .unanswered }
        #expect(inventory(model, fixture, bag: bag, lamps: first).lampResult == nil)
        await first.rub(grade: .greater, skill: .back)

        let relaunched = WatchLampRitualStore(settings: fixture.settings, defaults: fixture.defaults) { request in
            .done(.init(requestID: request.requestID, itemID: request.itemID, skill: request.skill, quantity: 1, xpByLamp: [90],
                        levelBefore: 9, levelAfter: 9, bag: .init(stacks: [], worn: [], coins: 0), duplicate: true))
        }
        let page = inventory(model, fixture, bag: bag, lamps: relaunched)
        try #require(!page.slots.contains("bag:lamp_greater") && page.overflow.isEmpty)
        #expect(page.lampResult == .lamp(.greater))

        // Its answer came after the page was left, so that has still to be shown.
        await relaunched.checkResult()
        #expect(page.lampResult == .lamp(.greater))
        relaunched.outcomeWasRead()
        #expect(page.lampResult == nil)
    }

    @Test("The way back to a rub does not say that a lamp is being rubbed while it only asks about the last one")
    func theWayBackSaysWhatIsGoingOn() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in .empty })
        var answers: [CheckedContinuation<WatchActionResult<LampSpendResponse, LampSpendRefusal>, Never>] = []
        let lamps = WatchLampRitualStore(settings: fixture.settings, defaults: fixture.defaults) { _ in
            await withCheckedContinuation { answers.append($0) }
        }
        let page = inventory(model, fixture, lamps: lamps)
        let rubbing = Task { await lamps.rub(grade: .greater, skill: .back) }
        while answers.isEmpty { await Task.yield() }
        #expect(page.lampResultTitle == LampRitualCopy.rubbing)
        answers[0].resume(returning: .unanswered)
        await rubbing.value
        #expect(page.lampResultTitle == LampRitualCopy.checkResult)
        let checking = Task { await lamps.checkResult() }
        while answers.count < 2 { await Task.yield() }
        #expect(page.lampResultTitle == LampRitualCopy.checking)
        answers[1].resume(returning: .unanswered)
        await checking.value
    }

    @Test("The page says that it is reading, or what went wrong, until all it shows is in")
    func saysHowItsReadsWent() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in .empty })
        let away = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw SkillsAPIError.transport })
        let page = inventory(model, fixture, bag: away)
        #expect(page.readNote == "Reading inventory…")
        await model.refresh()
        #expect(page.readNote == "Reading inventory…", "The bag is not in yet.")
        await away.refresh()
        #expect(page.readNote == WatchReadFailure.unavailable.message)
        let bag = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in .init(stacks: [], worn: [], coins: 0) })
        await bag.refresh()
        #expect(inventory(model, fixture, bag: bag).readNote == nil)

        let other = EquipmentReadFixture()
        defer { other.clean() }
        let noRecord = WatchEquipmentReadModel(settings: other.settings, rootURL: other.root,
            request: { _, _ in throw SkillsAPIError.transport })
        let bagFirst = inventory(noRecord, other, bag: bag)
        #expect(bagFirst.readNote == "Reading inventory…", "The equipment is not in yet.")
        await noRecord.refresh()
        #expect(bagFirst.readNote == WatchReadFailure.unavailable.message)

        // The coins come with the skills, and the spaces wait for them.
        let skills = SkillGridViewModel(settings: fixture.settings,
            cache: .init(kind: "skills", rootURL: fixture.root, validate: ReadPayloadValidation.skills),
            request: { _, _ in throw SkillsAPIError.transport })
        let coinless = inventory(model, fixture, bag: bag, skills: skills)
        #expect(coinless.readNote == "Reading inventory…")
        await skills.refresh()
        let failure = try #require(skills.errorMessage)
        #expect(coinless.readNote == failure)
    }

    private func inventory(_ model: WatchEquipmentReadModel, _ fixture: EquipmentReadFixture,
                           bag: WatchBagReadModel? = nil, skills: SkillGridViewModel? = nil,
                           lamps: WatchLampRitualStore? = nil) -> WatchInventoryScreen {
        let bag = bag ?? .init(settings: fixture.settings, rootURL: fixture.root)
        return WatchInventoryScreen(model: model, skills: skills ?? .preview(kineticsBalance: 250), settings: fixture.settings,
            bag: bag, gear: fixture.gear(model, bag),
            lampRitual: lamps ?? .init(settings: fixture.settings, defaults: fixture.defaults) { _ in .unanswered }, refresh: {})
    }

    /// The catalogue has one piece of equipment, so different owned items are
    /// different copies of it, each with the workout that found it.
    private func equipmentCopies(_ count: Int) -> [OwnedEquipmentItemPayload] {
        (0..<count).map { index in
            OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell,
                sourceWorkoutID: "workout-\(10 + index)",
                acquiredAt: Date(timeIntervalSince1970: 1_799_000_000 - Double(index)), isEquipped: false)
        }
    }
}

/// The Equipment page (`sh-watch-inventory-grid`), asked of its real view over real
/// reads. The Barbell has a record of its own; every other worn piece is the bag's.
@MainActor
@Suite("Watch equipment page", .serialized)
struct WatchWornPiecesTests {
    @Test("Each worn piece is in its own slot, and one the page has no slot for is listed beside them")
    func wornPiecesShow() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let page = wornPieces(fixture, worn: [("head", "leather_hood"), ("neck", "road_amulet"), ("ring", "lotus_band")])
        await page.model.refresh()
        await page.bag.refresh()
        #expect(page.loadout.bySlot[.head] == .bagItem("leather_hood"))
        #expect(page.loadout.bySlot[.weapon] == .barbell(equipmentFixture(equipped: true).items[0]))
        #expect(page.loadout.bySlot[.body] == nil)
        #expect(page.besideTheRails == [.neck, .ring])
        #expect(page.portrait == .ironbound)
    }

    @Test("A slot is only called empty once both reads have come in")
    func emptyNeedsBothReads() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let page = wornPieces(fixture, worn: [])
        #expect(!page.knowsEverySlot)
        await page.model.refresh()
        #expect(!page.knowsEverySlot)
        await page.bag.refresh()
        #expect(page.knowsEverySlot)

        let other = EquipmentReadFixture()
        defer { other.clean() }
        let bagFirst = wornPieces(other, worn: [])
        await bagFirst.bag.refresh()
        #expect(!bagFirst.knowsEverySlot, "The Barbell's record is not in yet.")
    }

    @Test("The page says that the bag could not be read, once, when only that read failed")
    func saysThatTheBagWasNotRead() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in equipmentFixture(equipped: true) })
        let bag = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw SkillsAPIError.transport })
        await model.refresh()
        await bag.refresh()
        #expect(WatchEquipmentScreen(model: model, bag: bag, gear: fixture.gear(model, bag), refresh: {}).bagNote == WatchReadFailure.unavailable.message)
        let away = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw SkillsAPIError.transport })
        await away.refresh()
        #expect(WatchEquipmentScreen(model: away, bag: bag, gear: fixture.gear(away, bag), refresh: {}).bagNote == nil, "The page says it already.")
    }

    /// The server takes the Barbell off when a weapon from the bag goes on, so
    /// a record that still says it is worn is an old one.
    @Test("With a weapon from the bag in hand, the picture no longer holds the mace")
    func bagWeaponReplacesTheMace() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let page = wornPieces(fixture, worn: [("weapon", "moor_cudgel")])
        await page.model.refresh()
        #expect(page.portrait == .ironbound)
        await page.bag.refresh()
        #expect(page.loadout.bySlot[.weapon] == .bagItem("moor_cudgel"))
        #expect(page.portrait == .unarmed)
    }

    @Test("Something from the bag says how many are held, whether it is worn and what wearing it does")
    func bagItemFacts() {
        #expect(WatchBagItemFacts(itemID: "bread", spare: 3, isWorn: false).holdingText == "3 in inventory")
        #expect(WatchBagItemFacts(itemID: "bread", spare: 3, isWorn: false).facts.isEmpty)
        let hood = WatchBagItemFacts(itemID: "leather_hood", spare: 0, isWorn: true)
        #expect(hood.holdingText == "Equipped")
        #expect(hood.facts.contains("+3 defence") && hood.facts.contains("Head slot"))
        #expect(!hood.facts.contains { $0.contains("XP") }, "The server has not said that outfits count.")
        #expect(WatchBagItemFacts(itemID: "leather_hood", spare: 0, isWorn: true, outfitsCount: true).facts.first == "+8% XP from every lift")
        #expect(WatchBagItemFacts(itemID: "creatine_shake", spare: 1, isWorn: false).drink == nil)
        #expect(WatchBagItemFacts(itemID: "creatine_shake", spare: 1, isWorn: false, mixingAvailable: true).drink
            == ItemDrinking.fact(for: "creatine_shake"))
        #expect(WatchBagItemFacts(itemID: "leather_hood", spare: 2, isWorn: true).holdingText == "Equipped · 2 more in inventory")
        #expect(hood.examine == ItemExamine.text(for: "leather_hood"))
        // The words for an item with none of its own say where it is, which is wrong of one that is only worn.
        #expect(WatchBagItemFacts(itemID: "coins", spare: 0, isWorn: true).examine == nil)
        #expect(WatchBagItemFacts(itemID: "coins", spare: 2, isWorn: true).examine == "Stored in your inventory.")
        #expect(WatchBagItemFacts(itemID: "roadwarden_boots", spare: 0, isWorn: true).examine == ItemExamine.text(for: "roadwarden_boots"))
    }

    private func wornPieces(_ fixture: EquipmentReadFixture, worn: [(slot: String, itemID: String)]) -> WatchWornPieces {
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in equipmentFixture(equipped: true) })
        let bag = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in
            .init(stacks: worn.map { .init(itemID: ItemID(rawValue: $0.itemID), quantity: 1) },
                  worn: worn.map { .init(slot: $0.slot, itemID: $0.itemID) }, coins: 0)
        })
        return WatchWornPieces(model: model, bag: bag, gear: fixture.gear(model, bag), selected: .constant(.weapon), refresh: {})
    }
}

/// `WatchBagReadModel` (`sh-watch-bag-stack-art`): the read `WatchBagArt` needs
/// for a stack's held count. A thin wrapper over the same `WatchScopedRead`
/// `WatchEquipmentReadModel` uses, so this covers its own validation and the
/// hub's demand-gated cadence rather than re-proving `WatchScopedRead` itself
/// (already exercised above).
@MainActor
@Suite("Watch bag reads", .serialized)
struct WatchBagReadTests {
    @Test("A held stack's quantity resolves after refresh; an item never held resolves to nil, never zero")
    func quantityResolvesAfterRefresh() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let model = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in .init(stacks: [.init(itemID: "lamp_lesser", quantity: 3)], worn: [], coins: 0) })
        #expect(!model.hasLoadedOnce)
        #expect(model.quantity(for: "lamp_lesser") == nil)
        await model.refresh()
        #expect(model.hasLoadedOnce)
        #expect(model.quantity(for: "lamp_lesser") == 3)
        #expect(model.quantity(for: "lamp_standard") == nil)
    }

    @Test("Only an answer asked for since a page opened can tell it that something is gone, and then for good")
    func onlyAnAnswerSinceCanSayGone() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let held = HeldRead(BagPayload(stacks: [], worn: [], coins: 0))
        let bag = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in await held.get() })
        for visit in ["first", "second"] {
            let opened = Date()
            #expect(!bag.hasAnswered(since: opened), "An answer from before knows nothing of the \(visit) visit.")
            for lowersTheWrist in [true, false] {
                let reading = Task { await bag.refresh() }
                try await held.waitUntilCalled()
                #expect(!bag.hasAnswered(since: opened))
                if lowersTheWrist { bag.cancelRefresh() }
                await held.release()
                await reading.value
                #expect(bag.hasAnswered(since: opened) == !lowersTheWrist)
            }
            let again = Task { await bag.refresh() }
            try await held.waitUntilCalled()
            #expect(bag.hasAnswered(since: opened), "Asking again takes nothing back.")
            await held.release()
            await again.value
        }
        let away = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw SkillsAPIError.transport })
        #expect(away.hasLoadedOnce && !away.hasAnswered(since: .distantPast), "A copy from an earlier launch says nothing about now.")
        await away.refresh()
        #expect(away.hasLoadedOnce && !away.hasAnswered(since: .distantPast))

        let once = AnswersOnce()
        let dropped = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in try await once.get() })
        await dropped.refresh()
        #expect(dropped.hasAnswered(since: .distantPast))
        let opened = Date()
        await dropped.refresh()
        #expect(dropped.failure != nil && !dropped.hasAnswered(since: opened))
    }

    @Test("A bag read counts from the moment it was asked for, and one that is cut short does not count")
    func saysWhenItsReadBegan() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let held = HeldRead(BagPayload(stacks: [], worn: [], coins: 0))
        let bag = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in await held.get() })
        #expect(bag.lastSuccessfulReadStartedAt == nil)
        var began = Date.distantPast
        for lowersTheWrist in [false, true, false] {
            let reading = Task { await bag.refresh() }
            try await held.waitUntilCalled()
            let asked = Date()
            if lowersTheWrist { bag.cancelRefresh() }
            await held.release()
            await reading.value
            let latest = try #require(bag.lastSuccessfulReadStartedAt)
            #expect(lowersTheWrist ? latest == began : latest > began && latest <= asked)
            began = latest
        }
        let relaunched = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw SkillsAPIError.transport })
        #expect(relaunched.hasLoadedOnce && relaunched.lastSuccessfulReadStartedAt == nil)
    }

    @Test("A late bag or skills reply cannot reverse the outfit when the Watch restarts offline")
    func outfitAfterOfflineRelaunch() async throws {
        for slowBag in [true, false] {
            let fixture = EquipmentReadFixture()
            defer { fixture.clean() }
            let held = HeldRead(())
            let cache = ReadSnapshotCache<SkillsPayload>.skills(rootURL: fixture.root)
            let skills = SkillGridViewModel(settings: fixture.settings, cache: cache, request: { _, _ in
                if !slowBag { await held.get() }
                return .init(skills: [], totalLevel: 1, worn: [])
            })
            let bag = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in
                if slowBag { await held.get() }
                return .init(stacks: [.init(itemID: "wayfarer_boots", quantity: 1)],
                             worn: [.init(slot: "feet", itemID: "wayfarer_boots")], coins: 0)
            })
            let earlier = Task {
                if slowBag { await bag.refresh() } else { await skills.refresh() }
            }
            try await held.waitUntilCalled()
            if slowBag { await skills.refresh() } else { await bag.refresh() }
            await held.release()
            await earlier.value
            let expected: [WornSlot: ItemID] = slowBag ? [:] : [.feet: "wayfarer_boots"]
            #expect(skills.ownBody(bag: bag.wardrobeOutfit)?.worn == expected)

            let offlineSkills = SkillGridViewModel(settings: fixture.settings, cache: cache)
            let offlineBag = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root)
            #expect(offlineBag.wardrobeOutfit != nil)
            #expect(!offlineBag.hasAnswered(since: .distantPast))
            #expect(offlineSkills.ownBody(bag: offlineBag.wardrobeOutfit)?.worn == expected)
            fixture.configure(host: "b")
            #expect(offlineBag.wardrobeOutfit == nil)
            #expect(offlineSkills.ownBody(bag: offlineBag.wardrobeOutfit) == nil)
        }
    }

    @Test("A successful bag read survives offline reconstruction")
    func cacheSurvivesOfflineRelaunch() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let model = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in .init(stacks: [.init(itemID: "fragment_iron_frame", quantity: 2)], worn: [], coins: 0) })
        await model.refresh()
        let restored = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw SkillsAPIError.transport })
        #expect(restored.quantity(for: "fragment_iron_frame") == 2)
        await restored.refresh()
        #expect(restored.quantity(for: "fragment_iron_frame") == 2)
    }

    @Test("A malformed bag payload (a duplicated item id) cannot replace the last successful stacks")
    func malformedPayloadPreservesSavedFacts() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let values = EquipmentBagSequence([
            .init(stacks: [.init(itemID: "lamp_lesser", quantity: 1)], worn: [], coins: 0),
            .init(stacks: [.init(itemID: "lamp_lesser", quantity: 1), .init(itemID: "lamp_lesser", quantity: 1)], worn: [], coins: 0)
        ])
        let model = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in await values.next() })
        await model.refresh()
        #expect(model.quantity(for: "lamp_lesser") == 1)
        await model.refresh()
        #expect(model.quantity(for: "lamp_lesser") == 1)
    }

    @Test("Inventory's bag demand reads through the existing hub and joins equipment's own cadence")
    func inventoryDemandRefreshesBagAlongsideEquipment() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let equipmentRecorder = EquipmentRequestRecorder()
        let bagRecorder = EquipmentRequestRecorder()
        let equipment = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { url, key in await equipmentRecorder.record(url, key); return equipmentFixture(equipped: true) })
        let bag = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { url, key in await bagRecorder.record(url, key); return .empty })
        let coordinator = WatchNotificationCoordinator(center: WatchNotificationCenterFake(state: .denied),
            application: WatchRemoteApplicationFake(), haptics: WatchHapticFake(),
            installation: .init(platform: .watchos, storage: WatchMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "test", receiptStorage: .memory())
        let api = WatchOutcomeAPIFake()
        coordinator.configure(settings: fixture.settings, clientFactory: { _, _, _ in api }, retryImmediately: false)
        let payload = SkillsPayload(skills: Skill.allCases.map {
            .init(skill: $0.rawValue, displayName: $0.displayName, level: 1, earnedXP: 0,
                  grantedXP: 0, totalXP: 0, xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: 0), progress: 0)
        }, totalLevel: 15)
        let page = try APIJSONCoding.decode(WorkoutOutcomeListPayload.self,
            from: Data(#"{"schemaVersion":1,"items":[],"outcomes":[],"unseenCount":0,"hasMore":false}"#.utf8))
        let hub = WatchWorkoutHub(settings: fixture.settings, notifications: coordinator,
            skills: .init(settings: fixture.settings, cache: .skills(rootURL: fixture.root),
                          request: { _, _ in payload }),
            history: .init(settings: fixture.settings, cache: .history(rootURL: fixture.root),
                           request: { _, _ in .init(workouts: []) }),
            source: .init(settings: fixture.settings, cache: .syncStatus(rootURL: fixture.root),
                          validate: ReadPayloadValidation.syncStatus,
                          request: { _, _ in .init(configured: false) }),
            results: .init(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in page }),
            equipment: equipment, bag: bag, sleep: { _ in try await Task.sleep(for: .seconds(60)) })
        hub.setActive(true)
        defer { hub.setActive(false) }
        await hub.refresh()
        #expect(await bagRecorder.values().isEmpty)
        await hub.refreshEquipment()
        #expect(await equipmentRecorder.values().count == 1)
        #expect(await bagRecorder.values().count == 1)
    }
}

private actor EquipmentBagSequence {
    private var values: [BagPayload]
    init(_ values: [BagPayload]) { self.values = values }
    func next() -> BagPayload { values.removeFirst() }
}

private actor AnswersOnce {
    private var hasAnswered = false
    func get() throws -> BagPayload {
        defer { hasAnswered = true }
        if hasAnswered { throw SkillsAPIError.transport }
        return .init(stacks: [], worn: [], coins: 0)
    }
}

@MainActor
private struct EquipmentReadFixture {
    let settings: ConnectionSettings
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let suite = "watch-equipment-\(UUID().uuidString)"
    var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    init() {
        settings = ConnectionSettings(defaults: UserDefaults(suiteName: suite)!,
            activatesConnectivity: false, loadsStoredValues: false, bundledCredentials: { _ in nil })
        configure(host: "a")
    }
    func configure(host: String) {
        // Exercise the read/hub boundary without writing a test profile to Keychain.
        settings.serverURLString = "https://equipment-\(host).invalid"
        settings.readKey = "equipment-read-\(host)"
        settings.notificationWriteKey = ""
    }
    /// Only so that a page can be made: nothing here taps its button.
    @MainActor func gear(_ model: WatchEquipmentReadModel, _ bag: WatchBagReadModel) -> WatchGearStore {
        .init(settings: settings, actions: .init(settings: settings), equipment: model, bag: bag)
    }
    func clean() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }
}

private let equipmentFixtureCopyID = "\(EquipmentItemID.ironboundBarbell.rawValue)@equipment-workout"

private func equipmentFixture(equipped: Bool) -> EquipmentStatePayload {
    .init(items: [.init(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "equipment-workout",
        acquiredAt: Date(timeIntervalSince1970: 1_799_000_000), isEquipped: equipped)])
}

private actor EquipmentRequestRecorder {
    private var requests: [String] = []
    func record(_ url: URL, _ key: String) { requests.append(url.absoluteString + "|" + key) }
    func values() -> [String] { requests }
}

private actor EquipmentReadSequence {
    private var values: [EquipmentStatePayload]
    init(_ values: [EquipmentStatePayload]) { self.values = values }
    func next() -> EquipmentStatePayload { values.removeFirst() }
}

private actor HeldRead<Value: Sendable> {
    private let value: Value
    private var continuation: CheckedContinuation<Value, Never>?
    init(_ value: Value) { self.value = value }
    func get() async -> Value { await withCheckedContinuation { continuation = $0 } }
    func release() { continuation?.resume(returning: value); continuation = nil }
    func waitUntilCalled() async throws {
        let deadline = Date().addingTimeInterval(5)
        while continuation == nil && Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        try #require(continuation != nil)
    }
}

private actor ReplacingEquipmentRead {
    private var calls = 0
    private var continuation: CheckedContinuation<EquipmentStatePayload, Never>?
    func get() async -> EquipmentStatePayload {
        calls += 1
        if calls == 1 { return await withCheckedContinuation { continuation = $0 } }
        return equipmentFixture(equipped: false)
    }
    func releaseFirst() { continuation?.resume(returning: equipmentFixture(equipped: true)); continuation = nil }
    func waitUntilFirstRead() async throws {
        let deadline = Date().addingTimeInterval(5)
        while continuation == nil && Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        try #require(continuation != nil)
    }
}
