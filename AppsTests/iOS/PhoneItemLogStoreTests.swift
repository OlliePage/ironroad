import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Phone item log", .serialized)
struct PhoneItemLogStoreTests {
    private func settings() -> ConnectionSettings {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://item-log.example.test"
        settings.readKey = "account-a"
        return settings
    }

    /// Every test gets its own on-disk cache root: the store's default cache
    /// reads and writes real `Application Support` files, and two tests
    /// sharing one (the same `settings()` scope every time) would leak a
    /// saved payload from one test into the next — exactly the isolation
    /// `PhonePetStoreTests.tilesAndAccounts` guards against the same way.
    private func isolatedCache() -> ReadSnapshotCache<ItemLogPayload> {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return ReadSnapshotCache(kind: "item-log-test", rootURL: root, validate: ReadPayloadValidation.itemLog)
    }

    @Test("A live read populates the log and marks it available")
    func liveRead() async throws {
        let payload = ItemLogBook.payload(counts: ["moor_cudgel": 2])
        let store = PhoneItemLogStore(settings: settings(), cache: isolatedCache(), fetchItemLog: { _, _ in payload })
        await store.refresh()
        #expect(store.payload == payload)
        #expect(store.isAvailable)
        #expect(store.errorMessage == nil)
    }

    @Test("""
        A 404 (this server predates GET /item-log) shows as unavailable, never as an error \
        the player is invited to retry
        """)
    func routeNotYetDeployed() async throws {
        let store = PhoneItemLogStore(
            settings: settings(), cache: isolatedCache(),
            fetchItemLog: { _, _ in throw SkillsAPIError.server(status: 404) }
        )
        await store.refresh()
        #expect(!store.isAvailable)
        #expect(store.payload == nil)
        #expect(store.errorMessage == nil, "A missing route is a definite answer, not a connectivity failure")
        #expect(!store.isLoading)
    }

    @Test("A genuine connectivity failure still shows its own message, distinct from a missing route")
    func transportFailureStillReportsAnError() async throws {
        let store = PhoneItemLogStore(
            settings: settings(), cache: isolatedCache(),
            fetchItemLog: { _, _ in throw SkillsAPIError.transport }
        )
        await store.refresh()
        #expect(store.isAvailable, "Only a 404 means the route is missing")
        #expect(store.errorMessage != nil)
    }

    private actor FailSwitch {
        private(set) var shouldFail = true
        func succeed() { shouldFail = false }
    }

    @Test("A route that later comes back online clears the unavailable state")
    func recoversOnceDeployed() async throws {
        let payload = ItemLogBook.payload(counts: [:])
        let failSwitch = FailSwitch()
        let store = PhoneItemLogStore(settings: settings(), cache: isolatedCache(), fetchItemLog: { _, _ in
            if await failSwitch.shouldFail { throw SkillsAPIError.server(status: 404) }
            return payload
        })
        await store.refresh()
        #expect(!store.isAvailable)

        await failSwitch.succeed()
        await store.refresh()
        #expect(store.isAvailable)
        #expect(store.payload == payload)
    }
    private actor ResponseSwitch {
        var value: Result<ItemLogPayload, SkillsAPIError>
        init(_ value: Result<ItemLogPayload, SkillsAPIError>) { self.value = value }
        func set(_ value: Result<ItemLogPayload, SkillsAPIError>) { self.value = value }
        func read() throws -> ItemLogPayload { try value.get() }
    }

