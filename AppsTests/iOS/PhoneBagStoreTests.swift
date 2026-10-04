import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
struct PhoneBagStoreTests {
    @Test func canonicalRewardsRestoreOfflineAndDisappearImmediatelyOnAccountChange() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://bag.example.test"
        settings.readKey = "account-a"
        let cache = ReadSnapshotCache<BagPayload>(kind: "bag-test", rootURL: root) {
            _ = try BagInventoryProjection.rows($0)
        }
        let received = BagPayload(stacks: [.init(itemID: "lamp_lesser", quantity: 2)], worn: [], coins: 0)
        let first = PhoneBagStore(settings: settings, cache: cache, fetchBag: { _, _ in received })
        await first.refresh()
        #expect(first.ready && first.items == received.stacks)
        let restored = PhoneBagStore(settings: settings, cache: cache, fetchBag: { _, _ in throw SkillsAPIError.transport })
        await restored.refresh()
        #expect(restored.ready && restored.isLastKnown && restored.items == received.stacks)
        settings.readKey = "account-b"
        #expect(restored.items.isEmpty && !restored.ready && restored.snapshot == nil)
        await restored.refresh()
        #expect(restored.items.isEmpty && !restored.ready)
    }

    private final class Switch: @unchecked Sendable { var fails = false }

    @Test func readStartTimeIsRecordedOnlyByASuccessfulRead() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://bag.example.test"
        settings.readKey = "account-a"
        let cache = ReadSnapshotCache<BagPayload>(kind: "bag-test", rootURL: root) {
            _ = try BagInventoryProjection.rows($0)
        }
        let gate = Switch()
        let store = PhoneBagStore(settings: settings, cache: cache, fetchBag: { _, _ in
            if gate.fails { throw SkillsAPIError.transport }
            try await Task.sleep(for: .milliseconds(50))
            return BagPayload(stacks: [], worn: [], coins: 0)
        })
        #expect(store.lastSuccessfulReadStartedAt == nil)
        let before = Date()
        await store.refresh()
        let after = Date()
        let recorded = try #require(store.lastSuccessfulReadStartedAt)
        #expect(recorded >= before && recorded <= after.addingTimeInterval(-0.04))
        gate.fails = true
        await store.refresh()
        #expect(store.lastSuccessfulReadStartedAt == recorded)
    }
}
