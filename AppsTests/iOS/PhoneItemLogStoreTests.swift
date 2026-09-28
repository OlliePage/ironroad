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
}
