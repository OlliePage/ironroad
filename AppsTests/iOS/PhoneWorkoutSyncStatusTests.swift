import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Phone workout source status", .serialized)
@MainActor
struct PhoneWorkoutSyncStatusTests {
    @Test("A successful phone read preserves all distinct source timestamps")
    func sourceTimesAreNotPhoneReadTime() async throws {
        let fixture = WorkoutSyncFixture()
        defer { fixture.close() }
        let model = fixture.model()
        await model.refresh()
        #expect(model.snapshot == workoutSyncFixture())
        #expect(model.lastSuccessfulUpdate == fixture.readAt)
        #expect(model.snapshot?.lastCompletedSourceCheckAt != model.lastSuccessfulUpdate)
        #expect(!model.isLastKnown)
        #expect(model.readFailure == nil)
    }

    @Test("Offline relaunch retains only scoped last-known source facts and their read time")
    func offlineRelaunchKeepsSavedSourceFacts() async throws {
        let fixture = WorkoutSyncFixture()
        defer { fixture.close() }
        await fixture.model().refresh()
        let skills = fixture.reads.skills(api: ControlledWorkoutRead(workoutSkillsFixture()))
        await skills.refresh()
        await fixture.api.fail(.transport)
        let restored = fixture.model(readAt: fixture.readAt.addingTimeInterval(500))
        #expect(restored.isLastKnown)
        await restored.refresh()
        #expect(restored.snapshot == workoutSyncFixture())
        #expect(restored.lastSuccessfulUpdate == fixture.readAt)
        #expect(restored.readFailure == .unavailable)
        #expect(restored.isLastKnown)
        #expect(skills.totalLevel == 16)
    }

