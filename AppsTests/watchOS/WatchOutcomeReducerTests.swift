import Foundation
import ImageIO
import IronroadCore
import Security
import SwiftUI
import Testing
@preconcurrency import UserNotifications
@preconcurrency import WatchConnectivity
@testable import Ironroad

@MainActor
@Suite("Independent Watch workout reads", .serialized)
struct WatchIndependentReadTests {
    @Test("A saved connection change immediately retires visible history")
    func savedConnectionClearsHistoryBeforeAnotherRead() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let model = WatchWorkoutListViewModel(settings: fixture.settings, cache: fixture.historyCache,
            request: { _, _ in watchHistoryReadFixture() })
        await model.refresh()
        #expect(model.workouts.map(\.id) == ["watch-workout"])
        #expect(applyWatchPhoneFixture(fixture.settings, serverURLString: "https://other-watch.invalid",
            readKey: "other-watch-read", notificationWriteKey: ""))
        #expect(model.workouts.isEmpty)
        #expect(!model.hasLoadedOnce)
    }

    @Test("A cancelled history read cannot publish after its Watch owner exits")
    func cancelledHistoryCannotPublish() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let read = HeldWatchRead(watchHistoryReadFixture())
        let model = WatchWorkoutListViewModel(settings: fixture.settings, cache: fixture.historyCache,
            request: { _, _ in await read.get() })
        let task = Task { await model.refresh() }
        try await read.waitUntilCalled()
        task.cancel()
        await read.release()
        await task.value
        #expect(model.workouts.isEmpty)
        #expect(!model.hasLoadedOnce)
        #expect(!model.isLoading)
    }

    @Test("A held detail from another saved Watch connection is rejected")
    func heldDetailCannotCrossSavedConnection() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let read = HeldWatchRead(watchDetailReadFixture())
        let model = WatchWorkoutDetailViewModel(workoutID: "watch-workout", settings: fixture.settings,
            rootURL: fixture.root,
            request: { _, _, _ in await read.get() })
        let task = Task { await model.refresh() }
        try await read.waitUntilCalled()
        #expect(applyWatchPhoneFixture(fixture.settings, serverURLString: "https://other-watch.invalid",
            readKey: "other-watch-read", notificationWriteKey: ""))
        await read.release()
        await task.value
        #expect(model.detail == nil)
        #expect(model.errorMessage == nil)
        #expect(!model.isLoading)
    }

    @Test("Watch history and detail survive offline reconstruction without a phone")
    func savedReadsSurviveOfflineRelaunch() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let history = WatchWorkoutListViewModel(settings: fixture.settings, cache: fixture.historyCache,
            now: { date }, request: { _, _ in watchHistoryReadFixture() })
        let detail = WatchWorkoutDetailViewModel(workoutID: "watch-workout", settings: fixture.settings,
            rootURL: fixture.root, request: { _, _, _ in watchDetailReadFixture() })
        await history.refresh()
        await detail.refresh()
        let restored = WatchWorkoutListViewModel(settings: fixture.settings, cache: fixture.historyCache,
            request: { _, _ in throw SkillsAPIError.transport })
        let restoredDetail = WatchWorkoutDetailViewModel(workoutID: "watch-workout", settings: fixture.settings,
            rootURL: fixture.root, request: { _, _, _ in throw SkillsAPIError.transport })
        await restored.refresh()
        await restoredDetail.refresh()
        #expect(restored.workouts == history.workouts)
        #expect(restored.lastSuccessfulUpdate == date)
        #expect(restoredDetail.detail == detail.detail)
        #expect(restored.errorMessage == WatchReadFailure.unavailable.message)
        #expect(restoredDetail.errorMessage == WatchReadFailure.unavailable.message)
    }

    @Test("Rotating the alerts key keeps scoped history but retires its held read")
    func notificationRotationKeepsCacheAndRejectsLateRead() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let scope = ReadRequestIdentity.current(fixture.settings).scope
        try fixture.historyCache.save(watchHistoryReadFixture(), at: Date(), scope: scope)
        let read = HeldWatchRead(watchHistoryReadFixture(id: "retired-read"))
        let history = WatchWorkoutListViewModel(settings: fixture.settings, cache: fixture.historyCache,
            request: { _, _ in await read.get() })
        let task = Task { await history.refresh() }
        try await read.waitUntilCalled()
        #expect(applyWatchPhoneFixture(fixture.settings, serverURLString: fixture.settings.serverURLString,
            readKey: fixture.settings.readKey, notificationWriteKey: "rotated-alerts-fixture"))
        #expect(history.workouts.map(\.id) == ["watch-workout"])
        await read.release()
        await task.value
        #expect(history.workouts.map(\.id) == ["watch-workout"])
        #expect(try fixture.historyCache.load(scope: scope)?.value.workouts.map(\.id) == ["watch-workout"])
    }

    @Test("Unread results recover without push and remain visible after an offline relaunch")
    func unseenRecoveryAndOfflineRelaunch() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let outcome = try watchLevelOutcome()
        let page = try watchUnreadPage([.outcome(outcome)])
        let store = WatchResultStore(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in page })
        await store.refresh()
        #expect(store.items == [.outcome(outcome)])
        #expect(store.unseenCount == 1)
        let restored = WatchResultStore(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw WorkoutOutcomeClientError.transport })
        await restored.refresh()
        #expect(restored.items == [.outcome(outcome)])
        #expect(restored.failure == .unavailable)
        #expect(applyWatchPhoneFixture(fixture.settings, serverURLString: "https://new-watch.invalid",
            readKey: "new-watch", notificationWriteKey: ""))
        #expect(store.items.isEmpty && restored.items.isEmpty)
    }

    /// The Watch fetches unread results only, so a ride saved as if it had
    /// changed nothing is put right from the Watch's own copy.
    @Test("A flat ride saved earlier is read back with the levels it raised")
    func savedFlatRideIsRestored() throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let store = WatchResultStore(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw WorkoutOutcomeClientError.transport })
        store.recordCanonical(.outcome(try watchFlatRideOutcome()), scope: ReadRequestIdentity.current(fixture.settings).scope)
        let relaunched = WatchResultStore(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw WorkoutOutcomeClientError.transport })
        let raised = try #require(relaunched.items.first?.workoutOutcome?.progression).levelIncreases
        #expect(raised == [.init(skill: .endurance, totalXPBefore: 5_070, totalXPAfter: 21_614, levelBefore: 21, levelAfter: 34)])
    }

    @Test("A reported deletion takes its workout's saved result with it")
    func deletionTakesItsSavedResult() throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let store = WatchResultStore(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw WorkoutOutcomeClientError.transport })
        let scope = ReadRequestIdentity.current(fixture.settings).scope
        let result = try watchLevelOutcome()
        let deletion = ProgressionInboxItem.correction(try watchCorrection(deleting: result.workoutID))
        store.recordCanonical(.outcome(result), scope: scope)
        #expect(store.items == [.outcome(result)])
        store.recordCanonical(deletion, scope: scope)
        #expect(store.items == [deletion])
    }

    @Test("An older unread page cannot undo a confirmed seen result or assert a stale count")
    func heldUnreadPageCannotUndoCanonicalUpdate() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let outcome = try watchLevelOutcome()
        let read = HeldWatchRead(try watchUnreadPage([.outcome(outcome)]))
        let store = WatchResultStore(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in await read.get() })
        let task = Task { await store.refresh() }
        try await read.waitUntilCalled()
        let seen = ProgressionInboxItem.outcome(watchOutcomeCopy(outcome, seenAt: Date(timeIntervalSince1970: 2_000)))
        store.recordCanonical(seen, scope: ReadRequestIdentity.current(fixture.settings).scope)
        await read.release()
        await task.value
        #expect(store.items == [seen])
        #expect(store.unseenCount == nil)
        #expect(!store.isLoading)
    }

    @Test("A canonical arrival during an older Stats read forces a subsequent direct read")
    func canonicalArrivalRequiresFollowUpRead() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let outcome = try watchLevelOutcome()
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        let coordinator = nativeWatchCoordinator(settings: fixture.settings, api: api)
        let sequence = HeldWatchSkillSequence()
        let skills = SkillGridViewModel(settings: fixture.settings, cache: .skills(rootURL: fixture.root),
            request: { _, _ in await sequence.read() })
        let history = WatchWorkoutListViewModel(settings: fixture.settings, cache: fixture.historyCache,
            request: { _, _ in watchHistoryReadFixture() })
        let source = WatchScopedRead(settings: fixture.settings,
            cache: ReadSnapshotCache<WorkoutSyncPayload>.syncStatus(rootURL: fixture.root),
            validate: ReadPayloadValidation.syncStatus, request: { _, _ in .init(configured: true) })
        let empty = try watchUnreadPage([])
        let results = WatchResultStore(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in empty })
        let hub = WatchWorkoutHub(settings: fixture.settings, notifications: coordinator,
            skills: skills, history: history, source: source, results: results,
            sleep: { _ in try await Task.sleep(for: .seconds(60)) })
        hub.setActive(true)
        defer { hub.setActive(false) }
        try await sequence.waitUntilHeld()
        await coordinator.openResult(eventID: outcome.id)
        await sequence.release()
        await hub.refresh()
        #expect(await sequence.calls >= 2)
        #expect(skills.totalLevel == 16)
        #expect(results.items.contains { $0.id == outcome.id })
        #expect(!hub.isRefreshing)
    }

    @Test("A canonical arrival clears a visible decay warning even when no Stats read follows")
    func canonicalArrivalClearsVisibleDecayWarning() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let generatedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let reads = WatchScriptedSkillReads([watchSkillForecastFixture(at: generatedAt)], holding: [])
        let outcome = try watchLevelOutcome()
        let (hub, skills, results, coordinator) = try watchForecastHub(fixture, reads: reads, now: generatedAt,
            api: WatchOutcomeAPIFake(outcomes: [outcome.id: outcome]))
        await skills.refresh()
        #expect(skills.snapshots.filter { $0.decayWarning != nil }.map(\.skill) == [.chest])

        // The hub is inactive, so only the arrival hook itself can retire the marker.
        await coordinator.openResult(eventID: outcome.id)
        #expect(results.items.contains { $0.id == outcome.id })
        #expect(skills.snapshots.allSatisfy { $0.decayWarning == nil })
        #expect(await reads.calls == 1)
        withExtendedLifetime(hub) {}
    }

    @Test("A forecast read in flight when a canonical result arrives never shows its warning")
    func canonicalArrivalRetiresInFlightForecast() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let generatedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let reads = WatchScriptedSkillReads([watchSkillForecastFixture(at: generatedAt),
                                             watchSkillsReadFixture(chestXP: 83)], holding: [1])
        let outcome = try watchLevelOutcome()
        let (hub, skills, results, coordinator) = try watchForecastHub(fixture, reads: reads, now: generatedAt,
            api: WatchOutcomeAPIFake(outcomes: [outcome.id: outcome]))
        let shown = WatchWarningRecorder()
        let observation = skills.$snapshots.sink { shown.record($0) }
        defer { observation.cancel() }
        hub.setActive(true)
        defer { hub.setActive(false) }
        try await reads.waitUntilHeld()
        await coordinator.openResult(eventID: outcome.id)
        await reads.release()
        await hub.refresh()
        #expect(await reads.calls >= 2)
        #expect(!shown.sawWarning)
        #expect(skills.snapshots.first { $0.skill == .chest }?.totalXP == 83)
        #expect(results.items.contains { $0.id == outcome.id })
    }

    @Test("Watch no longer accepts manual connection edits")
    func manualWatchConnectionEditingIsUnavailable() throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let original = ReadRequestIdentity.current(fixture.settings)
        #expect(!fixture.settings.save(serverURLString: "https://typed-watch.invalid",
            readKey: "typed-key", appWriteKey: "forbidden-broad", notificationWriteKey: "typed-alerts",
            accountTag: nil, appleUserID: nil))
        #expect(ReadRequestIdentity.current(fixture.settings) == original)
        #expect(fixture.settings.persistenceErrorMessage?.contains("iPhone") == true)
    }

    @Test("Incoming phone setup automatically saves only scoped credentials")
    func incomingPhoneSetupIsWatchScoped() throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        var context = ConnectionSettings.watchApplicationContext(serverURL: "https://phone-sync.invalid",
            readKey: "phone-read", notificationWriteKey: "phone-alerts", connectivityGeneration: 2,
            recoveryEnergySnapshot: .initial())
        context["appWriteKey"] = "forbidden-app-write"
        context["hevyKey"] = "forbidden-provider"
        let transfer = try #require(WatchConnectionTransfer.parse(context))
        #expect(fixture.settings.applyTransferredContext(transfer))
        #expect(fixture.settings.watchConnectionSource == .iPhone)
        #expect(fixture.settings.configuration?.url.absoluteString == "https://phone-sync.invalid")
        #expect(fixture.settings.readKey == "phone-read")
        #expect(fixture.settings.notificationWriteKey == "phone-alerts")
        #expect(fixture.settings.appWriteKey.isEmpty)
    }

    @Test("Automatic recovery never resurrects retained legacy credentials after migration")
    func missingMigratedProfileNeedsFreshPhoneReply() throws {
        let retired = try JSONEncoder().encode(watchSyncProfile(host: "retired", generation: 70))
        let storage = WatchSyncProfileStore(legacy: retired)
        let fixture = WatchSyncAdapterFixture(storage: storage, generation: 101)
        defer { fixture.clean() }
        #expect(fixture.settings.configuration == nil)
        fixture.settings.requestPhoneConnectionSync()
        #expect(storage.legacyReads.allSatisfy { !$0 })
        #expect(storage.writeCount == 0)
        #expect(fixture.settings.configuration == nil)
        let current = try watchSyncTransfer(host: "current", generation: 3)
        #expect(!fixture.settings.applyTransferredContext(current))
        #expect(storage.writeCount == 0)
        let request = try #require(fixture.settings.beginPhoneSyncRequest())
        fixture.settings.finishPhoneSync(request, transfer: current)
        #expect(fixture.settings.serverURLString == "https://current.invalid")
        #expect(fixture.settings.readKey == "current-read")
        #expect(storage.legacyReads.allSatisfy { !$0 })
        #expect(storage.writeCount == 1)
        let persisted = try JSONDecoder().decode(WatchNotificationConnectionProfile.self, from: #require(storage.current))
        #expect(persisted.connectivityGeneration == 102)
        #expect(persisted.iPhoneConfiguration?.connectivityGeneration == 3)
    }

    @Test("Unlock restores the real phone barrier and rejects an older queued transfer")
    func lockedAdapterRestoresBarrierBeforeQueuedInput() throws {
        let storage = WatchSyncProfileStore(current: try JSONEncoder().encode(watchSyncProfile(host: "known", generation: 8)))
        storage.locked = true
        let fixture = WatchSyncAdapterFixture(storage: storage, generation: 101)
        defer { fixture.clean() }
        #expect(!fixture.settings.applyTransferredContext(try watchSyncTransfer(host: "older", generation: 3)))
        #expect(fixture.settings.configuration == nil)
        #expect(storage.writeCount == 0)
        storage.locked = false
        fixture.settings.requestPhoneConnectionSync()
        #expect(fixture.settings.serverURLString == "https://known.invalid")
        #expect(fixture.settings.readKey == "known-read")
        #expect(storage.writeCount == 0)
        #expect(!fixture.settings.applyTransferredContext(try watchSyncTransfer(host: "older", generation: 3)))
        #expect(fixture.settings.serverURLString == "https://known.invalid")
    }

    @Test("Storage recovery rejects an unsupported scoped snapshot wrapper")
    func unlockedAdapterRejectsUnknownSnapshotWrapper() throws {
        let storage = WatchSyncProfileStore(current: try JSONEncoder().encode(watchSyncProfile(host: "known", generation: 8)))
        storage.locked = true
        let fixture = WatchSyncAdapterFixture(storage: storage, generation: 8)
        defer { fixture.clean() }
        let foreign = RecoveryEnergyDeviceSnapshot(storeInstanceID: "unsupported-cache", revision: 9,
            balance: 65, band: RecoveryEnergyCalculator.band(for: 65), entries: [], sleepState: .notEnabled,
            refreshedAt: Date(timeIntervalSince1970: 1_800_000_000))
        let json: [String: Any] = ["schemaVersion": 999, "connectivityGeneration": 8,
            "snapshot": try JSONSerialization.jsonObject(with: JSONEncoder().encode(foreign))]
        #expect(BodyFigures(folder: fixture.folder).set(try JSONSerialization.data(withJSONObject: json), BodyFigures.energy))
        storage.locked = false
        fixture.settings.requestPhoneConnectionSync()
        #expect(fixture.settings.serverURLString == "https://known.invalid")
        #expect(fixture.settings.recoveryEnergySnapshot.storeInstanceID == "uninitialised")
        #expect(fixture.settings.recoveryEnergySnapshot.entries.isEmpty)
    }

    @Test("An activation failure retries through the actual settings adapter without a button")
    func activationFailureAutomaticallyRetries() async throws {
        let delay = HeldWatchRead(())
        let storage = WatchSyncProfileStore(current: try JSONEncoder().encode(watchSyncProfile(host: "known", generation: 1)))
        let fixture = WatchSyncAdapterFixture(storage: storage, retryDelay: { await delay.get() })
        defer { fixture.clean() }
        // Connectivity was deliberately disabled at construction. This calls
        // the real delegate but cannot activate/contact a device WCSession.
        fixture.settings.session(WCSession.default, activationDidCompleteWith: .notActivated,
                                 error: SkillsAPIError.transport)
        try await delay.waitUntilCalled()
        #expect(fixture.settings.watchConnectionSyncMessage?.contains("retry automatically") == true)
        await delay.release()
        try await waitForWatchSync { fixture.settings.watchConnectionSyncMessage?.hasPrefix("Open Ironroad") == true }
        #expect(fixture.settings.serverURLString == "https://known.invalid")
        #expect(storage.writeCount == 0)
    }

    @Test("The actual WC error callback is safe off-main and schedules automatic retry")
    func backgroundMessageErrorRetriesWithoutActorCrash() async throws {
        let delay = HeldWatchRead(())
        let storage = WatchSyncProfileStore(current: try JSONEncoder().encode(watchSyncProfile(host: "known", generation: 1)))
        let fixture = WatchSyncAdapterFixture(storage: storage, retryDelay: { await delay.get() })
        defer { fixture.clean() }
        let request = try #require(fixture.settings.beginPhoneSyncRequest())
        let handler = ConnectionSettings.makePhoneSyncErrorHandler(for: fixture.settings, requestID: request)
        await Task.detached { handler(SkillsAPIError.transport) }.value
        try await delay.waitUntilCalled()
        #expect(!fixture.settings.isRequestingPhoneConnection)
        #expect(fixture.settings.watchConnectionSyncMessage?.contains("retry automatically") == true)
        await delay.release()
        try await waitForWatchSync { fixture.settings.watchConnectionSyncMessage?.hasPrefix("Open Ironroad") == true }
        #expect(storage.writeCount == 0)
    }

    @Test("The actual WC reply callback is safe off-main and publishes only its current request")
    func backgroundReplyIsScopedAndStaleCompletionCannotReplaceIt() async throws {
        let storage = WatchSyncProfileStore(current: try JSONEncoder().encode(watchSyncProfile(host: "known", generation: 1)))
        let fixture = WatchSyncAdapterFixture(storage: storage)
        defer { fixture.clean() }
        let timedOut = try #require(fixture.settings.beginPhoneSyncRequest())
        fixture.settings.finishPhoneSync(timedOut, transfer: nil)
        let current = try #require(fixture.settings.beginPhoneSyncRequest())
        let handler = ConnectionSettings.makePhoneSyncReplyHandler(for: fixture.settings, requestID: current)
        await Task.detached {
            handler(ConnectionSettings.watchApplicationContext(serverURL: "https://current.invalid",
                readKey: "current-read", notificationWriteKey: "current-alerts", connectivityGeneration: 2,
                recoveryEnergySnapshot: .initial(now: Date(timeIntervalSince1970: 0))))
        }.value
        try await waitForWatchSync { !fixture.settings.isRequestingPhoneConnection }
        #expect(fixture.settings.serverURLString == "https://current.invalid")
        #expect(storage.writeCount == 1)
        fixture.settings.finishPhoneSync(timedOut, transfer: try watchSyncTransfer(host: "retired-reply", generation: 99))
        #expect(fixture.settings.serverURLString == "https://current.invalid")
        #expect(storage.writeCount == 1)
        #expect(fixture.settings.watchConnectionSyncMessage == nil)
    }

    @Test("Sound follows only current companion replies and increasing same-source context revisions")
    func soundAuthorityAndStaleReply() throws {
        let storage = WatchSyncProfileStore(current: try JSONEncoder().encode(watchSyncProfile(host: "known", generation: 1)))
        let fixture = WatchSyncAdapterFixture(storage: storage)
        defer { fixture.clean() }
        let firstSource = UUID()
        var first = try watchSyncTransfer(host: "known", generation: 1)
        first.sound = .init(sourceID: firstSource, revision: 9, enabled: true)
        _ = fixture.settings.applyTransferredContext(first)
        #expect(!fixture.settings.soundsEnabled, "A cached context cannot establish new preference authority.")
        let request = try #require(fixture.settings.beginPhoneSyncRequest())
        fixture.settings.finishPhoneSync(request, transfer: first)
        #expect(fixture.settings.soundsEnabled)
        var newer = first
        newer.sound = .init(sourceID: firstSource, revision: 10, enabled: false)
        _ = fixture.settings.applyTransferredContext(newer)
        #expect(!fixture.settings.soundsEnabled)
        _ = fixture.settings.applyTransferredContext(first)
        #expect(!fixture.settings.soundsEnabled)
        let retired = try #require(fixture.settings.beginPhoneSyncRequest())
        fixture.settings.finishPhoneSync(retired, transfer: nil)
        let current = try #require(fixture.settings.beginPhoneSyncRequest())
        var replacement = first
        replacement.sound = .init(sourceID: UUID(), revision: 0, enabled: true)
        fixture.settings.finishPhoneSync(current, transfer: replacement)
        #expect(fixture.settings.soundsEnabled)
        var stale = first
        stale.sound = .init(sourceID: firstSource, revision: 100, enabled: false)
        fixture.settings.finishPhoneSync(retired, transfer: stale)
        _ = fixture.settings.applyTransferredContext(stale)
        #expect(fixture.settings.soundsEnabled)
        #expect(storage.writeCount == 0, "Sound must not rewrite credentials or change account generations.")
    }

    @Test("A lost seen response survives Watch relaunch and retires the same scoped ID")
    func receiptRetryIsDurableOnWatch() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let outcome = try watchLevelOutcome()
        let firstAPI = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        await firstAPI.setReceiptError(.transport)
        let storage = WatchSeenReceiptStorage.disk(rootURL: fixture.root)
        let first = nativeWatchCoordinator(settings: fixture.settings, api: firstAPI, storage: storage)
        await first.openResult(eventID: outcome.id)
        let captured = try #require(first.presentedOutcome?.canonical)
        await first.didRenderCanonical(captured)
        let scope = ReadRequestIdentity.current(fixture.settings).scope
        #expect(try storage.load(scope) == [outcome.id])
        let secondAPI = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        let restored = nativeWatchCoordinator(settings: fixture.settings, api: secondAPI, storage: storage)
        await restored.retryPendingReceipts()
        #expect(await firstAPI.markedEventIDs() == [outcome.id])
        #expect(await secondAPI.markedEventIDs() == [outcome.id])
        #expect(try storage.load(scope).isEmpty)
        #expect(restored.receiptSyncMessage == nil)
    }

    @Test("A failed local intent write prevents seen POST and remains retryable")
    func receiptIntentFailureDoesNotPost() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let outcome = try watchLevelOutcome()
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        let disk = WatchSeenReceiptStorage.memory()
        var refusesWrite = true
        let storage = WatchSeenReceiptStorage(load: disk.load, save: { ids, scope in
            if refusesWrite { throw ReadSnapshotCacheError.cannotSave }
            try disk.save(ids, scope)
        })
        let coordinator = nativeWatchCoordinator(settings: fixture.settings, api: api, storage: storage)
        await coordinator.openResult(eventID: outcome.id)
        await coordinator.didRenderCanonical(try #require(coordinator.presentedOutcome?.canonical))
        #expect(await api.markedEventIDs().isEmpty)
        #expect(coordinator.receiptSyncMessage?.contains("could not be saved") == true)
        refusesWrite = false
        await coordinator.retryPendingReceipts()
        #expect(await api.markedEventIDs() == [outcome.id])
    }

    @Test("Native Retry uses the current fallback and ignores a retired presentation")
    func nativeRetryUsesCapturedFallback() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let outcome = try watchLevelOutcome()
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        let coordinator = nativeWatchCoordinator(settings: fixture.settings, api: api)
        let fallback = WatchOutcomePresentation.connectionRequired(eventID: outcome.id, envelope: nil)
        coordinator.presentedOutcome = fallback
        let captured = try #require(coordinator.recoveryIdentity(for: fallback))
        await coordinator.retry(captured)
        #expect(coordinator.presentedOutcome?.canonical?.item == .outcome(outcome))
        await coordinator.retry(captured)
        #expect(await api.outcomeRequestCount() == 1)
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("Native dismissal cancels a held retry and cannot reopen the result")
    func dismissHeldNativeRetry() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let outcome = try watchLevelOutcome()
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome], holdOutcome: true)
        let coordinator = nativeWatchCoordinator(settings: fixture.settings, api: api)
        let fallback = WatchOutcomePresentation.connectionRequired(eventID: outcome.id, envelope: nil)
        coordinator.presentedOutcome = fallback
        let captured = try #require(coordinator.recoveryIdentity(for: fallback))
        let task = Task { await coordinator.retry(captured) }
        await api.waitUntilOutcomeHeld()
        coordinator.presentedOutcome = nil
        await api.releaseOutcome()
        await task.value
        #expect(coordinator.presentedOutcome == nil)
        #expect(await api.markedEventIDs().isEmpty)
    }

    @Test("A failed receipt-journal read cannot overwrite unknown durable intents")
    func failedReceiptLoadMustMergeBeforeSaving() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let a = try watchLevelOutcome(id: watchEventID(71))
        let b = try watchLevelOutcome(id: watchEventID(72))
        let scope = ReadRequestIdentity.current(fixture.settings).scope
        let disk = WatchSeenReceiptStorage.disk(rootURL: fixture.root)
        try disk.save([a.id], scope)
        var loadFails = true
        let storage = WatchSeenReceiptStorage(load: { scope in
            if loadFails { throw ReadSnapshotCacheError.unreadable }
            return try disk.load(scope)
        }, save: disk.save)
        let api = WatchOutcomeAPIFake(outcomes: [a.id: a, b.id: b])
        let coordinator = nativeWatchCoordinator(settings: fixture.settings, api: api, storage: storage)
        await coordinator.openResult(eventID: b.id)
        await coordinator.didRenderCanonical(try #require(coordinator.presentedOutcome?.canonical))
        #expect(await api.markedEventIDs().isEmpty)
        #expect(try disk.load(scope) == [a.id])
        loadFails = false
        await coordinator.retryPendingReceipts()
        #expect(Set(await api.markedEventIDs()) == [a.id, b.id])
        #expect(try disk.load(scope).isEmpty)
        let relaunched = nativeWatchCoordinator(settings: fixture.settings, api: api, storage: disk)
        await relaunched.retryPendingReceipts()
        #expect(Set(await api.markedEventIDs()) == [a.id, b.id])
        #expect(await api.markedEventIDs().count == 2)
    }

    @Test("An equal fallback after connection retirement cannot revive the old Retry")
    func oldFallbackCannotRetryAfterConnectionRetirement() async throws {
        for rotatesReadKey in [false, true] {
            let fixture = WatchReadFixture()
            defer { fixture.clean() }
            let outcome = try watchLevelOutcome()
            let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
            let coordinator = nativeWatchCoordinator(settings: fixture.settings, api: api)
            let fallback = WatchOutcomePresentation.connectionRequired(eventID: outcome.id, envelope: nil)
            coordinator.presentedOutcome = fallback
            let captured = try #require(coordinator.recoveryIdentity(for: fallback))
            #expect(applyWatchPhoneFixture(fixture.settings, serverURLString: fixture.settings.serverURLString,
                readKey: rotatesReadKey ? "new-read-fixture" : fixture.settings.readKey,
                notificationWriteKey: "new-alerts-fixture"))
            coordinator.presentedOutcome = .connectionRequired(eventID: outcome.id, envelope: nil)
            #expect(!coordinator.isCurrentRecovery(captured))
            await coordinator.retry(captured)
            #expect(await api.outcomeRequestCount() == 0)
            #expect(coordinator.presentedOutcome?.canonical == nil)
        }
    }

    @Test("Dismissing and reopening the same fallback cannot revive a held Retry")
    func oldFallbackCannotRetryAfterReopen() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        let outcome = try watchLevelOutcome()
        let api = WatchOutcomeAPIFake(outcomes: [outcome.id: outcome])
        let coordinator = nativeWatchCoordinator(settings: fixture.settings, api: api)
        let fallback = WatchOutcomePresentation.connectionRequired(eventID: outcome.id, envelope: nil)
        coordinator.presentedOutcome = fallback
        let captured = try #require(coordinator.recoveryIdentity(for: fallback))
        coordinator.presentedOutcome = nil
        coordinator.presentedOutcome = .connectionRequired(eventID: outcome.id, envelope: nil)
        #expect(!coordinator.isCurrentRecovery(captured))
        await coordinator.retry(captured)
        #expect(await api.outcomeRequestCount() == 0)
        #expect(coordinator.presentedOutcome?.canonical == nil)
    }

    @Test("Retry clears a recovered empty-journal read error without posting")
    func recoveredEmptyJournalClearsReadError() async throws {
        let fixture = WatchReadFixture()
        defer { fixture.clean() }
        var loadFails = true
        let storage = WatchSeenReceiptStorage(load: { _ in
            if loadFails { throw ReadSnapshotCacheError.unreadable }
            return []
        }, save: { _, _ in Issue.record("An empty recovered journal needs no save") })
        let api = WatchOutcomeAPIFake()
        let coordinator = nativeWatchCoordinator(settings: fixture.settings, api: api, storage: storage)
        #expect(coordinator.receiptSyncMessage?.contains("could not be loaded") == true)
        loadFails = false
        await coordinator.retryPendingReceipts()
        #expect(coordinator.receiptSyncMessage == nil)
        #expect(await api.markedEventIDs().isEmpty)
    }
}

