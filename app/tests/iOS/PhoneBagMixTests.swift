import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct PhoneBagMixTests {
    private actor Sender {
        var requests: [ItemMixRequest] = []
        func send(_ request: ItemMixRequest) throws -> ItemMixResponse {
            requests.append(request)
            if requests.count == 1 { throw SkillsAPIError.transport }
            return ItemMixResponse(bag: BagPayload(stacks: [.init(itemID: "creatine_shake", quantity: 1)], worn: [], coins: 0, mixingAvailable: true),
                recipeID: "mix_creatine", output: .init(itemID: "creatine_shake", quantity: 1), message: "Mixed.", duplicate: true)
        }
    }
    @Test("An uncertain mix survives reconstruction and retries the same request id")
    func durableRetry() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://mix.example.test"; settings.readKey = "account-a"; settings.appWriteKey = "write-a"
        let sender = Sender()
        let storage = ItemMixIntentStorage(directory: root.appendingPathComponent("intent"))
        let cache = ReadSnapshotCache<BagPayload>(kind: "mix", rootURL: root) { _ = try BagInventoryProjection.rows($0) }
        let fetch: PhoneBagStore.FetchBag = { _, _ in BagPayload(stacks: [.init(itemID: "creatine_salts", quantity: 1), .init(itemID: "whey_shake", quantity: 1)], worn: [], coins: 0, mixingAvailable: true) }
        let send: PhoneBagStore.MixItems = { _, _, _, request in try await sender.send(request) }
        let first = PhoneBagStore(settings: settings, cache: cache, fetchBag: fetch, mixItems: send, mixStorage: storage)
        await first.refresh()
        #expect(await first.mix("creatine_salts", with: "whey_shake") == nil)
        #expect(first.needsMixRecovery)
        let restored = PhoneBagStore(settings: settings, cache: cache, fetchBag: fetch, mixItems: send, mixStorage: storage)
        #expect(restored.needsMixRecovery)
        let reply = await restored.retryMix()
        #expect(reply?.duplicate == true)
        #expect(!restored.needsMixRecovery)
        let requests = await sender.requests
        #expect(requests.count == 2 && requests[0] == requests[1])
        #expect(restored.items == [.init(itemID: "creatine_shake", quantity: 1)])
        settings.readKey = "account-b"
        #expect(!restored.needsMixRecovery && restored.items.isEmpty)
    }
    private actor Gate {
        var entered = false
        var continuation: CheckedContinuation<Void, Never>?
        func wait() async { entered = true; await withCheckedContinuation { continuation = $0 } }
        func open() { continuation?.resume(); continuation = nil }
    }
    @Test("An old account's mix response cannot replace a newly selected account's bag")
    func staleAccountResponse() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://mix.example.test"; settings.readKey = "account-a"; settings.appWriteKey = "write-a"
        let cache = ReadSnapshotCache<BagPayload>(kind: "mix-race", rootURL: root) { _ = try BagInventoryProjection.rows($0) }
        let gate = Gate()
        let original = BagPayload(stacks: [.init(itemID: "whey_shake", quantity: 1), .init(itemID: "creatine_salts", quantity: 1)], worn: [], coins: 0, mixingAvailable: true)
        let store = PhoneBagStore(settings: settings, cache: cache, fetchBag: { _, key in
            key == "account-a" ? original : .empty
        }, mixItems: { _, _, _, _ in
            await gate.wait()
            return ItemMixResponse(bag: BagPayload(stacks: [.init(itemID: "creatine_shake", quantity: 1)], worn: [], coins: 0, mixingAvailable: true),
                recipeID: "mix_creatine", output: .init(itemID: "creatine_shake", quantity: 1), message: "Mixed.", duplicate: false)
        }, mixStorage: .init(directory: root.appendingPathComponent("intent")))
        await store.refresh()
        let pending = Task { await store.mix("creatine_salts", with: "whey_shake") }
        while !(await gate.entered) { await Task.yield() }
        settings.readKey = "account-b"
        await store.refresh()
        await gate.open()
        #expect(await pending.value == nil)
        #expect(store.items.isEmpty && !store.needsMixRecovery)
        settings.readKey = "account-a"
        await store.refresh()
        #expect(store.needsMixRecovery)
    }

    @Test("A Watch layout accepted during held mixing survives completion and keeps its freshness barrier",
          arguments: [false, true])
    func heldMixPreservesAcceptedWatchLayout(existingOutput: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "PhoneBagMixTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil }, phoneProfileWriter: { _ in 0 })
        #expect(settings.save(serverURLString: "https://mix.example.test", readKey: "account-a", appWriteKey: "write-a"))
        let watchContext = try #require(settings.savedWatchApplicationContext)
        let watchConfiguration = try #require(WatchConnectionTransfer.parse(watchContext))
        let generation = watchConfiguration.configuration.connectivityGeneration
        let original = BagPayload(stacks: [.init(itemID: "whey_shake", quantity: 1),
            .init(itemID: "creatine_salts", quantity: 1)]
            + (existingOutput ? [.init(itemID: "creatine_shake", quantity: 1)] : []),
            worn: [], coins: 0, mixingAvailable: true)
        var layout = InventoryArrangement()
        layout.reconcile(availableIDs: ["bag:whey_shake", "bag:creatine_salts", "weapon", "kinetics", "clue:held"]
            + (existingOutput ? ["bag:creatine_shake"] : []))
        settings.saveInventoryArrangement(layout)
        let gate = Gate()
        let cache = ReadSnapshotCache<BagPayload>(kind: "mix-layout", rootURL: root) { _ = try BagInventoryProjection.rows($0) }
        let store = PhoneBagStore(settings: settings, cache: cache, fetchBag: { _, _ in original },
            mixItems: { _, _, _, _ in
                await gate.wait()
                return ItemMixResponse(bag: BagPayload(stacks: [.init(itemID: "creatine_shake", quantity: existingOutput ? 2 : 1)],
                    worn: [], coins: 0, mixingAvailable: true), recipeID: "mix_creatine",
                    output: .init(itemID: "creatine_shake", quantity: 1), message: "Mixed.", duplicate: false)
            }, mixStorage: .init(directory: root.appendingPathComponent("intent")))
        await store.refresh()
        let readStarted = try #require(store.lastSuccessfulReadStartedAt)
        let pending = Task {
            if let reply = await store.mix("creatine_salts", with: "whey_shake") {
                settings.applyInventoryMixResult(reply)
            }
        }
        while !(await gate.entered) { await Task.yield() }
        layout.move("bag:whey_shake", to: 17)
        layout.move("weapon", to: 0)
        layout.move("kinetics", to: 21)
        layout.move("clue:held", to: 22)
        if existingOutput { layout.move("bag:creatine_shake", to: 26) }
        let accepted = InventoryArrangementTransfer(revision: settings.inventoryTransfer.revision + 1,
            arrangement: layout, writer: .watch)
        #expect(settings.applyInventoryTransferFromWatch(.init(scope: ReadRequestIdentity.current(settings).scope,
            companionGeneration: generation, inventory: accepted)))
        let barrier = try #require(settings.inventoryCompanionAcceptedAt)
        await gate.open()
        await pending.value
        let result = settings.inventoryArrangement
        #expect(result.slots[existingOutput ? 26 : 17] == "bag:creatine_shake")
        #expect(result.slots[0] == "weapon")
        #expect(result.slots[21] == "kinetics")
        #expect(result.slots[22] == "clue:held")
        #expect(!result.slots.contains("bag:whey_shake") && !result.slots.contains("bag:creatine_salts"))
        #expect(settings.inventoryTransfer.revision == accepted.revision + 1)
        #expect(settings.inventoryTransfer.writer == .phone)
        #expect(settings.inventoryCompanionAcceptedAt == barrier)
        #expect(!InventoryReadFreshness.canReconcile(companionAcceptedAt: barrier,
            equipmentReadStartedAt: readStarted, skillsReadStartedAt: readStarted))
        let restored = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil })
        restored.serverURLString = settings.serverURLString; restored.readKey = settings.readKey
        #expect(restored.inventoryArrangement == result)
        #expect(restored.inventoryCompanionAcceptedAt == barrier)
    }

    @Test("An intent save failure prevents transport and an inactive store creates no intent")
    func persistBeforeTransport() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let blocker = root.appendingPathComponent("not-a-directory")
        try Data("fixture".utf8).write(to: blocker)
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://mix.example.test"; settings.readKey = "account-a"; settings.appWriteKey = "write-a"
        let sender = Sender()
        let cache = ReadSnapshotCache<BagPayload>(kind: "mix-save", rootURL: root) { _ = try BagInventoryProjection.rows($0) }
        let store = PhoneBagStore(settings: settings, cache: cache, fetchBag: { _, _ in BagPayload(stacks: [], worn: [], coins: 0, mixingAvailable: true) },
            mixItems: { _, _, _, request in try await sender.send(request) }, mixStorage: .init(directory: blocker))
        await store.refresh()
        #expect(await store.mix("creatine_salts", with: "whey_shake") == nil)
        #expect(await sender.requests.isEmpty)
        #expect(!store.needsMixRecovery)
        store.setActive(false)
        #expect(await store.mix("creatine_salts", with: "whey_shake") == nil)
        #expect(!store.needsMixRecovery)
    }

    /// The bag for the drinking tests below: a creatine shake to drink, and the two halves of a mix.
    private nonisolated static func drinkingBag(shakes: Int, waiting: [ItemID] = []) -> BagPayload {
        BagPayload(stacks: [.init(itemID: "creatine_shake", quantity: shakes), .init(itemID: "whey_shake", quantity: 1),
                            .init(itemID: "whey_lump", quantity: 1)],
                   worn: [], coins: 0, mixingAvailable: true, waitingDrinks: waiting)
    }
    private func drinkingStore(in root: URL, fetchBag: @escaping PhoneBagStore.FetchBag,
                               mixItems: PhoneBagStore.MixItems? = nil, drinkItem: PhoneBagStore.DrinkItem? = nil) -> PhoneBagStore {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://drink.example.test"; settings.readKey = "account-a"; settings.appWriteKey = "write-a"
        return PhoneBagStore(settings: settings,
            cache: ReadSnapshotCache<BagPayload>(kind: "drink", rootURL: root) { _ = try BagInventoryProjection.rows($0) },
            fetchBag: fetchBag, mixItems: mixItems, drinkItem: drinkItem,
            mixStorage: .init(directory: root.appendingPathComponent("intent")))
    }
    private actor DrinkLog {
        var requests: [ItemDrinkRequest] = []
        func add(_ request: ItemDrinkRequest) -> Int { requests.append(request); return requests.count }
    }

    @Test("A drink answered after the player has left the app is settled, so their next one drinks another shake")
    func drinkAnsweredAfterLeaving() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let gate = Gate(), log = DrinkLog()
        let store = drinkingStore(in: root, fetchBag: { _, _ in Self.drinkingBag(shakes: 2) }, drinkItem: { _, _, _, request in
            if await log.add(request) == 1 { await gate.wait() }
            return ItemDrinkResponse(bag: Self.drinkingBag(shakes: 1, waiting: ["creatine_shake"]), itemID: request.itemID,
                                     message: "Gulp.", duplicate: false)
        })
        await store.refresh()
        let left = Task { await store.drink("creatine_shake") }
        while !(await gate.entered) { await Task.yield() }
        store.setActive(false)
        await gate.open()
        #expect(await left.value == nil)
        store.setActive(true)
        // The bag it comes back to shows nothing waiting: a workout has used the boost by now.
        await store.refresh()
        #expect(store.waitingDrinks.isEmpty)
        #expect(await store.drink("creatine_shake") == "Gulp.")
        let requests = await log.requests
        #expect(requests.count == 2 && requests[0].requestID != requests[1].requestID)
    }

    @Test("A lost answer keeps its request, unless the bag already shows that drink waiting", arguments: [false, true])
    func lostDrinkAnswer(landed: Bool) async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let log = DrinkLog()
        let store = drinkingStore(in: root, fetchBag: { _, _ in
            landed ? Self.drinkingBag(shakes: 1, waiting: ["creatine_shake"]) : Self.drinkingBag(shakes: 2)
        }, drinkItem: { _, _, _, request in
            _ = await log.add(request)
            throw SkillsAPIError.transport
        })
        let sentence = landed ? "Your next lifting XP is 10% higher." : ItemDrinking.unconfirmedMessage
        #expect(await store.drink("creatine_shake") == sentence)
        #expect(await store.drink("creatine_shake") == sentence)
        let requests = await log.requests
        #expect(requests.count == 2 && (requests[0] == requests[1]) == !landed)
    }

    @Test("A boost waiting in the last saved bag confirms no drink while the bag can't be read again")
    func lostDrinkAnswerAndLostRead() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let log = DrinkLog()
        let store = drinkingStore(in: root, fetchBag: { _, _ in
            guard await log.requests.isEmpty else { throw SkillsAPIError.transport }
            return Self.drinkingBag(shakes: 2, waiting: ["creatine_shake"])
        }, drinkItem: { _, _, _, request in
            _ = await log.add(request)
            throw SkillsAPIError.transport
        })
        await store.refresh()
        for _ in 0..<2 { #expect(await store.drink("creatine_shake") == ItemDrinking.unconfirmedMessage) }
        let requests = await log.requests
        #expect(store.waitingDrinks == ["creatine_shake"] && requests.count == 2 && requests[0] == requests[1])
    }

    @Test("Leaving the bag forgets a refused mix, so a waiting boost can be read, but not one still to be retried",
          arguments: [true, false])
    func leavingForgetsARefusedMix(refused: Bool) async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = drinkingStore(in: root, fetchBag: { _, _ in Self.drinkingBag(shakes: 1, waiting: ["creatine_shake"]) },
                                  mixItems: { _, _, _, _ in
            if refused { throw ItemMixRefusal(code: "missing_ingredients", message: "Your bag no longer holds both ingredients.") }
            throw SkillsAPIError.transport
        })
        await store.refresh()
        #expect(await store.mix("whey_shake", with: "whey_lump") == nil)
        let message = store.mixErrorMessage
        #expect(message != nil && store.needsMixRecovery == !refused)
        store.forgetMixRefusal()
        #expect(store.mixErrorMessage == (refused ? nil : message))
    }

    @Test("Leaving the bag keeps the reason mixing is off when a saved mix can't be read")
    func leavingKeepsAnUnreadableMix() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let fetch: PhoneBagStore.FetchBag = { _, _ in Self.drinkingBag(shakes: 1) }
        let first = drinkingStore(in: root, fetchBag: fetch, mixItems: { _, _, _, _ in throw SkillsAPIError.transport })
        await first.refresh()
        #expect(await first.mix("whey_shake", with: "whey_lump") == nil)
        for saved in try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("intent"), includingPropertiesForKeys: nil) {
            try Data("damaged".utf8).write(to: saved)
        }
        let restored = drinkingStore(in: root, fetchBag: fetch)
        let message = restored.mixErrorMessage
        #expect(message != nil && !restored.needsMixRecovery && !restored.mixingAvailable)
        restored.forgetMixRefusal()
        #expect(restored.mixErrorMessage == message)
    }

    @Test("The Use menu only exists for a recipe ingredient")
    func useMenu() throws {
        let rows = try #require(PhoneBagItemMenu.mixRows(for: "creatine_salts", isUpdating: false))
        #expect(rows.map(\.action) == [.use, .examine, .cancel])
        #expect(PhoneBagItemMenu.mixRows(for: "bread", isUpdating: false) == nil)
    }
}