    @Test("Scope switches reject held old success and error before UI, disk and loading cleanup")
    func scopeSwitchRejectsHeldSuccessAndFailure() async throws {
        for fails in [false, true] {
            let fixture = WorkoutSyncFixture()
            defer { fixture.close() }
            let model = fixture.model()
            let oldScope = ReadRequestIdentity.current(fixture.reads.settings).scope
            if fails { await fixture.api.fail(.transport) }
            await fixture.api.holdNext()
            let old = Task { await model.refresh() }
            try await fixture.api.waitForCalls(1)
            #expect(fixture.reads.settings.save(serverURLString: "https://other-sync.invalid",
                readKey: "different-reader", appWriteKey: "app", notificationWriteKey: "notification",
                accountTag: nil, appleUserID: nil))
            #expect(model.snapshot == nil && model.lastSuccessfulUpdate == nil)
            #expect(model.readFailure == nil)
            await fixture.api.succeed(.init(configured: false))
            await fixture.api.holdNext()
            let current = Task { await model.refresh() }
            try await fixture.api.waitForCalls(2)
            await fixture.api.release(1)
            await old.value
            #expect(model.isLoading)
            #expect(model.readFailure == nil)
            #expect(try fixture.cache.load(scope: oldScope) == nil)
            await fixture.api.release(2)
            await current.value
            #expect(model.snapshot?.configured == false)
            #expect(fixture.model().snapshot?.configured == false)
        }
    }

    @Test("Cancelled status work cannot publish or persist")
    func cancelledReadCannotPersist() async throws {
        let fixture = WorkoutSyncFixture()
        defer { fixture.close() }
        let model = fixture.model()
        await fixture.api.holdNext()
        let old = Task { await model.refresh() }
        try await fixture.api.waitForCalls(1)
        old.cancel()
        model.cancelRefresh()
        await fixture.api.release(1)
        await old.value
        #expect(model.snapshot == nil)
        #expect(model.readFailure == nil)
        #expect(try fixture.cache.load(scope: ReadRequestIdentity.current(fixture.reads.settings).scope) == nil)
    }

    @Test("Same-read-scope credential rotation preserves cache and rejects an old failure")
    func keyRotationRetainsSnapshotAndRejectsOldError() async throws {
        let fixture = WorkoutSyncFixture()
        defer { fixture.close() }
        let model = fixture.model()
        await model.refresh()
        await fixture.api.fail(.transport)
        await fixture.api.holdNext()
        let old = Task { await model.refresh() }
        try await fixture.api.waitForCalls(2)
        #expect(fixture.reads.settings.save(serverURLString: fixture.reads.settings.serverURLString,
            readKey: fixture.reads.settings.readKey, appWriteKey: "new-app", notificationWriteKey: "new-notification",
            accountTag: nil, appleUserID: nil))
        #expect(model.snapshot == workoutSyncFixture())
        await fixture.api.succeed(.init(configured: false))
        await model.refresh()
        await fixture.api.release(2)
        await old.value
        #expect(model.snapshot?.configured == false)
        #expect(model.readFailure == nil)
        #expect(!model.isLastKnown)
    }

    @Test("An unsupported route does not establish whether Hevy is configured")
    func unavailableRouteIsNotDisconnectedSource() async throws {
        for status in [404, 410] {
            let fixture = WorkoutSyncFixture()
            defer { fixture.close() }
            await fixture.api.fail(.server(status: status))
            let model = fixture.model()
            await model.refresh()
            #expect(model.snapshot == nil)
            #expect(model.readFailure == .routeUnavailable)
            #expect(!model.hasRetryableReadFailure)
            await fixture.api.succeed(.init(configured: false))
            await model.refresh()
            #expect(model.snapshot?.configured == false)
            #expect(model.readFailure == nil)
        }
    }

    @Test("A source failure is a stored fact distinct from a failed phone read")
    func sourceFailureIsNotReadFailure() async throws {
        let fixture = WorkoutSyncFixture()
        defer { fixture.close() }
        await fixture.api.succeed(.init(configured: true, queuedCount: 2, processingCount: 1,
            failedCount: 3, scanPending: true, failureCode: .sourceUnavailable))
        let model = fixture.model()
        await model.refresh()
        #expect(model.snapshot?.failureCode == .sourceUnavailable)
        #expect(model.readFailure == nil && !model.hasRetryableReadFailure)
        #expect(model.snapshot?.queuedCount == 2 && model.snapshot?.failedCount == 3)
        #expect(!model.isLastKnown)
    }

    @Test("Invalid values and future schema retain the previous successful snapshot")
    func invalidStatusCannotReplaceSavedFacts() async throws {
        let fixture = WorkoutSyncFixture()
        defer { fixture.close() }
        let model = fixture.model()
        await model.refresh()
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(workoutSyncFixture())) as? [String: Any])
        object["schemaVersion"] = 2
        let future = try JSONDecoder().decode(WorkoutSyncPayload.self, from: JSONSerialization.data(withJSONObject: object))
        let invalid = [future, .init(configured: true, queuedCount: -1),
            .init(configured: true, lastSourceContactAt: Date(timeIntervalSince1970: .infinity))]
        for value in invalid {
            await fixture.api.succeed(value)
            await model.refresh()
            #expect(model.snapshot == workoutSyncFixture())
            #expect(model.readFailure == .invalidResponse)
            #expect(fixture.model().snapshot == workoutSyncFixture())
        }
    }

    @Test("A valid current status survives failed offline persistence")
    func failedPersistenceKeepsCurrentStatus() async throws {
        let fixture = WorkoutSyncFixture()
        defer { fixture.close() }
        try Data("blocking file".utf8).write(to: fixture.reads.directory)
        let model = fixture.model()
        await model.refresh()
        #expect(model.snapshot == workoutSyncFixture())
        #expect(model.readFailure == nil && !model.isLastKnown)
        #expect(model.cacheErrorMessage == ReadSnapshotCacheError.cannotSave.localizedDescription)
    }

    @Test("Provider error text is never used for source status copy")
    func arbitraryProviderTextIsSanitized() async throws {
        let fixture = WorkoutSyncFixture()
        defer { fixture.close() }
        let model = PhoneWorkoutSyncStatusViewModel(settings: fixture.reads.settings, cache: fixture.cache,
            request: { _, _ in throw SyncPrivateTransportError() })
        await model.refresh()
        #expect(model.readFailure == .unavailable)
        #expect(model.errorMessage?.contains("private-provider-token") == false)
    }

    @Test("Corrupt persisted status stays unknown until a valid current read replaces it")
    func corruptCacheIsNotAConfiguredSource() async throws {
        let fixture = WorkoutSyncFixture()
        defer { fixture.close() }
        let scope = ReadRequestIdentity.current(fixture.reads.settings).scope
        let path = fixture.cache.fileURL(scope: scope)
        try FileManager.default.createDirectory(at: fixture.reads.directory, withIntermediateDirectories: true)
        let corrupt = Data("not a source status".utf8)
        try corrupt.write(to: path)
        let restored = fixture.model()
        #expect(restored.snapshot == nil && restored.lastSuccessfulUpdate == nil)
        #expect(restored.cacheErrorMessage == ReadSnapshotCacheError.unreadable.localizedDescription)
        #expect(try Data(contentsOf: path) == corrupt)
        await restored.refresh()
        #expect(restored.snapshot == workoutSyncFixture())
        #expect(restored.cacheErrorMessage == nil)
        #expect(fixture.model().snapshot == workoutSyncFixture())
    }
}

@MainActor
struct WorkoutSyncFixture {
    let reads = WorkoutReadFixture()
    let api = ControlledWorkoutRead(workoutSyncFixture())
    let readAt = Date(timeIntervalSince1970: 1_800_000_000)
    var cache: ReadSnapshotCache<WorkoutSyncPayload> { .syncStatus(rootURL: reads.directory) }
    func model(readAt: Date? = nil) -> PhoneWorkoutSyncStatusViewModel {
        let instant = readAt ?? self.readAt
        let api = api
        return PhoneWorkoutSyncStatusViewModel(settings: reads.settings, cache: cache, now: { instant },
                                               request: { _, _ in try await api.read() })
    }
    func close() { reads.removeCache() }
}

func workoutSyncFixture() -> WorkoutSyncPayload {
    .init(configured: true, connectedAt: Date(timeIntervalSince1970: 1_700_000_000),
        bootstrapCompletedAt: Date(timeIntervalSince1970: 1_700_000_100), bootstrapWorkoutID: "bootstrap-fixture",
        lastSourceContactAt: Date(timeIntervalSince1970: 1_700_000_200),
        lastCompletedSourceCheckAt: Date(timeIntervalSince1970: 1_700_000_210),
        lastSuccessfulImportAt: Date(timeIntervalSince1970: 1_700_000_190))
}