@MainActor
private struct WatchReadFixture {
    let settings: ConnectionSettings
    let suite = "watch-native-reads-\(UUID().uuidString)"
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var historyCache: ReadSnapshotCache<WorkoutListPayload> { .history(rootURL: root) }
    init() {
        let defaults = UserDefaults(suiteName: suite)!
        settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil })
        _ = applyWatchPhoneFixture(settings, serverURLString: "https://watch-read.invalid", readKey: "watch-read-fixture",
            notificationWriteKey: "watch-notification-fixture")
    }
    func clean() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }
}

/// Test setup enters through the same least-privilege transfer seam as WCSession.
@MainActor
func applyWatchPhoneFixture(_ settings: ConnectionSettings, serverURLString: String,
                            readKey: String, notificationWriteKey: String) -> Bool {
    let context = ConnectionSettings.watchApplicationContext(serverURL: serverURLString,
        readKey: readKey, notificationWriteKey: notificationWriteKey,
        connectivityGeneration: Int64(settings.configurationVersion + 1), recoveryEnergySnapshot: .initial())
    guard let transfer = WatchConnectionTransfer.parse(context) else { return false }
    return settings.applyTransferredContext(transfer)
}

@MainActor
private final class WatchSyncProfileStore {
    var current: Data?
    let legacy: Data?
    var locked = false
    private(set) var legacyReads: [Bool] = []
    private(set) var writeCount = 0

