import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Equipment discovery", .serialized)
struct PhoneEquipmentDiscoveryTests {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func find(_ id: String = "evt_0123456789abcdef0123456789abcdef",
                      slot: ItemID? = nil, quantity: Int = 1) -> EquipmentDiscoveryPayload {
        .init(id: id, workoutID: "workout-1", item: ItemCatalog.item("road_amulet")!, rarity: .rare,
              acquiredAt: date, finalizedAt: date, seenAt: nil,
              quantityOwned: quantity, currentSlotItemID: slot,
              equipmentStateToken: slot == nil ? "token-a" : "token-b")
    }

    @Test("A find is celebrated on its first reveal only, however often it is reselected")
    func firstRevealOnly() {
        let store = EquipmentDiscoveryStore(settings: ConnectionSettings.preview())
        #expect(store.claimFirstReveal(of: "evt_a"))
        #expect(!store.claimFirstReveal(of: "evt_a"))
        #expect(store.claimFirstReveal(of: "evt_b"))
    }

    @Test("A paired Watch request is bound to the active read scope")
    func relayScope() {
        let request = EquipmentDiscoveryRelayRequest(
            findID: "evt_0123456789abcdef0123456789abcdef", readScope: "scope-a",
            action: .init(operationID: UUID().uuidString, choice: .keep,
                          expectedSlotItemID: nil, expectedEquipmentStateToken: "token-a"))
        #expect(request.isValid(expectedScope: "scope-a"))
        #expect(!request.isValid(expectedScope: "scope-b"))
    }

    @Test("Discovery reads use the read key; action uses app write and an explicit empty slot")
    func wireAuthorityAndExplicitNull() async throws {
        let saved = find()
        let recorder = DiscoveryHTTPRecorder(page: try APIJSONCoding.encode(EquipmentDiscoveryPage(items: [saved])),
                                             detail: try APIJSONCoding.encode(saved))
        let client = EquipmentDiscoveryClient(baseURL: URL(string: "https://find-wire.invalid")!,
            readKey: "read-only", appWriteKey: "app-write", transport: { try await recorder.send($0) })
        _ = try await client.list(unseen: true, limit: 2, workoutID: "workout-1")
        _ = try await client.detail(id: saved.id)
        _ = try await client.action(id: saved.id,
            request: .init(operationID: UUID().uuidString, choice: .equip, expectedSlotItemID: nil,
                           expectedEquipmentStateToken: saved.equipmentStateToken))
        let sent = await recorder.requests
        #expect(sent.count == 3)
        #expect(sent[0].value(forHTTPHeaderField: "Authorization") == "read-only")
        #expect(sent[0].url?.query?.contains("unseen=true") == true)
        #expect(sent[0].url?.query?.contains("workoutID=workout-1") == true)
        #expect(sent[1].value(forHTTPHeaderField: "Authorization") == "read-only")
        #expect(sent[2].value(forHTTPHeaderField: "Authorization") == "app-write")
        let body = try #require(sent[2].httpBody)
        let object = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(object["expectedSlotItemID"] is NSNull)
        #expect(object["expectedEquipmentStateToken"] as? String == "token-a")
    }

    @Test("A lost response retries the exact operation; only the server reply confirms Equip")
    func stableRetry() async throws {
        let saved = find()
        let recorder = DiscoveryActionRecorder(saved: saved)
        let suite = "ironroad.discovery.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://find-a.invalid"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let store = EquipmentDiscoveryStore(settings: settings,
            list: { _, _, _, _ in .init(items: [saved]) },
            detail: { _, _, _ in saved },
            action: { _, _, _, _, request in try await recorder.run(request) },
            operationPersistence: .init(defaults: defaults))
        await store.open(id: saved.id)
        await store.choose(.equip)
        #expect(store.selected?.isEquipped == false)
        #expect(store.errorMessage != nil)
        let reopened = EquipmentDiscoveryStore(settings: settings,
            list: { _, _, _, _ in .init(items: [saved]) },
            detail: { _, _, _ in saved },
            action: { _, _, _, _, request in try await recorder.run(request) },
            operationPersistence: .init(defaults: defaults))
        await reopened.open(id: saved.id)
        await reopened.choose(.equip)
        #expect(reopened.selected?.isEquipped == true)
        let requests = await recorder.requests
        #expect(requests.count == 2)
        #expect(requests[0] == requests[1])
        #expect(UUID(uuidString: requests[0].operationID) != nil)
        #expect(requests[0].expectedSlotItemID == nil)
        #expect(requests[0].expectedEquipmentStateToken == saved.equipmentStateToken)
    }