    @Test("A successful cache followed by 404 never resurfaces after relaunch or scope round-trip")
    func missingRouteInvalidatesDiskSnapshot() async throws {
        let connection = settings()
        let cache = isolatedCache()
        let payload = ItemLogBook.payload(counts: ["lamp_lesser": 2])
        let response = ResponseSwitch(.success(payload))
        let store = PhoneItemLogStore(settings: connection, cache: cache, fetchItemLog: { _, _ in try await response.read() })
        await store.refresh()
        await response.set(.failure(.server(status: 404)))
        await store.refresh()
        #expect(store.payload == nil)
        let recreated = PhoneItemLogStore(settings: connection, cache: cache, fetchItemLog: { _, _ in throw SkillsAPIError.transport })
        #expect(recreated.payload == nil)
        connection.readKey = "account-b"
        await store.refresh()
        connection.readKey = "account-a"
        await response.set(.failure(.transport))
        await store.refresh()
        #expect(store.payload == nil)
    }

    @Test("Collections is told what the item log is doing, and keeps the last read through a failure")
    func readingForCollections() async throws {
        let unconnected = PhoneItemLogStore(settings: .preview(), cache: isolatedCache(),
                                            fetchItemLog: { _, _ in throw SkillsAPIError.transport })
        await unconnected.refresh()
        #expect(unconnected.reading == .notConnected)

        let api = ControlledWorkoutRead(ItemLogBook.payload(counts: ["lamp_lesser": 2]))
        let store = PhoneItemLogStore(settings: settings(), cache: isolatedCache(),
                                      fetchItemLog: { _, _ in try await api.read() })
        await api.fail(.transport)
        await store.refresh()
        #expect(store.reading == .failed("Your item log couldn't be loaded. Check the connection and try again."))

        await api.succeed(ItemLogBook.payload(counts: ["lamp_lesser": 2]))
        await api.holdNext()
        let read = Task { await store.refresh() }
        do { try await api.waitForCalls(2) } catch { await api.releaseAll(); await read.value; throw error }
        #expect(store.reading == .loading)
        await api.release(2)
        await read.value
        #expect(store.reading == .loaded(nil))

        await api.fail(.transport)
        await store.refresh()
        #expect(store.reading == .loaded("Your item log couldn't refresh. Showing the last one read."))
        await api.fail(.server(status: 404))
        await store.refresh()
        #expect(store.reading == .notServed)
    }

    @Test("Duplicate entry ids and duplicate groups are rejected before caching or revealing")
    func duplicatePayloadsAreRejected() async throws {
        let entry = ItemLogEntryPayload(id: "lamp_lesser", name: "Lamp", assetName: "", obtained: true, timesFound: 1)
        let group = ItemLogGroupPayload(group: .workouts, name: "Workouts", obtainedCount: 1, totalCount: 1, entries: [entry])
        let duplicateGroups = ItemLogPayload(obtainedCount: 2, totalCount: 2, groups: [group, group])
        let otherGroup = ItemLogGroupPayload(group: .clues, name: "Clues", obtainedCount: 1, totalCount: 1, entries: [entry])
        let duplicateEntries = ItemLogPayload(obtainedCount: 2, totalCount: 2, groups: [group, otherGroup])
        for payload in [duplicateGroups, duplicateEntries] {
            #expect(throws: SkillsAPIError.malformedResponse) { try ReadPayloadValidation.itemLog(payload) }
            let cache = isolatedCache()
            let store = PhoneItemLogStore(settings: settings(), cache: cache, fetchItemLog: { _, _ in payload })
            await store.refresh()
            #expect(store.payload == nil)
            #expect(store.errorMessage != nil)
        }
    }