    init(current: Data? = nil, legacy: Data? = nil) {
        self.current = current
        self.legacy = legacy
    }

    func read(allowLegacy: Bool) -> ConnectionSettings.KeychainDataLoadResult {
        legacyReads.append(allowLegacy)
        if locked { return .unavailable(errSecInteractionNotAllowed) }
        if let current { return .found(current) }
        if allowLegacy, let legacy {
            // Model the loader's real migration side effect. This must never
            // run after the migration-complete marker has been saved.
            current = legacy
            writeCount += 1
            return .found(legacy)
        }
        return .missing
    }

    func write(_ data: Data) -> OSStatus {
        guard !locked else { return errSecInteractionNotAllowed }
        current = data
        writeCount += 1
        return errSecSuccess
    }
}

@MainActor
private struct WatchSyncAdapterFixture {
    let suite = "watch-phone-sync-\(UUID().uuidString)"
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("watch-phone-sync-\(UUID().uuidString)", isDirectory: true)
    let defaults: UserDefaults
    let settings: ConnectionSettings

    init(storage: WatchSyncProfileStore, generation: Int64 = 0,
         retryDelay: @escaping @Sendable () async throws -> Void = {
             try await Task.sleep(for: .seconds(3))
         }) {
        let defaults = UserDefaults(suiteName: suite)!
        self.defaults = defaults
        defaults.set(true, forKey: "ironroad.watchConnectionProfile.v2.migrated")
        defaults.set(generation, forKey: "ironroad.connectivityGeneration.v1")
        settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: true, bundledCredentials: { _ in nil },
            watchProfileLoader: { storage.read(allowLegacy: $0) },
            watchProfileWriter: { storage.write($0) }, playersFolder: folder, phoneSyncRetryDelay: retryDelay)
    }

    func clean() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }
}