    @Test("A choice that got no answer does not stand in the way of the other one")
    func theOtherChoice() async throws {
        let saved = find(quantity: 0)
        let recorder = DiscoveryActionRecorder(saved: saved)
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://find-a.invalid"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let store = EquipmentDiscoveryStore(settings: settings, detail: { _, _, _ in saved },
            action: { _, _, _, _, request in try await recorder.run(request) }, operationPersistence: .ephemeral)
        await store.open(id: saved.id)
        #expect(await store.choose(.equip) == false)
        #expect(await store.choose(.keep) == true)
        #expect(store.errorMessage == nil && store.selected?.seenAt != nil)
        #expect(await recorder.requests.map(\.choice) == [.equip, .keep])
        #expect(await Set(recorder.requests.map(\.operationID)).count == 2)
    }

    @Test("Changing server while a write is in flight discards its completion")
    func changedConnectionRejectsLateResult() async throws {
        let saved = find()
        let held = HeldDiscoveryAction(saved: find(slot: "road_amulet"))
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://find-a.invalid"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let store = EquipmentDiscoveryStore(settings: settings,
            list: { _, _, _, _ in .init(items: [saved]) },
            detail: { _, _, _ in saved },
            action: { _, _, _, _, _ in await held.run() }, operationPersistence: .ephemeral)
        await store.open(id: saved.id)
        let task = Task { await store.choose(.equip) }
        await held.started()
        settings.serverURLString = "https://find-b.invalid"
        settings.readKey = "other-read"
        store.connectionDidChange()
        await held.release()
        await task.value
        #expect(store.selected == nil)
    }

    @Test("Stale slot explains refusal and refreshes current slot")
    func staleSlotRefreshes() async {
        let saved = find()
        let current = find(slot: "wood_axe")
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://find-a.invalid"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let detail = DiscoveryDetailRecorder(initial: saved, later: current)
        let store = EquipmentDiscoveryStore(settings: settings,
            list: { _, _, _, _ in .init(items: [saved]) },
            detail: { _, _, _ in await detail.read() },
            action: { _, _, _, _, _ in throw EquipmentDiscoveryClientError.staleSlot },
            operationPersistence: .ephemeral)
        await store.open(id: saved.id)
        await store.choose(.equip)
        #expect(store.selected?.currentSlotItemID == "wood_axe")
        #expect(store.selected?.equipmentStateToken == "token-b")
        #expect(store.errorMessage?.contains("changed") == true)
    }

    @Test("Keeping a find still allows a fresh Equip after reopening")
    func keepThenEquip() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://find-lifecycle.invalid"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let store = EquipmentDiscoveryProof.store(settings: settings)
        let id = try #require(EquipmentDiscoveryProof.finds.first { $0.item.id == "leather_hood" }?.id)
        await store.open(id: id)
        await store.choose(.keep)
        #expect(store.selected?.seenAt != nil)
        #expect(store.selected?.isEquipped == false)
        let keptEvent = try #require(EquipmentDiscoveryChangeSignal.shared.latest)
        #expect(keptEvent.findID == id)
        #expect(keptEvent.matches(settings))
        store.showList()
        await store.open(id: id)
        #expect(store.selected?.seenAt != nil)
        #expect(store.selected?.quantityOwned == 1)
        await store.choose(.equip)
        #expect(store.errorMessage == nil)
        #expect(store.selected?.isEquipped == true)
        #expect(EquipmentDiscoveryChangeSignal.shared.latest?.findID == id)
        settings.serverURLString = "https://other-server.invalid"
        #expect(!keptEvent.matches(settings))
    }

    @Test("Equip gives its notice once, for what was put on")
    func equipGivesItsNotice() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://find-notice.invalid"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let store = EquipmentDiscoveryProof.store(settings: settings)
        let id = try #require(EquipmentDiscoveryProof.finds.first { $0.item.id == "leather_hood" }?.id)
        await store.open(id: id)
        let notice = await store.equip()
        #expect(notice?.text == "Equipped: \(ItemCatalog.name(of: "leather_hood"))")
        #expect(await store.equip() == nil)
    }

    @Test("A refused Equip gives no notice")
    func refusedEquipGivesNoNotice() async {
        let saved = find()
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://find-refused.invalid"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let store = EquipmentDiscoveryStore(settings: settings, detail: { _, _, _ in saved },
            action: { _, _, _, _, _ in throw EquipmentDiscoveryClientError.requirementNotMet },
            operationPersistence: .ephemeral)
        await store.open(id: saved.id)
        #expect(await store.equip() == nil)
        #expect(store.errorMessage != nil)
    }

    @Test("A saved displaced find can equip again against the current slot snapshot")
    func displacedSavedFindCanEquip() async throws {
        let source = find(slot: "ironbound_barbell")
        let saved = EquipmentDiscoveryPayload(id: source.id, workoutID: source.workoutID,
            item: ItemCatalog.item("wood_axe")!, rarity: source.rarity, acquiredAt: source.acquiredAt,
            finalizedAt: source.finalizedAt, seenAt: date, quantityOwned: 1,
            currentSlotItemID: "ironbound_barbell", equipmentStateToken: "current-snapshot")
        let recorder = DiscoverySuccessfulActionRecorder(saved: saved)
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://find-displaced.invalid"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let store = EquipmentDiscoveryStore(settings: settings,
            detail: { _, _, _ in saved },
            action: { _, _, _, _, request in await recorder.run(request) },
            operationPersistence: .ephemeral)
        await store.open(id: saved.id)
        #expect(store.selected?.seenAt != nil)
        #expect(store.selected?.isEquipped == false)
        await store.choose(.equip)
        #expect(store.selected?.isEquipped == true)
        let captured = await recorder.request
        let request = try #require(captured)
        #expect(request.choice == .equip)
        #expect(request.expectedSlotItemID == "ironbound_barbell")
        #expect(request.expectedEquipmentStateToken == "current-snapshot")
        #expect(UUID(uuidString: request.operationID) != nil)
    }
}