    @Test("NEW uses authoritative grant metadata and suppresses duplicate, legacy and malformed results")
    func newEntriesUseAuthoritativeGrant() throws {
        let connection = settings()
        let store = PhoneItemLogStore(settings: connection, cache: isolatedCache(), fetchItemLog: { _, _ in throw SkillsAPIError.transport })
        let identity = ReadRequestIdentity.current(connection)
        let items: [SessionDropItemPayload] = [.init(itemID: "lamp_lesser", quantity: 1)]
        let first = OpenDropsResponse(workoutID: "w1", items: items, opened: true, duplicate: false, newItemIDs: ["lamp_lesser"])
        #expect(store.newEntries(in: first, requestedWorkoutID: "w1", identity: identity) == ["lamp_lesser"])
        for response in [
            OpenDropsResponse(workoutID: "w1", items: items, opened: true, duplicate: true, newItemIDs: ["lamp_lesser"]),
            OpenDropsResponse(workoutID: "w1", items: items, opened: true, duplicate: false),
            OpenDropsResponse(workoutID: "w1", items: items, opened: true, duplicate: false, newItemIDs: []),
            OpenDropsResponse(workoutID: "other", items: items, opened: true, duplicate: false, newItemIDs: ["lamp_lesser"]),
            OpenDropsResponse(workoutID: "w1", items: items, opened: false, duplicate: false, newItemIDs: ["lamp_lesser"]),
            OpenDropsResponse(workoutID: "w1", items: [.init(itemID: "lamp_lesser", quantity: 0)], opened: true, duplicate: false, newItemIDs: ["lamp_lesser"]),
            OpenDropsResponse(workoutID: "w1", items: items, opened: true, duplicate: false, newItemIDs: ["bread"]),
            OpenDropsResponse(workoutID: "w1", items: items, opened: true, duplicate: false, newItemIDs: ["lamp_lesser", "lamp_lesser"])
        ] {
            #expect(store.newEntries(in: response, requestedWorkoutID: "w1", identity: identity).isEmpty)
        }
        connection.readKey = "account-b"
        #expect(store.newEntries(in: first, requestedWorkoutID: "w1", identity: identity).isEmpty)
    }

    @Test("Impossible totals fail validation without trapping on integer overflow")
    func totalOverflowIsRejected() throws {
        let group = ItemLogGroupPayload(group: .workouts, name: "Workouts", obtainedCount: Int.max,
                                        totalCount: Int.max, entries: [])
        let payload = ItemLogPayload(obtainedCount: Int.max, totalCount: Int.max, groups: [group, group])
        #expect(throws: SkillsAPIError.malformedResponse) { try ReadPayloadValidation.itemLog(payload) }
    }

    @Test("A cached read remains offline-only and never crosses account scopes")
    func cachedReadAndAccountIsolation() async throws {
        let connection = settings()
        let cache = isolatedCache()
        let payload = ItemLogBook.payload(counts: ["lamp_lesser": 2])
        let live = PhoneItemLogStore(settings: connection, cache: cache, fetchItemLog: { _, _ in payload })
        await live.refresh()
        let offline = PhoneItemLogStore(settings: connection, cache: cache, fetchItemLog: { _, _ in throw SkillsAPIError.transport })
        #expect(offline.payload == payload)
        #expect(offline.isLastKnown)
        await offline.refresh()
        #expect(offline.isLastKnown)
        connection.readKey = "account-b"
        await offline.refresh()
        #expect(offline.payload == nil)
        connection.readKey = "account-a"
        await offline.refresh()
        #expect(offline.payload == payload)
        #expect(offline.isLastKnown)
    }

    @Test("A malformed cached payload is rejected on startup")
    func duplicateCacheIsRejected() async throws {
        let connection = settings()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let unchecked = ReadSnapshotCache<ItemLogPayload>(kind: "item-log-test", rootURL: root, validate: { _ in })
        let group = ItemLogGroupPayload(group: .workouts, name: "Workouts", obtainedCount: 0, totalCount: 0, entries: [])
        let invalid = ItemLogPayload(obtainedCount: 0, totalCount: 0, groups: [group, group])
        try unchecked.save(invalid, at: Date(), scope: ReadRequestIdentity.current(connection).scope)
        let checked = ReadSnapshotCache<ItemLogPayload>(kind: "item-log-test", rootURL: root, validate: ReadPayloadValidation.itemLog)
        let store = PhoneItemLogStore(settings: connection, cache: checked, fetchItemLog: { _, _ in throw SkillsAPIError.transport })
        #expect(store.payload == nil)
        #expect(store.errorMessage != nil)
    }

}