private func watchSyncProfile(host: String, generation: Int64) -> WatchNotificationConnectionProfile {
    .init(serverURL: "https://\(host).invalid", readKey: "\(host)-read",
          notificationWriteKey: "\(host)-alerts", connectivityGeneration: generation)
}

private func watchSyncTransfer(host: String, generation: Int64) throws -> WatchConnectionTransfer {
    try #require(WatchConnectionTransfer.parse(ConnectionSettings.watchApplicationContext(
        serverURL: "https://\(host).invalid", readKey: "\(host)-read", notificationWriteKey: "\(host)-alerts",
        connectivityGeneration: generation, recoveryEnergySnapshot: .initial(now: Date(timeIntervalSince1970: 0)))))
}

@MainActor
private func waitForWatchSync(_ predicate: () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(5)
    while !predicate(), Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
    try #require(predicate())
}

private actor HeldWatchRead<Value: Sendable> {
    let value: Value
    private var called = false
    private var continuation: CheckedContinuation<Value, Never>?
    init(_ value: Value) { self.value = value }
    func get() async -> Value {
        called = true
        return await withCheckedContinuation { continuation = $0 }
    }
    func release() { continuation?.resume(returning: value); continuation = nil }
    func waitUntilCalled() async throws {
        let deadline = Date().addingTimeInterval(5)
        while !called && Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        try #require(called)
    }
}

private func watchHistoryReadFixture(id: String = "watch-workout") -> WorkoutListPayload {
    .init(workouts: [.init(id: id, title: "Watch workout", startedAt: nil,
        endedAt: Date(timeIntervalSince1970: 1_800_000_000), exerciseCount: 1,
        attributions: [.init(skill: .chest, xp: 83)], detailsAvailable: true)])
}

private func watchSkillsReadFixture(chestXP: Int) -> SkillsPayload {
    .init(skills: Skill.allCases.map { skill in
        let xp = skill == .chest ? chestXP : 0
        return .init(skill: skill.rawValue, displayName: skill.displayName,
            level: LevelCurve.level(forXP: xp), earnedXP: Double(xp), grantedXP: 0,
            totalXP: Double(xp), xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: xp), progress: 0)
    }, totalLevel: 14 + LevelCurve.level(forXP: chestXP))
}

private func watchUnreadPage(_ items: [ProgressionInboxItem]) throws -> WorkoutOutcomeListPayload {
    struct Page: Encodable {
        let schemaVersion = 1
        let items: [ProgressionInboxItem]
        let outcomes: [WorkoutOutcomePayload]
        let unseenCount: Int
        let hasMore = false
    }
    return try APIJSONCoding.decode(WorkoutOutcomeListPayload.self, from: APIJSONCoding.encode(
        Page(items: items, outcomes: items.compactMap(\.workoutOutcome), unseenCount: items.count)))
}

private actor HeldWatchSkillSequence {
    private(set) var calls = 0
    private var held: CheckedContinuation<SkillsPayload, Never>?
    func read() async -> SkillsPayload {
        calls += 1
        if calls == 1 { return await withCheckedContinuation { held = $0 } }
        return watchSkillsReadFixture(chestXP: 83)
    }
    func waitUntilHeld() async throws {
        let deadline = Date().addingTimeInterval(5)
        while held == nil && Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        try #require(held != nil)
    }
    func release() { held?.resume(returning: watchSkillsReadFixture(chestXP: 0)); held = nil }
}

/// Returns the scripted responses in order (the last repeats), holding the named calls until released.
private actor WatchScriptedSkillReads {
    private let responses: [SkillsPayload]
    private let heldCalls: Set<Int>
    private(set) var calls = 0
    private var held: CheckedContinuation<Void, Never>?
    init(_ responses: [SkillsPayload], holding heldCalls: Set<Int>) {
        self.responses = responses
        self.heldCalls = heldCalls
    }
    func read() async -> SkillsPayload {
        calls += 1
        let call = calls
        if heldCalls.contains(call) { await withCheckedContinuation { held = $0 } }
        return responses[min(call, responses.count) - 1]
    }
    func waitUntilHeld() async throws {
        let deadline = Date().addingTimeInterval(5)
        while held == nil && Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        try #require(held != nil)
    }
    func release() { held?.resume(); held = nil }
}

@MainActor
private final class WatchWarningRecorder {
    private(set) var sawWarning = false
    func record(_ snapshots: [SkillSnapshot]) {
        if snapshots.contains(where: { $0.decayWarning != nil }) { sawWarning = true }
    }
}

private func watchSkillForecastFixture(at generatedAt: Date) -> SkillsPayload {
    let base = watchSkillsReadFixture(chestXP: 174)
    return SkillsPayload(skills: base.skills, totalLevel: base.totalLevel,
        decayForecast: .init(generatedAt: generatedAt, skills: [
            .init(skill: .chest, totalXPBefore: 174, totalXPAfter: 83, levelBefore: 3, levelAfter: 2)
        ]))
}

@MainActor
private func watchForecastHub(_ fixture: WatchReadFixture, reads: WatchScriptedSkillReads, now: Date,
                              api: WatchOutcomeAPIFake) throws
    -> (WatchWorkoutHub, SkillGridViewModel, WatchResultStore, WatchNotificationCoordinator) {
    let coordinator = nativeWatchCoordinator(settings: fixture.settings, api: api)
    let skills = SkillGridViewModel(settings: fixture.settings, cache: .skills(rootURL: fixture.root),
        now: { now }, warningSleep: { _ in try await Task.sleep(for: .seconds(60)) },
        request: { _, _ in await reads.read() })
    let history = WatchWorkoutListViewModel(settings: fixture.settings, cache: fixture.historyCache,
        request: { _, _ in watchHistoryReadFixture() })
    let source = WatchScopedRead(settings: fixture.settings,
        cache: ReadSnapshotCache<WorkoutSyncPayload>.syncStatus(rootURL: fixture.root),
        validate: ReadPayloadValidation.syncStatus, request: { _, _ in .init(configured: true) })
    let empty = try watchUnreadPage([])
    let results = WatchResultStore(settings: fixture.settings, rootURL: fixture.root,
        request: { _, _ in empty })
    let hub = WatchWorkoutHub(settings: fixture.settings, notifications: coordinator,
        skills: skills, history: history, source: source, results: results,
        sleep: { _ in try await Task.sleep(for: .seconds(60)) })
    return (hub, skills, results, coordinator)
}

@MainActor
private func nativeWatchCoordinator(settings: ConnectionSettings, api: WatchOutcomeAPIFake,
                                    storage: WatchSeenReceiptStorage = .memory()) -> WatchNotificationCoordinator {
    let coordinator = WatchNotificationCoordinator(center: WatchNotificationCenterFake(state: .denied),
        application: WatchRemoteApplicationFake(), haptics: WatchHapticFake(),
        installation: .init(platform: .watchos, storage: WatchMemoryInstallationStorage()),
        environmentProvider: { nil }, appVersion: "test", receiptStorage: storage)
    coordinator.configure(settings: settings, clientFactory: { _, _, _ in api }, retryImmediately: false)
    return coordinator
}

private func watchDetailReadFixture() -> WorkoutDetailPayload {
    .init(id: "watch-workout", title: "Watch workout", startedAt: nil,
        endedAt: Date(timeIntervalSince1970: 1_800_000_000),
        attributions: [.init(skill: .chest, xp: 83)], exercises: [],
        detailsAvailable: true, detailMessage: nil)
}

@Suite("Watch outcome facts")
struct WatchOutcomeFactsTests {
    @Test("Haptics distinguish zero XP, an ordinary result, and a level transition")
    func hapticSelection() throws {
        #expect(WatchOutcomeFeedback.haptic(for: try watchZeroOutcome()) == .none)
        #expect(WatchOutcomeFeedback.haptic(for: try watchOrdinaryOutcome()) == .success)
        #expect(WatchOutcomeFeedback.haptic(for: try watchLevelOutcome()) == .levelUp)
        // Chest climbs back to 4; Triceps was never at 2, until it was.
        #expect(WatchOutcomeFeedback.haptic(for: try watchLevelOutcome(bests: [.chest: 6])) == .levelUp)
        let regained = try watchLevelOutcome(bests: [.chest: 6, .triceps: 2])
        #expect(WatchOutcomeFeedback.haptic(for: regained) == .success)
        #expect(WatchLevelUpGain.gains(in: .outcome(regained)).map(\.congratulations) == ["Back to level 4", "Back to level 2"])
    }

    @Test("Schema two level-up haptic includes an actual collateral skill increase")
    func collateralLevelHaptic() throws {
        let outcome = try watchCurrentStatsOutcome()
        #expect(outcome.skillAwards.allSatisfy { $0.levelAfter == $0.levelBefore })
        #expect(outcome.progression?.levelIncreases.map(\.skill) == [.endurance])
        #expect(WatchOutcomeFeedback.haptic(for: outcome) == .levelUp)
    }

    @Test("A skill reaching 99 has the largest of the Watch's three taps")
    func ninetyNineHaptic() throws {
        let outcome = try watchCurrentStatsOutcome(enduranceXP: Double(LevelCurve.xp(forLevel: 99)))
        #expect(outcome.progression?.levelIncreases.map(\.levelAfter) == [99])
        #expect(WatchOutcomeFeedback.haptic(for: outcome) == WatchOutcomeHaptic(.large))
    }

    @Test("A won pet has the largest tap, with a level or without, and a corrected workout none")
    func wonPetHaptic() throws {
        for outcome in [try watchOrdinaryOutcome(), try watchLevelOutcome(), try watchZeroOutcome()] {
            #expect(WatchOutcomeFeedback.haptic(for: outcome) != WatchOutcomeHaptic(.large))
            #expect(WatchOutcomeFeedback.haptic(for: watchOutcomeCopy(outcome, seenAt: nil, petWins: [.chest])) == WatchOutcomeHaptic(.large))
        }
        #expect(WatchOutcomeFeedback.haptic(for: .correction(try watchCorrection())) == .none)
    }

    @Test("A lamp taps by its size, and one found to have landed already does not tap again")
    func lampHaptics() {
        func rub(_ grade: LampGrade, duplicate: Bool = false) -> LampSpendResponse {
            .init(requestID: "rub", itemID: grade.itemID.rawValue, skill: .chest, quantity: 1, xpByLamp: [12],
                  levelBefore: 40, levelAfter: 40, bag: .init(stacks: [], worn: [], coins: 0), duplicate: duplicate)
        }
        for (grade, size) in [(LampGrade.lesser, CelebrationSize.small), (.greater, .medium), (.radiant, .large)] {
            #expect(WatchOutcomeFeedback.haptic(for: rub(grade), isCheck: false) == WatchOutcomeHaptic(size))
            #expect(WatchOutcomeFeedback.haptic(for: rub(grade), isCheck: true) == WatchOutcomeHaptic(size))
        }
        #expect(WatchOutcomeFeedback.haptic(for: rub(.radiant, duplicate: true), isCheck: true) == .none)
    }