private actor DiscoverySuccessfulActionRecorder {
    let saved: EquipmentDiscoveryPayload
    private(set) var request: EquipmentDiscoveryActionRequest?
    init(saved: EquipmentDiscoveryPayload) { self.saved = saved }
    func run(_ request: EquipmentDiscoveryActionRequest) -> EquipmentDiscoveryPayload {
        self.request = request
        return .init(id: saved.id, workoutID: saved.workoutID, item: saved.item,
            rarity: saved.rarity, acquiredAt: saved.acquiredAt, finalizedAt: saved.finalizedAt,
            seenAt: saved.seenAt, quantityOwned: saved.quantityOwned,
            currentSlotItemID: saved.item.id, equipmentStateToken: "after-equip")
    }
}

private actor DiscoveryHTTPRecorder {
    let page: Data
    let detail: Data
    private(set) var requests: [URLRequest] = []
    init(page: Data, detail: Data) { self.page = page; self.detail = detail }
    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        let body = request.url?.query == nil ? detail : page
        let response = try #require(HTTPURLResponse(url: request.url!, statusCode: 200,
            httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]))
        return (body, response)
    }
}

private actor DiscoveryActionRecorder {
    let saved: EquipmentDiscoveryPayload
    private(set) var requests: [EquipmentDiscoveryActionRequest] = []
    init(saved: EquipmentDiscoveryPayload) { self.saved = saved }
    func run(_ request: EquipmentDiscoveryActionRequest) throws -> EquipmentDiscoveryPayload {
        requests.append(request)
        if requests.count == 1 { throw EquipmentDiscoveryClientError.transport }
        return .init(id: saved.id, workoutID: saved.workoutID, item: saved.item,
                     rarity: saved.rarity, acquiredAt: saved.acquiredAt, finalizedAt: saved.finalizedAt,
                     seenAt: Date(), quantityOwned: 1, currentSlotItemID: saved.item.id,
                     equipmentStateToken: "token-b")
    }
}

private actor DiscoveryDetailRecorder {
    let initial: EquipmentDiscoveryPayload
    let later: EquipmentDiscoveryPayload
    var count = 0
    init(initial: EquipmentDiscoveryPayload, later: EquipmentDiscoveryPayload) {
        self.initial = initial; self.later = later
    }
    func read() -> EquipmentDiscoveryPayload { count += 1; return count == 1 ? initial : later }
}

private actor HeldDiscoveryAction {
    let result: EquipmentDiscoveryPayload
    private var hasStarted = false
    private var didStart: CheckedContinuation<Void, Never>?
    private var didRelease: CheckedContinuation<EquipmentDiscoveryPayload, Never>?
    init(saved: EquipmentDiscoveryPayload) { result = saved }
    func run() async -> EquipmentDiscoveryPayload {
        hasStarted = true
        didStart?.resume(); didStart = nil
        return await withCheckedContinuation { didRelease = $0 }
    }
    func started() async {
        if hasStarted { return }
        await withCheckedContinuation { didStart = $0 }
    }
    func release() { didRelease?.resume(returning: result); didRelease = nil }
}