    @Test("Raw workout XP is separate from signed and collateral current Stats")
    func rawAwardAndCurrentStatsRemainSeparate() throws {
        let outcome = try watchCurrentStatsOutcome()
        let facts = WatchProgressionFacts(item: .outcome(outcome))
        #expect(facts.workoutXP == 250)
        #expect(outcome.skillAwards.map(\.xpAwarded) == [250])
        #expect(facts.stats.map(\.skill) == [.chest, .endurance, .prayer])
        #expect(facts.stats.map(\.xpChange) == [5, 100, -100])
        #expect(facts.stats.map(\.levelChange) == [0, 1, -1])
        #expect(facts.snapshotAt == outcome.finalizedAt)
        #expect(facts.revealsWorkout)
    }

    @Test("A skill that faded by under one XP is not a change; an awarded skill is always listed")
    func fadingBelowOneXPIsNotListed() throws {
        let facts = WatchProgressionFacts(item: .outcome(try watchFlatRideOutcome()))
        #expect(facts.stats.map(\.skill) == [.endurance])
    }

    @Test("Decreases never trigger a level-up haptic even with a positive raw award")
    func decreasingStatsAreNotALevelUp() throws {
        let outcome = try watchCurrentStatsOutcome(collateralIncrease: false)
        #expect(outcome.totalLevelAfter < outcome.totalLevelBefore)
        #expect(WatchOutcomeFeedback.haptic(for: outcome) == .success)
    }

    @Test("Decay forecasts remain future facts without earned XP or celebration")
    func decayDigestFactsAreForecasts() throws {
        let digest = try watchDecayDigest()
        let item = ProgressionInboxItem.decayDigest(digest)
        let facts = WatchProgressionFacts(item: item)
        #expect(!facts.revealsWorkout && facts.workoutXP == nil)
        #expect(facts.forecastAt == digest.forecastAt)
        #expect(facts.snapshotAt == digest.occurredAt)
        #expect(facts.stats == digest.skills)
        #expect(WatchOutcomeFeedback.haptic(for: item) == .none)
        #expect(WatchLevelUpGain.gains(in: item).isEmpty)
        #expect(item.presentation.actionIdentifier == .viewSkill)
    }

    @Test("Corrections have immediate neutral facts and no workout XP or celebration")
    func correctionFactsAreNeutral() throws {
        let correction = try watchCorrection()
        let item = ProgressionInboxItem.correction(correction)
        let facts = WatchProgressionFacts(item: item)
        #expect(!facts.revealsWorkout)
        #expect(facts.workoutXP == nil)
        #expect(facts.stats.map(\.levelChange) == [-1, 1])
        #expect(facts.stats.map(\.xpChange) == [-100, 100])
        #expect(WatchOutcomeFeedback.haptic(for: item) == .none)
        #expect(item.presentation == correction.presentation)
    }

    @Test("Native Watch Stats components render visible pixels for visual inspection")
    @MainActor
    func renderCurrentStatsAndCorrectionLayouts() throws {
        let coordinator = WatchNotificationCoordinator(
            center: WatchNotificationCenterFake(state: .denied), application: WatchRemoteApplicationFake(),
            haptics: WatchHapticFake(), installation: NotificationInstallation(
                platform: .watchos, storage: WatchMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "test"
        )
        let samples: [(String, ProgressionInboxItem)] = [
            ("watch-current-stats.png", .outcome(try watchCurrentStatsOutcome())),
            ("watch-correction.png", .correction(try watchCorrection())),
            ("watch-decay-digest.png", .decayDigest(try watchDecayDigest()))
        ]
        for (name, item) in samples {
            let screen = WatchWorkoutOutcomeScreen(
                presentation: .canonical(.init(item: item, generation: 0, id: UUID())),
                coordinator: coordinator, onAction: { _ in }
            )
            // ImageRenderer does not draw Watch ScrollView backing views.
            // Export the actual shared Stats component and reject blank images.
            let content = screen.currentStats(WatchProgressionFacts(item: item))
            .environment(\.colorScheme, .dark)
            .frame(width: 198, height: 242)
            .background(IronroadStyle.background)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            #expect(image.width == 396 && image.height == 484)
            let data = try #require(image.dataProvider?.data)
            let bytes = Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
            let colours = Set(stride(from: 0, to: bytes.count - 3, by: 4).map { bytes[$0..<($0 + 4)] })
            #expect(colours.count > 20)
            let directory = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let output = directory.appendingPathComponent(name)
            let destination = try #require(CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
        }
    }

    /// Vision is not on the Watch, so the drawn summary is compared with the
    /// same one a day later at each of its two times.
    @Test("A result is dated by its workout, not by when it was scored")
    @MainActor
    func resultIsDatedByItsWorkout() throws {
        let outcome = try watchOrdinaryOutcome()
        let nextDay = outcome.finalizedAt.addingTimeInterval(86_400)
        let shown = try summaryPicture(outcome)
        // Compared outside #expect, which on failure would work out the
        // difference between two whole pictures.
        let followsTheScoring = try summaryPicture(watchOutcomeCopy(outcome, seenAt: nil, finalizedAt: nextDay)) != shown
        let followsTheWorkout = try summaryPicture(watchOutcomeCopy(outcome, seenAt: nil, occurredAt: nextDay)) != shown
        #expect(!followsTheScoring)
        #expect(followsTheWorkout)
    }

    /// A run, ride or row inside a Hevy workout is paid under an id of its own, so a workout
    /// of nothing else has no XP to show itself. Its sentence says what was earned.
    @Test("A workout of one row shows its sentence, never +0 workout XP")
    @MainActor
    func rowOnlyWorkout() throws {
        let outcome = try watchRowOnlyOutcome()
        #expect(WatchProgressionFacts(item: .outcome(outcome)).workoutXP == nil)
        #expect(WatchOutcomeFeedback.haptic(for: outcome) == .success)
        let followsTheSentence = try summaryPicture(watchRowOnlyOutcome(earned: "744")) != summaryPicture(outcome)
        #expect(followsTheSentence)
    }

    @Test("A result that won a pet names it, one line a pet")
    @MainActor
    func wonPets() throws {
        let outcome = try watchOrdinaryOutcome()
        func picture(_ pets: [Skill]) throws -> Data { try summaryPicture(watchOutcomeCopy(outcome, seenAt: nil, petWins: pets)) }
        // Each line makes the summary taller.
        let sizes = try [[], [.chest], [.chest, .back]].map { try picture($0).count }
        #expect(sizes == sizes.sorted() && Set(sizes).count == 3)
        let namesTheSkill = try picture([.chest]) != picture([.back])
        #expect(namesTheSkill)
    }

    /// A result keeps the words it was stored with, which say that its box waits. The player may
    /// open it on the iPhone, and then only the server's list can tell the Watch.
    @Test("A result's box is open once the server lists it so", arguments: [false, true])
    func boxOpenedOnTheIPhone(clue: Bool) throws {
        let outcome = try watchBoxOutcome(clue: clue), container = clue ? "clue casket" : "loot box"
        // Without a list, or with one that a later reading could not renew, nobody knows whether it waits.
        for (list, isKnownShut) in [(WorkoutLogDrops.none, false), (try watchBoxList(.unopened), false), (try watchBoxList(.unopened), true)] {
            let box = WatchResultBox(outcome: outcome, drops: list, isKnownShut: isKnownShut)
            #expect(box.reveal?.isShut == true)
            #expect(box.words.body == (isKnownShut ? "A \(container) from Evening row is waiting." : "Evening row brought a \(container)."))
            #expect(box.button == .openBox)
            #expect(box.buttonTitle == (clue ? "Open casket" : "Open loot"))
        }
        let box = WatchResultBox(outcome: outcome, drops: try watchBoxList(.opened))
        #expect(box.reveal?.state == .opened(.init(workoutID: "evening-row", items: [.init(itemID: "lamp_lesser", quantity: 2)],
                                                   alreadyOpened: true)))
        #expect(box.reveal?.casket == (clue ? .clue : .loot))
        #expect(box.words.body == "The \(container) from Evening row is open.")
        #expect(box.button == .inventory)
        #expect(box.buttonTitle == "View inventory")
    }

    @Test("A result that leads with a level offers its box first, then its own button")
    func levelUpWithABox() throws {
        let outcome = try watchBoxOutcome(levelsUp: true)
        let shut = try WatchResultBox(outcome: outcome, drops: watchBoxList(.unopened))
        #expect(shut.button == .openBox && shut.buttonTitle == "Open loot")
        let open = try WatchResultBox(outcome: outcome, drops: watchBoxList(.opened))
        #expect(open.button == .stored && open.buttonTitle == "View levels")
        #expect(open.reveal?.isShut == false)
        #expect([shut.words, open.words] == [outcome.presentation, outcome.presentation])
    }

    @Test("A result without a box keeps its button")
    func noBox() throws {
        let box = WatchResultBox(outcome: try watchRowOnlyOutcome(), drops: .none)
        #expect(box.reveal == nil)
        #expect(box.button == .stored && box.buttonTitle == "View the log")
    }

    @Test("An open box shows what was in it, and a shut one does not")
    @MainActor
    func openBoxShowsItsItems() throws {
        func box(_ state: SessionDropBundleState, of itemID: String) throws -> WatchResultBox {
            try WatchResultBox(outcome: watchBoxOutcome(), drops: watchBoxList(state, itemID: itemID))
        }
        func pixels(_ content: some View, _ name: String) throws -> Data {
            let renderer = ImageRenderer(content: content.frame(width: 198).environment(\.colorScheme, .dark).background(.black))
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            Attachment.record(try #require(UIImage(cgImage: image).pngData()), named: "watch-box-\(name).png")
            return try #require(image.dataProvider?.data) as Data
        }
        func open(_ itemID: String) throws -> Data {
            let opened = try #require(try box(.opened, of: itemID).opened)
            return try pixels(WatchResultBoxPlate(casket: .loot, opened: opened), "open-\(itemID)")
        }
        let tellsThemApart = try open("lamp_lesser") != open("leather_hood")
        #expect(tellsThemApart)
        // The list already names what is in a shut box. The result must not, nor the page with the chest.
        func shut(_ itemID: String) throws -> Data {
            let box = try box(.unopened, of: itemID)
            #expect(box.opened == nil)
            return try pixels(WatchBoxChest(reveal: #require(box.reveal), isKnownShut: true, open: {}), "shut-\(itemID)")
        }
        let givesItAway = try shut("lamp_lesser") != shut("leather_hood")
        #expect(!givesItAway)
    }

    @MainActor
    private func summaryPicture(_ outcome: WorkoutOutcomePayload) throws -> Data {
        let coordinator = WatchNotificationCoordinator(
            center: WatchNotificationCenterFake(state: .denied), application: WatchRemoteApplicationFake(),
            haptics: WatchHapticFake(), installation: NotificationInstallation(
                platform: .watchos, storage: WatchMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "test"
        )
        let screen = WatchWorkoutOutcomeScreen(
            presentation: .canonical(.init(item: .outcome(outcome), generation: 0, id: UUID())),
            coordinator: coordinator, onAction: { _ in }
        )
        let renderer = ImageRenderer(content: screen.finalSummary(outcome).frame(width: 198)
            .environment(\.colorScheme, .dark).background(.black))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        Attachment.record(try #require(UIImage(cgImage: image).pngData()), named: "watch-result.png")
        return try #require(image.dataProvider?.data) as Data
    }

    @Test("Arbitrary valid stored presentation copy passes through unchanged")
    func frozenCopyPassesThrough() throws {
        let presentation = WorkoutOutcomePresentationPayload(
            contentVersion: 91,
            category: .levelUp,
            categoryIdentifier: .levelUp,
            title: "Server words ✦ exactly",
            body: "A peculiar but valid frozen sentence; 1 → 4.",
            iconToken: .skill(.chest),
            actionIdentifier: .viewLevels,
            actionTitle: "Stored action copy",
            route: .workoutOutcome
        )
        let outcome = try watchLevelOutcome(presentation: presentation)
        let facts = WatchProgressionFacts(item: .outcome(outcome))
        #expect(facts.item.presentation == presentation)
        #expect(facts.item.presentation.title == "Server words ✦ exactly")
        #expect(facts.item.presentation.actionTitle == "Stored action copy")
    }
}

@MainActor
@Suite("Watch level-up presentation")
struct WatchLevelUpMessageTests {
    @Test("Only canonical actual increases produce ordered Watch congratulations")
    func canonicalGainFacts() throws {
        let legacy = WatchLevelUpGain.gains(in: .outcome(try watchLevelOutcome()))
        #expect(legacy.map(\.subject) == [.skill(.chest), .skill(.triceps)])
        #expect(legacy.map(\.before) == [1, 1])
        #expect(legacy.map(\.after) == [4, 2])
        #expect(legacy[0].congratulations == "Congratulations!")
        #expect(legacy[1].newLevel == "Your Triceps level is now 2.")
        let current = WatchLevelUpGain.gains(in: .outcome(try watchCurrentStatsOutcome()))
        #expect(current.map(\.subject) == [.skill(.endurance)])
        #expect(current[0].congratulations == "Congratulations!")
        #expect(WatchLevelUpGain.gains(in: .outcome(try watchCurrentStatsOutcome(collateralIncrease: false))).isEmpty)
        #expect(WatchLevelUpGain.gains(in: .outcome(try watchOrdinaryOutcome())).isEmpty)
        #expect(WatchLevelUpGain.gains(in: .outcome(try watchZeroOutcome())).isEmpty)
        #expect(WatchLevelUpGain.gains(in: .correction(try watchCorrection())).isEmpty)
    }

    @Test("A large jump produces one complete card per skill, with all receipt facts available")
    func largeJumpHasOneMaximumLevelCard() throws {
        let outcome = try watchMaximumLevelOutcome()
        let gains = WatchLevelUpGain.gains(in: .outcome(outcome))
        #expect(gains.map(\.subject) == [.skill(.chest), .skill(.triceps)])
        #expect(gains.map(\.newLevel) == ["Your Chest level is now 30.", "Your Triceps level is now 12."])
        #expect(gains.allSatisfy { $0.congratulations == "Congratulations!" })
        let facts = WatchProgressionFacts(item: .outcome(outcome))
        #expect(facts.workoutXP == outcome.totalXP)
        #expect(facts.item.workoutOutcome?.skillAwards == outcome.skillAwards)
    }

    @Test("Same-ID upgrades expose the new messages and full Stats without paging state")
    func sameIDUpgradeHasImmediateFacts() throws {
        let original = try watchOrdinaryOutcome(id: watchEventID(82))
        #expect(WatchLevelUpGain.gains(in: .outcome(original)).isEmpty)
        let upgraded = try watchCurrentStatsOutcome(id: original.id)
        #expect(WatchLevelUpGain.gains(in: .outcome(upgraded)).map(\.subject) == [.skill(.endurance)])
        let facts = WatchProgressionFacts(item: .outcome(upgraded))
        #expect(facts.workoutXP == 250)
        #expect(facts.stats.map(\.xpChange) == [5, 100, -100])
        #expect(facts.stats.map(\.levelChange) == [0, 1, -1])
        let seen = watchOutcomeCopy(upgraded, seenAt: Date())
        #expect(WatchLevelUpGain.gains(in: .outcome(seen)) == WatchLevelUpGain.gains(in: .outcome(upgraded)))
    }

    @Test("A notification update replaces artwork and invalid metadata keeps ordinary text")
    func notificationPreviewFallsBackWithoutInferringFacts() throws {
        let state = WatchLevelUpNotificationState()
        let content = try watchLevelUpNotificationContent()
        state.receive(content)
        #expect(state.preview?.subject == .skill(.chest))
        #expect(state.preview?.title == content.title)
        #expect(state.preview?.body == content.body)
        #expect(state.preview?.finalLevel == 30)
        let firstID = state.preview?.notificationID
        state.receive(try watchLevelUpNotificationContent(skill: .triceps, level: 2))
        #expect(state.preview?.body == "Your Triceps level is now 2.")
        #expect(state.preview?.notificationID != firstID)
        #expect(state.preview?.eventID == watchEventID(81))
        state.receive(content)
        content.userInfo["icon_token"] = "skill.unrecognised"
        content.body = "Chest level 99 is only text, never a new canonical fact."
        state.receive(content)
        #expect(state.preview == nil)
        #expect(state.envelope.body == content.body)
        content.userInfo["icon_token"] = "skill.endurance"
        content.categoryIdentifier = WorkoutOutcomeCategoryIdentifier.correction.rawValue
        state.receive(content)
        #expect(state.preview == nil)
        content.categoryIdentifier = WorkoutOutcomeCategoryIdentifier.levelUp.rawValue
        content.userInfo["icon_token"] = "skill.chest"
        content.title = String(repeating: "a", count: 150)
        content.body = String(repeating: "b", count: 600)
        state.receive(content)
        #expect(state.preview == nil)
        #expect(state.envelope.title.utf8.count == WatchNotificationEnvelope.maximumTitleBytes)
        #expect(state.envelope.body.utf8.count == WatchNotificationEnvelope.maximumBodyBytes)

        let aggregate = try watchLevelUpNotificationContent()
        aggregate.userInfo.removeValue(forKey: "level_up_version")
        aggregate.userInfo.removeValue(forKey: "notification_id")
        aggregate.userInfo.removeValue(forKey: "final_level")
        aggregate.title = "4 levels gained!"
        aggregate.body = "Chest 1 → 4 · Triceps 1 → 2 · +497 XP."
        state.receive(aggregate)
        #expect(state.preview == nil)
        #expect(state.envelope.body == aggregate.body)
    }

    @Test("Small and wide Watch layouts render local skill art and notification copy")
    func renderCelebrationLayouts() throws {
        let state = WatchLevelUpNotificationState()
        state.receive(try watchLevelUpNotificationContent())
        let preview = try #require(state.preview)
        let gain = try #require(WatchLevelUpGain.gains(in: .outcome(try watchLevelOutcome())).first)
        for width: CGFloat in [162, 198] {
            let dialog = WatchLevelUpDialog(gain: gain)
            // The entire message-only card renders directly; the containing
            // native ScrollView has a separate actual app-sheet capture.
            try exportWatchCelebration(dialog,
                width: width, name: "watch-level-up-\(Int(width)).png")
            try exportWatchCelebration(WatchLevelUpNotificationCard(preview: preview),
                width: width, name: "watch-notification-\(Int(width)).png")
        }
    }

    @Test("The Fitness card and notification render the weapon art with the shared copy")
    func renderFitnessCelebration() throws {
        let notice = try LevelUpNotificationContent.make(eventID: watchEventID(81), subject: .fitness, finalLevel: 14)
        let state = WatchLevelUpNotificationState()
        let content = try watchLevelUpNotificationContent()
        content.body = notice.body
        content.userInfo["icon_token"] = "fitness"
        content.userInfo["notification_id"] = notice.notificationID
        content.userInfo["final_level"] = 14
        state.receive(content)
        let preview = try #require(state.preview)
        #expect(preview.subject == .fitness)
        #expect(preview.body == "Your Power level is now 14.")
        var payload = content.userInfo
        payload["aps"] = ["category": content.categoryIdentifier,
                          "alert": ["title": content.title, "body": content.body]]
        #expect(WatchNotificationEnvelope.from(payload)?.fallbackIconToken == .fitness)
        let gain = WatchLevelUpGain(subject: .fitness, before: 13, after: 14,
                                    congratulations: notice.title, newLevel: notice.body)
        for width: CGFloat in [162, 198] {
            try exportWatchCelebration(WatchLevelUpDialog(gain: gain),
                width: width, name: "watch-level-up-fitness-\(Int(width)).png")
            try exportWatchCelebration(WatchLevelUpNotificationCard(preview: preview),
                width: width, name: "watch-notification-fitness-\(Int(width)).png")
        }
    }

    @Test("Fallback artwork uses only a strictly validated per-skill notice")
    func fallbackSkillArtworkRequiresValidatedPreview() throws {
        let validPayload = try watchPerSkillPushPayload()
        let valid = try #require(WatchNotificationEnvelope.from(validPayload))
        #expect(valid.fallbackIconToken == .skill(.chest))

        var malformedPayload = validPayload
        malformedPayload["icon_token"] = "skill.unknown"
        let malformed = try #require(WatchNotificationEnvelope.from(malformedPayload))
        #expect(malformed.fallbackIconToken == .adventureLog)
        var legacyPayload = validPayload
        legacyPayload.removeValue(forKey: "level_up_version")
        let legacy = try #require(WatchNotificationEnvelope.from(legacyPayload))
        #expect(legacy.fallbackIconToken == .adventureLog)
        var oversizedPayload = validPayload
        oversizedPayload["aps"] = [
            "category": WorkoutOutcomeCategoryIdentifier.levelUp.rawValue,
            "alert": ["title": String(repeating: "x", count: 129), "body": valid.body]
        ]
        #expect(WatchNotificationEnvelope.from(oversizedPayload)?.fallbackIconToken == .adventureLog)

        let coordinator = WatchNotificationCoordinator(
            center: WatchNotificationCenterFake(state: .denied), application: WatchRemoteApplicationFake(),
            haptics: WatchHapticFake(), installation: NotificationInstallation(
                platform: .watchos, storage: WatchMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "test"
        )
        let screen = WatchWorkoutOutcomeScreen(presentation: .routeFallback,
            coordinator: coordinator, onAction: { _ in })
        func pixels(_ envelope: WatchNotificationEnvelope) throws -> Data {
            let renderer = ImageRenderer(content: screen.fallbackIcon(envelope))
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            #expect(image.width == 84 && image.height == 84)
            let data = try #require(image.dataProvider?.data)
            return Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
        }
        // Exercise the exact icon component used by the real fallback screen.
        // Valid Chest art differs from the book; rejected previews use that same book.
        #expect(try pixels(valid) != pixels(malformed))
        #expect(try pixels(malformed) == pixels(legacy))
    }
}

@MainActor
private func exportWatchCelebration<Content: View>(_ content: Content, width: CGFloat, name: String) throws {
    let renderer = ImageRenderer(content: content.frame(width: width).environment(\.colorScheme, .dark))
    renderer.scale = 2
    let image = try #require(renderer.cgImage)
    #expect(image.width == Int(width * 2))
    #expect(image.height > 100)
    let data = try #require(image.dataProvider?.data)
    let bytes = Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
    let colours = Set(stride(from: 0, to: bytes.count - 3, by: 4).map { bytes[$0..<($0 + 4)] })
    #expect(colours.count > 30)
    let directory = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let output = directory.appendingPathComponent(name)
    let destination = try #require(CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
}

func watchLevelUpNotificationContent(skill: Skill = .chest, level: Int = 30) throws -> UNMutableNotificationContent {
    let notice = try LevelUpNotificationContent.make(eventID: watchEventID(81), skill: skill, finalLevel: level)
    let content = UNMutableNotificationContent()
    content.title = notice.title
    content.body = notice.body
    content.categoryIdentifier = WorkoutOutcomeCategoryIdentifier.levelUp.rawValue
    content.userInfo = ["schema_version": 1, "event_id": notice.eventID,
                        "route": "workout_outcome", "icon_token": "skill.\(skill.rawValue)",
                        "level_up_version": 1, "notification_id": notice.notificationID,
                        "final_level": notice.finalLevel]
    return content
}

func watchPerSkillPushPayload(skill: Skill = .chest, level: Int = 30) throws -> [AnyHashable: Any] {
    let content = try watchLevelUpNotificationContent(skill: skill, level: level)
    var payload = content.userInfo
    payload["aps"] = ["category": content.categoryIdentifier,
                      "alert": ["title": content.title, "body": content.body]]
    return payload
}

func watchEventID(_ index: Int) -> String {
    "evt_" + String(format: "%032llx", Int64(index))
}

func watchMaximumLevelOutcome(id: String = watchEventID(84)) throws -> WorkoutOutcomePayload {
    let recorded = try watchLevelOutcome(id: id)
    let awards = [(Skill.chest, 30), (.triceps, 12)].map { skill, level in
        let amount = Double(LevelCurve.xp(forLevel: level))
        return WorkoutOutcomeSkillAward(skill: skill, xpAwarded: amount,
            totalXPBefore: 0, totalXPAfter: amount, levelBefore: 1, levelAfter: level)
    }
    return try WorkoutOutcomePayload(
        id: id, source: recorded.source, sourceWorkoutID: recorded.sourceWorkoutID,
        workoutID: recorded.workoutID, workoutTitle: recorded.workoutTitle,
        occurredAt: recorded.occurredAt, finalizedAt: recorded.finalizedAt, energyXP: recorded.energyXP,
        totalXP: awards.reduce(0) { $0 + $1.xpAwarded },
        totalLevelBefore: 15, totalLevelAfter: 55, skillAwards: awards, reward: nil,
        presentation: .init(contentVersion: 1, category: .levelUp, categoryIdentifier: .levelUp,
            title: "Workout levels updated", body: "Stored historical workout receipt.",
            iconToken: .skill(.chest), actionIdentifier: .viewLevels, actionTitle: "View levels",
            route: .workoutOutcome), seenAt: nil
    ).validated()
}

func watchLevelOutcome(
    id: String = watchEventID(1),
    presentation: WorkoutOutcomePresentationPayload = .init(
        contentVersion: 1,
        category: .levelUp,
        categoryIdentifier: .levelUp,
        title: "4 levels gained!",
        body: "Chest 1 → 4 · Triceps 1 → 2 · +497 XP.",
        iconToken: .skill(.chest),
        actionIdentifier: .viewLevels,
        actionTitle: "View levels",
        route: .workoutOutcome
    ),
    seenAt: Date? = nil, bests: [Skill: Int] = [:]
) throws -> WorkoutOutcomePayload {
    try WorkoutOutcomePayload(
        id: id,
        source: .hevy,
        sourceWorkoutID: "bench-1",
        workoutID: "bench-1",
        workoutTitle: "Bench Day",
        occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: Date(timeIntervalSince1970: 109),
        energyXP: .init(
            status: .applied,
            tier: .freshLegs,
            multiplierNumerator: 11,
            multiplierDenominator: 10
        ),
        totalXP: 497.5621736206198,
        totalLevelBefore: 15,
        totalLevelAfter: 19,
        skillAwards: [
            .init(
                skill: .chest,
                xpAwarded: 374.10689745911264,
                totalXPBefore: 0,
                totalXPAfter: 374.10689745911264,
                levelBefore: 1,
                levelAfter: 4, bestLevelBefore: bests[.chest]
            ),
            .init(
                skill: .triceps,
                xpAwarded: 123.45527616150717,
                totalXPBefore: 0,
                totalXPAfter: 123.45527616150717,
                levelBefore: 1,
                levelAfter: 2, bestLevelBefore: bests[.triceps]
            )
        ],
        reward: nil,
        presentation: presentation,
        seenAt: seenAt
    ).validated()
}

func watchOrdinaryOutcome(id: String = watchEventID(2)) throws -> WorkoutOutcomePayload {
    try WorkoutOutcomePayload(
        id: id,
        source: .hevy,
        sourceWorkoutID: "ordinary-1",
        workoutID: "ordinary-1",
        workoutTitle: "Ordinary Workout",
        occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: Date(timeIntervalSince1970: 109),
        energyXP: .init(
            status: .neutralUnavailable,
            tier: nil,
            multiplierNumerator: 1,
            multiplierDenominator: 1
        ),
        totalXP: 1,
        totalLevelBefore: 15,
        totalLevelAfter: 15,
        skillAwards: [
            .init(
                skill: .chest,
                xpAwarded: 1,
                totalXPBefore: 0,
                totalXPAfter: 1,
                levelBefore: 1,
                levelAfter: 1
            )
        ],
        reward: nil,
        presentation: .init(
            contentVersion: 1,
            category: .workoutSummary,
            categoryIdentifier: .workoutSummary,
            title: "Workout scored",
            body: "+1 XP from Ordinary Workout.",
            iconToken: .adventureLog,
            actionIdentifier: .viewWorkout,
            actionTitle: "View workout",
            route: .workoutOutcome
        ),
        seenAt: nil
    ).validated()
}

func watchZeroOutcome(id: String = watchEventID(3)) throws -> WorkoutOutcomePayload {
    try WorkoutOutcomePayload(
        id: id,
        source: .hevy,
        sourceWorkoutID: "zero-1",
        workoutID: "zero-1",
        workoutTitle: "Recovery Session",
        occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: Date(timeIntervalSince1970: 109),
        energyXP: .init(
            status: .neutralUnavailable,
            tier: nil,
            multiplierNumerator: 1,
            multiplierDenominator: 1
        ),
        totalXP: 0,
        totalLevelBefore: 15,
        totalLevelAfter: 15,
        skillAwards: [],
        reward: nil,
        presentation: .init(
            contentVersion: 1,
            category: .workoutSummary,
            categoryIdentifier: .workoutSummary,
            title: "Workout scored",
            body: "No skill XP was awarded from Recovery Session.",
            iconToken: .adventureLog,
            actionIdentifier: .viewWorkout,
            actionTitle: "View workout",
            route: .workoutOutcome
        ),
        seenAt: nil
    ).validated()
}

func watchOutcomeCopy(
    _ outcome: WorkoutOutcomePayload,
    seenAt: Date?,
    occurredAt: Date? = nil,
    finalizedAt: Date? = nil,
    petWins: [Skill]? = nil
) -> WorkoutOutcomePayload {
    WorkoutOutcomePayload(
        schemaVersion: outcome.schemaVersion,
        id: outcome.id,
        source: outcome.source,
        sourceWorkoutID: outcome.sourceWorkoutID,
        workoutID: outcome.workoutID,
        workoutTitle: outcome.workoutTitle,
        occurredAt: occurredAt ?? outcome.occurredAt,
        finalizedAt: finalizedAt ?? outcome.finalizedAt,
        energyXP: outcome.energyXP,
        totalXP: outcome.totalXP,
        totalLevelBefore: outcome.totalLevelBefore,
        totalLevelAfter: outcome.totalLevelAfter,
        skillAwards: outcome.skillAwards,
        reward: outcome.reward,
        presentation: outcome.presentation,
        seenAt: seenAt,
        progression: outcome.progression,
        petWins: petWins ?? outcome.petWins
    )
}

func watchCurrentStatsOutcome(
    id: String = watchEventID(20),
    collateralIncrease: Bool = true,
    enduranceXP: Double = 100
) throws -> WorkoutOutcomePayload {
    let rows = Skill.allCases.map { skill in
        let before: Double = skill == .chest ? 40 : (skill == .prayer ? 100 : 0)
        let after: Double = skill == .chest ? 45
            : (skill == .endurance && collateralIncrease ? enduranceXP : 0)
        return WorkoutOutcomeSkillProgression(
            skill: skill, totalXPBefore: before, totalXPAfter: after,
            levelBefore: LevelCurve.level(forXP: Int(before)),
            levelAfter: LevelCurve.level(forXP: Int(after))
        )
    }
    let chest = rows[0]
    return try WorkoutOutcomePayload(
        schemaVersion: 2, id: id, source: .hevy,
        sourceWorkoutID: "old-bench", workoutID: "old-bench",
        workoutTitle: "Historical Bench", occurredAt: Date(timeIntervalSince1970: 100),
        finalizedAt: Date(timeIntervalSince1970: 109),
        energyXP: .init(status: .neutralUnavailable, tier: nil,
                        multiplierNumerator: 1, multiplierDenominator: 1),
        totalXP: 250, totalLevelBefore: rows.reduce(0) { $0 + $1.levelBefore },
        totalLevelAfter: rows.reduce(0) { $0 + $1.levelAfter },
        skillAwards: [.init(skill: .chest, xpAwarded: 250,
                            totalXPBefore: chest.totalXPBefore, totalXPAfter: chest.totalXPAfter,
                            levelBefore: chest.levelBefore, levelAfter: chest.levelAfter)],
        reward: nil,
        presentation: .init(contentVersion: 2, category: .workoutSummary,
                            categoryIdentifier: .workoutSummary, title: "Workout scored",
                            body: "250 workout XP recorded.", iconToken: .adventureLog,
                            actionIdentifier: .viewWorkout, actionTitle: "View workout",
                            route: .workoutOutcome),
        seenAt: nil, progression: .init(asOf: Date(timeIntervalSince1970: 109), skills: rows)
    ).validated()
}

/// An Apple Health ride stored after its own 16,544 Endurance XP had landed, so
/// it claims no change. Prayer faded a fraction of an XP between the two reads.
func watchFlatRideOutcome(id: String = watchEventID(40)) throws -> WorkoutOutcomePayload {
    let finalizedAt = Date(timeIntervalSince1970: 109)
    let rows = Skill.allCases.map { skill in
        let after: Double = skill == .endurance ? 21_614 : (skill == .prayer ? 60.2 : 0)
        let level = LevelCurve.level(forXP: Int(after))
        return WorkoutOutcomeSkillProgression(skill: skill, totalXPBefore: skill == .prayer ? 60.4 : after,
                                              totalXPAfter: after, levelBefore: level, levelAfter: level)
    }
    let totalLevel = rows.reduce(0) { $0 + $1.levelAfter }
    return try WorkoutOutcomePayload(
        schemaVersion: 2, id: id, source: .healthKit,
        sourceWorkoutID: "activity-health-ride", workoutID: "activity-health-ride",
        workoutTitle: "Cycling", occurredAt: Date(timeIntervalSince1970: 100), finalizedAt: finalizedAt,
        energyXP: .init(status: .neutralUnavailable, tier: nil,
                        multiplierNumerator: 1, multiplierDenominator: 1),
        totalXP: 16_544, totalLevelBefore: totalLevel, totalLevelAfter: totalLevel,
        skillAwards: rows.filter { $0.skill == .endurance }.map {
            .init(skill: $0.skill, xpAwarded: 16_544, totalXPBefore: $0.totalXPBefore, totalXPAfter: $0.totalXPAfter,
                  levelBefore: $0.levelBefore, levelAfter: $0.levelAfter)
        },
        reward: nil,
        presentation: .init(contentVersion: 2, category: .workoutSummary,
                            categoryIdentifier: .workoutSummary, title: "Workout scored",
                            body: "16,544 XP earned from Cycling.", iconToken: .adventureLog,
                            actionIdentifier: .viewWorkout, actionTitle: "View workout",
                            route: .workoutOutcome),
        seenAt: nil, progression: .init(asOf: finalizedAt, skills: rows)
    ).validated()
}

/// A Hevy workout of nothing but a row, as the server stores it: no XP or skill of its
/// own, the row's in the sentence and in the stats.
func watchRowOnlyOutcome(earned: String = "743") throws -> WorkoutOutcomePayload {
    let finalizedAt = Date(timeIntervalSince1970: 109)
    let rows = Skill.allCases.map { skill in
        let before = skill == .conditioning ? 90_000 : 0, after = skill == .conditioning ? 90_743 : 0
        return WorkoutOutcomeSkillProgression(skill: skill, totalXPBefore: Double(before), totalXPAfter: Double(after),
                                              levelBefore: LevelCurve.level(forXP: before), levelAfter: LevelCurve.level(forXP: after))
    }
    let totalLevel = rows.reduce(0) { $0 + $1.levelAfter }
    return try WorkoutOutcomePayload(
        schemaVersion: 2, id: watchEventID(41), source: .hevy,
        sourceWorkoutID: "evening-row", workoutID: "evening-row",
        workoutTitle: "Evening row", occurredAt: Date(timeIntervalSince1970: 100), finalizedAt: finalizedAt,
        energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
        totalXP: 0, totalLevelBefore: totalLevel, totalLevelAfter: totalLevel, skillAwards: [], reward: nil,
        presentation: .init(contentVersion: 3, category: .workoutSummary, categoryIdentifier: .workoutSummary,
                            title: "Scored", body: "\(earned) XP earned from Evening row. Current stats updated.",
                            iconToken: .adventureLog, actionIdentifier: .viewWorkout, actionTitle: "View the log",
                            route: .workoutOutcome),
        seenAt: nil, progression: .init(asOf: finalizedAt, skills: rows)
    ).validated()
}

/// A workout of one row that brought a loot box or clue casket, with or without a level.
func watchBoxOutcome(clue: Bool = false, levelsUp: Bool = false) throws -> WorkoutOutcomePayload {
    let row = try watchRowOnlyOutcome()
    let presentation = WorkoutOutcomePresentationPayload(
        contentVersion: 3, category: levelsUp ? .levelUp : .rewardReady, categoryIdentifier: levelsUp ? .levelUp : .rewardReady,
        title: levelsUp ? "Level up!" : (clue ? "Clue scroll complete" : "Loot found"),
        body: levelsUp ? "Endurance is now level 57." : "A \(clue ? "clue casket" : "loot box") from Evening row is waiting.",
        iconToken: levelsUp ? .skill(.endurance) : .adventureLog, actionIdentifier: levelsUp ? .viewLevels : .openLoot,
        actionTitle: levelsUp ? "View levels" : (clue ? "Open casket" : "Open loot"), route: .workoutOutcome)
    return WorkoutOutcomePayload(
        schemaVersion: row.schemaVersion, id: watchEventID(42), source: row.source, sourceWorkoutID: row.sourceWorkoutID,
        workoutID: row.workoutID, workoutTitle: row.workoutTitle, occurredAt: row.occurredAt, finalizedAt: row.finalizedAt,
        energyXP: row.energyXP, totalXP: row.totalXP, totalLevelBefore: row.totalLevelBefore, totalLevelAfter: row.totalLevelAfter,
        skillAwards: row.skillAwards, reward: .sealed(dropID: "evening-row", clueCasket: clue), presentation: presentation,
        seenAt: nil, progression: row.progression)
}

/// The server's list with that workout's box in it.
func watchBoxList(_ state: SessionDropBundleState, itemID: String = "lamp_lesser") throws -> WorkoutLogDrops {
    try WorkoutLogDrops(.init(bundles: [.init(workoutID: "evening-row", occurredAt: Date(timeIntervalSince1970: 100), state: state,
                                              items: [.init(itemID: itemID, quantity: 2)])], fragmentSets: []))
}

func watchCorrection(id: String = watchEventID(30), deleting workoutID: String? = nil) throws -> CorrectionOutcomePayload {
    let cause: CorrectionCause = workoutID == nil ? .weighIn : .hevyDelete
    let rows: [WorkoutOutcomeSkillProgression] = [
        .init(skill: .chest, totalXPBefore: 100, totalXPAfter: 0, levelBefore: 2, levelAfter: 1),
        .init(skill: .endurance, totalXPBefore: 0, totalXPAfter: 100, levelBefore: 1, levelAfter: 2)
    ]
    return try CorrectionOutcomePayload(
        id: id, cause: cause, sourceWorkoutID: workoutID,
        occurredAt: Date(timeIntervalSince1970: 100), finalizedAt: Date(timeIntervalSince1970: 109),
        skills: rows, presentation: CorrectionContentV1.make(cause: cause, skills: rows), seenAt: nil
    ).validated()
}

func watchDecayDigest() throws -> DecayDigestOutcomePayload {
    let at = Date(timeIntervalSince1970: 1_500)
    let skills = [WorkoutOutcomeSkillProgression(skill: .chest, totalXPBefore: 174, totalXPAfter: 83,
        levelBefore: 3, levelAfter: 2)]
    let forecastAt = at.addingTimeInterval(48 * 60 * 60)
    return try DecayDigestOutcomePayload(id: watchEventID(96), occurredAt: at, finalizedAt: at,
        forecastAt: forecastAt, skills: skills,
        presentation: DecayDigestContentV1.make(skills: skills, forecastAt: forecastAt), seenAt: nil).validated()
}

@MainActor
@Suite("Watch muscle-memory result rows")
struct WatchMuscleMemoryTagTests {
    @Test("Only a skill with a frozen bonus names muscle memory")
    func mixedAwardsTagOnlyTheirOwnBonus() {
        let rows = [
            WatchOutcomeSkillAwardRow(award: award(.chest, xp: 374, bonus: 100)),
            WatchOutcomeSkillAwardRow(award: award(.triceps, xp: 123, bonus: 0))
        ]
        #expect(rows.map(\.bonusLabel) == ["MUSCLE MEMORY ×2", nil])
    }

    @Test("Each boosted skill has its own tag, even without a level increase")
    func multipleBonusesDoNotDependOnLevelUps() {
        let rows = [Skill.chest, .triceps].map { skill in
            WatchOutcomeSkillAwardRow(award: .init(skill: skill, xpAwarded: 0.2,
                totalXPBefore: 0, totalXPAfter: 0.2, levelBefore: 1, levelAfter: 1,
                muscleMemoryBonusXP: 0.1))
        }
        #expect(rows.map(\.bonusLabel) == ["MUSCLE MEMORY ×2", "MUSCLE MEMORY ×2"])
    }

    @Test("A legacy award without a bonus stays untagged after decoding")
    func legacyAwardRemainsPlain() throws {
        let data = Data(#"{"skill":"chest","xpAwarded":374,"totalXPBefore":0,"totalXPAfter":374,"levelBefore":1,"levelAfter":3}"#.utf8)
        let decoded = try JSONDecoder().decode(WorkoutOutcomeSkillAward.self, from: data)
        let row = WatchOutcomeSkillAwardRow(award: decoded)
        #expect(row.bonusLabel == nil)
    }

    @Test("The award is whole XP and does not add the bonus again")
    func fractionalAwardIsWholeXP() {
        let row = WatchOutcomeSkillAwardRow(award: award(.chest, xp: 374.1, bonus: 100))
        #expect(row.xpText == "374")
    }

    @Test("Actual award rows render at small and large Watch widths for visual review")
    func renderMixedAwardRows() throws {
        let longest = try #require(Skill.allCases.max { $0.displayName.count < $1.displayName.count })
        let samples = [
            award(.chest, xp: 374.1, bonus: 100),
            award(.triceps, xp: 123, bonus: 0),
            award(longest, xp: 12_345.6, bonus: 100)
        ]
        for (device, width) in [("40mm", 152.0), ("46mm", 198.0)] {
            do {
                let content = VStack(spacing: 5) {
                    ForEach(Array(samples.enumerated()), id: \.offset) { _, sample in
                        WatchOutcomeSkillAwardRow(award: sample)
                    }
                }
                .environment(\.colorScheme, .dark)
                .frame(width: width)
                .background(IronroadStyle.background)
                let renderer = ImageRenderer(content: content)
                renderer.scale = 2
                let image = try #require(renderer.cgImage)
                #expect(image.width == Int(width * 2) && image.height > 100)
                let data = try #require(image.dataProvider?.data)
                let bytes = Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
                let colours = Set(stride(from: 0, to: bytes.count - 3, by: 4).map { bytes[$0..<($0 + 4)] })
                #expect(colours.count > 20)
                // These images need inspection: nonblank pixels do not prove
                // legibility. An explicitly
                // supplied directory must work; never silently fall back.
                let directory: URL
                if let path = ProcessInfo.processInfo.environment["IRONROAD_WATCH_RENDER_OUTPUT"] {
                    try #require(path.hasPrefix("/"), "Render output must be an absolute path")
                    directory = URL(fileURLWithPath: path, isDirectory: true)
                } else {
                    directory = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
                }
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let output = directory.appendingPathComponent("watch-muscle-memory-\(device).png")
                let destination = try #require(CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil))
                CGImageDestinationAddImage(destination, image, nil)
                #expect(CGImageDestinationFinalize(destination))
            }
        }
    }

    private func award(_ skill: Skill, xp: Double, bonus: Double) -> WorkoutOutcomeSkillAward {
        .init(skill: skill, xpAwarded: xp, totalXPBefore: 0, totalXPAfter: xp,
            levelBefore: LevelCurve.level(forXP: 0), levelAfter: LevelCurve.level(forXP: Int(xp)),
            muscleMemoryBonusXP: bonus)
    }
}
