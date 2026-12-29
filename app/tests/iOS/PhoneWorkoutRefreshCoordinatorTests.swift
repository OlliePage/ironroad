import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Workout foreground refresh", .serialized)
@MainActor
struct PhoneWorkoutRefreshCoordinatorTests {
    @Test("The first successful history read is a baseline; a new workout fires once")
    func newWorkoutTriggersEnergyRefreshOnce() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        var arrivals: [Set<String>] = []
        fixture.coordinator.onNewWorkouts = { arrivals.append($0) }
        fixture.coordinator.setActive(true)
        try await fixture.clock.waitForSleeps(1)
        #expect(arrivals.isEmpty)
        await fixture.historyAPI.succeed(workoutHistoryFixture(id: "new-workout"))
        await fixture.coordinator.refresh()
        await fixture.coordinator.refresh()
        #expect(arrivals == [["new-workout"]])
    }

    @Test("Failed history never establishes a baseline and account switches reset seen IDs")
    func successfulReadsAndIdentityReset() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        var arrivals: [Set<String>] = []
        fixture.coordinator.onNewWorkouts = { arrivals.append($0) }
        await fixture.historyAPI.fail(.transport)
        fixture.coordinator.setActive(true)
        try await fixture.clock.waitForSleeps(1)
        await fixture.historyAPI.succeed(workoutHistoryFixture(id: "baseline"))
        await fixture.coordinator.refresh()
        #expect(arrivals.isEmpty)
        await fixture.historyAPI.succeed(workoutHistoryFixture(id: "later"))
        await fixture.coordinator.refresh()
        #expect(arrivals == [["later"]])
        #expect(fixture.reads.settings.save(serverURLString: "https://new-w3.invalid",
            readKey: "account-b", appWriteKey: "app-key", notificationWriteKey: "notification-key",
            accountTag: nil, appleUserID: nil))
        await fixture.coordinator.refresh()
        #expect(arrivals == [["later"]])
    }

    @Test("A receipt and the history it brings count as one change, and a repeated delivery as none")
    func receiptIsOneChange() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        var changes = 0
        fixture.coordinator.onProgressionChanged = { changes += 1 }
        fixture.coordinator.setActive(true)
        try await fixture.clock.waitForSleeps(1)
        #expect(changes == 0)
        let outcome = try phoneOutcomeFixture()
        await fixture.historyAPI.succeed(workoutHistoryFixture(id: "new-workout"))
        await fixture.inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        try await waitForWorkoutRefresh(fixture.coordinator)
        #expect(changes == 1)
        await fixture.inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        for _ in 0..<100 { await Task.yield() }
        #expect(changes == 1)
    }

    @Test("A new, removed or re-scored workout each count once; a poll that finds nothing new never does")
    func historyChangesCount() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        var changes = 0
        fixture.coordinator.onProgressionChanged = { changes += 1 }
        fixture.coordinator.setActive(true)
        try await fixture.clock.waitForSleeps(1)
        await fixture.coordinator.refresh()
        #expect(changes == 0)
        let first = try #require(workoutHistoryFixture().workouts.first)
        let second = try #require(workoutHistoryFixture(id: "workout-b").workouts.first)
        let rescored = WorkoutSummaryPayload(id: second.id, title: second.title, startedAt: second.startedAt, endedAt: second.endedAt,
                                             exerciseCount: second.exerciseCount, attributions: [.init(skill: .chest, xp: 90)],
                                             detailsAvailable: true)
        for (count, workouts) in [(1, [first, second]), (2, [first, rescored]), (3, [first])] {
            await fixture.historyAPI.succeed(.init(workouts: workouts))
            await fixture.coordinator.refresh()
            #expect(changes == count)
            await fixture.coordinator.refresh()
            #expect(changes == count)
        }
    }

    @Test("A failed history read is no change, and another account starts from its own first list")
    func changesNeedABaseline() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        var changes = 0
        fixture.coordinator.onProgressionChanged = { changes += 1 }
        fixture.coordinator.setActive(true)
        try await fixture.clock.waitForSleeps(1)
        await fixture.historyAPI.fail(.transport)
        await fixture.coordinator.refresh()
        await fixture.historyAPI.succeed(workoutHistoryFixture())
        await fixture.coordinator.refresh()
        #expect(changes == 0)
        await fixture.historyAPI.succeed(workoutHistoryFixture(id: "later"))
        await fixture.coordinator.refresh()
        #expect(changes == 1)
        await fixture.historyAPI.succeed(workoutHistoryFixture(id: "someone-else"))
        #expect(fixture.reads.settings.save(serverURLString: "https://new-w3.invalid",
            readKey: "account-b", appWriteKey: "app-key", notificationWriteKey: "notification-key",
            accountTag: nil, appleUserID: nil))
        await fixture.coordinator.refresh()
        #expect(changes == 1)
    }

    @Test("Every finished pass says so once, whether or not anything changed")
    func finishedPassesAreCounted() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        var passes = 0
        fixture.coordinator.onCycleFinished = { passes += 1 }
        fixture.coordinator.setActive(true)
        try await fixture.clock.waitForSleeps(1)
        #expect(passes == 1)
        await fixture.historyAPI.fail(.transport)
        await fixture.clock.advance()
        try await fixture.clock.waitForSleeps(2)
        #expect(passes == 2)
    }

    @Test("Progression invalidation clears visible warnings before replacement reads finish")
    func progressionClearsWarningsImmediately() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.skillsAPI.succeed(liveSkillForecastFixture(at: Date(timeIntervalSince1970: 1_800_000_000)))
        fixture.coordinator.setActive(true)
        try await fixture.clock.waitForSleeps(1)
        #expect(fixture.coordinator.skills.snapshots.first?.decayWarning != nil)
        await fixture.skillsAPI.holdNext()
        await fixture.skillsAPI.succeed(workoutSkillsFixture(xp: 200))
        fixture.coordinator.progressionDidChange()
        #expect(fixture.coordinator.skills.snapshots.allSatisfy { $0.decayWarning == nil })
        try await fixture.skillsAPI.waitForCalls(2)
        await fixture.skillsAPI.release(2)
        try await waitForWorkoutRefresh(fixture.coordinator)
        #expect(fixture.coordinator.skills.snapshots.allSatisfy { $0.decayWarning == nil })
    }

    @Test("Energy finalization during earlier reads shares one post-arrival progress pass")
    func energyFinalizationForcesFollowUp() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.skillsAPI.holdNext()
        await fixture.historyAPI.holdNext()
        fixture.coordinator.setActive(true)
        try await fixture.skillsAPI.waitForCalls(1)
        try await fixture.historyAPI.waitForCalls(1)
        fixture.coordinator.progressionDidChange()
        fixture.coordinator.progressionDidChange()
        await fixture.skillsAPI.succeed(workoutSkillsFixture(xp: 174))
        await fixture.historyAPI.succeed(workoutHistoryFixture(id: "after-energy-finalization"))
        await fixture.skillsAPI.release(1)
        await fixture.historyAPI.release(1)
        try await waitForWorkoutRefresh(fixture.coordinator)
        #expect(fixture.coordinator.skills.totalLevel == 17)
        #expect(fixture.coordinator.history.workouts.map(\.id) == ["after-energy-finalization"])
        #expect(await fixture.skillsAPI.calls == 2)
        #expect(await fixture.historyAPI.calls == 2)
        #expect(fixture.inbox.canonicalRevision == 0)
        #expect(fixture.coordinator.bodyMass.mutationRevision == 0)
        #expect(await fixture.clock.delays == [.seconds(15)])
    }

    @Test("A confirmed weigh-in during earlier reads forces a post-arrival Stats and history pass")
    func bodyMassMutationForcesFollowUp() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.skillsAPI.holdNext()
        await fixture.historyAPI.holdNext()
        fixture.coordinator.setActive(true)
        try await fixture.skillsAPI.waitForCalls(1)
        try await fixture.historyAPI.waitForCalls(1)
        await fixture.coordinator.bodyMass.save(kilograms: 82.4, measuredAt: Date(timeIntervalSince1970: 1_000))
        await fixture.skillsAPI.succeed(workoutSkillsFixture(xp: 174))
        await fixture.historyAPI.succeed(workoutHistoryFixture(id: "after-weigh-in"))
        await fixture.skillsAPI.release(1)
        await fixture.historyAPI.release(1)
        try await waitForWorkoutRefresh(fixture.coordinator)
        #expect(fixture.coordinator.skills.totalLevel == 17)
        #expect(fixture.coordinator.history.workouts.map(\.id) == ["after-weigh-in"])
        #expect(await fixture.skillsAPI.calls == 2)
        #expect(await fixture.historyAPI.calls == 2)
        #expect(fixture.coordinator.bodyMass.mutationRevision == 1)
        #expect(fixture.inbox.canonicalRevision == 0)
        #expect(await fixture.clock.delays == [.seconds(15)])
    }

    @Test("Body mass shares one active cadence and read failure backoff")
    func bodyMassUsesExistingCadence() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        fixture.coordinator.setActive(true)
        try await fixture.clock.waitForSleeps(1)
        #expect(await fixture.massAPI.readCalls == 1)
        await fixture.massAPI.failRead(.transport)
        await fixture.clock.advance()
        try await fixture.clock.waitForSleeps(2)
        #expect(await fixture.massAPI.readCalls == 2)
        #expect(fixture.coordinator.nextRefreshDelay == .seconds(30))
        fixture.coordinator.setActive(false)
        #expect(!fixture.coordinator.bodyMass.isActive)
    }

    @Test("Source status shares the active cadence while source failure leaves existing Stats usable")
    func sourceStatusSharesCadenceAndReadBackoff() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        fixture.coordinator.setActive(true)
        try await fixture.clock.waitForSleeps(1)
        #expect(await fixture.syncAPI.calls == 1)
        #expect(fixture.coordinator.syncStatus.snapshot == workoutSyncFixture())
        #expect(fixture.coordinator.skills.totalLevel == 16)
        await fixture.syncAPI.fail(.transport)
        await fixture.clock.advance()
        try await fixture.clock.waitForSleeps(2)
        #expect(await fixture.syncAPI.calls == 2)
        #expect(fixture.coordinator.nextRefreshDelay == .seconds(30))
        #expect(fixture.coordinator.skills.totalLevel == 16)
        await fixture.syncAPI.succeed(.init(configured: true, failureCode: .sourceUnavailable))
        await fixture.clock.advance()
        try await fixture.clock.waitForSleeps(3)
        #expect(fixture.coordinator.syncStatus.snapshot?.failureCode == .sourceUnavailable)
        #expect(fixture.coordinator.syncStatus.readFailure == nil)
        #expect(fixture.coordinator.nextRefreshDelay == .seconds(15))
    }

    @Test("Enter and manual refresh join one held pass and then wait fifteen seconds")
    func enterAndManualCoalesce() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.skillsAPI.holdNext()
        await fixture.historyAPI.holdNext()
        await fixture.syncAPI.holdNext()
        fixture.coordinator.setActive(true)
        try await fixture.skillsAPI.waitForCalls(1)
        try await fixture.historyAPI.waitForCalls(1)
        try await fixture.syncAPI.waitForCalls(1)
        let manual = Task { await fixture.coordinator.refresh() }
        for _ in 0..<100 { await Task.yield() }
        #expect(await fixture.skillsAPI.calls == 1)
        #expect(await fixture.historyAPI.calls == 1)
        #expect(await fixture.syncAPI.calls == 1)
        await fixture.skillsAPI.release(1)
        await fixture.historyAPI.release(1)
        await fixture.syncAPI.release(1)
        await manual.value
        #expect(fixture.coordinator.nextRefreshDelay == .seconds(15))
    }

    @Test("Canonical acceptance during earlier reads forces a post-arrival Stats and history read")
    func canonicalArrivalForcesFollowUp() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.skillsAPI.holdNext()
        await fixture.historyAPI.holdNext()
        await fixture.syncAPI.holdNext()
        fixture.coordinator.setActive(true)
        try await fixture.skillsAPI.waitForCalls(1)
        try await fixture.historyAPI.waitForCalls(1)
        try await fixture.syncAPI.waitForCalls(1)
        let outcome = try phoneOutcomeFixture()
        await fixture.inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        await fixture.skillsAPI.succeed(workoutSkillsFixture(xp: 174))
        await fixture.historyAPI.succeed(workoutHistoryFixture(id: "new-workout"))
        let importedAt = Date(timeIntervalSince1970: 1_800_000_000)
        await fixture.syncAPI.succeed(.init(configured: true, lastSuccessfulImportAt: importedAt))
        await fixture.skillsAPI.release(1)
        await fixture.historyAPI.release(1)
        await fixture.syncAPI.release(1)
        try await waitForWorkoutRefresh(fixture.coordinator)
        #expect(fixture.coordinator.skills.totalLevel == 17)
        #expect(fixture.coordinator.history.workouts.map(\.id) == ["new-workout"])
        #expect(await fixture.skillsAPI.calls == 2)
        #expect(await fixture.historyAPI.calls == 2)
        #expect(await fixture.syncAPI.calls == 2)
        #expect(fixture.coordinator.syncStatus.snapshot?.lastSuccessfulImportAt == importedAt)
        #expect(try fixture.syncCache.load(scope: ReadRequestIdentity.current(fixture.reads.settings).scope)?
            .value.lastSuccessfulImportAt == importedAt)
        #expect(fixture.inbox.canonicalRevision == 1)
    }

    @Test("Active cadence backs off 15, 30, 60, 60 and resets after recovery")
    func boundedBackoffAndRecovery() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        fixture.coordinator.setActive(true)
        try await fixture.clock.waitForSleeps(1)
        await fixture.skillsAPI.fail(.transport)
        for count in 2...4 {
            await fixture.clock.advance()
            try await fixture.clock.waitForSleeps(count)
        }
        await fixture.skillsAPI.succeed(workoutSkillsFixture())
        await fixture.clock.advance()
        try await fixture.clock.waitForSleeps(5)
        #expect(await fixture.clock.delays == [.seconds(15), .seconds(30), .seconds(60), .seconds(60), .seconds(15)])
        #expect(await fixture.skillsAPI.calls == 5)
        #expect(await fixture.historyAPI.calls == 5)
        #expect(await fixture.syncAPI.calls == 5)
    }

    @Test("Manual and resume bypass a failed wait without waiting for its clock")
    func manualAndResumeBypassBackoff() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.historyAPI.fail(.transport)
        fixture.coordinator.setActive(true)
        try await fixture.clock.waitForSleeps(1)
        #expect(fixture.coordinator.nextRefreshDelay == .seconds(30))
        await fixture.coordinator.refresh()
        #expect(await fixture.historyAPI.calls == 2)
        #expect(fixture.coordinator.nextRefreshDelay == .seconds(60))
        fixture.coordinator.setActive(false)
        await fixture.historyAPI.succeed(workoutHistoryFixture())
        fixture.coordinator.setActive(true)
        await fixture.coordinator.refresh()
        #expect(await fixture.historyAPI.calls == 3)
        #expect(fixture.coordinator.nextRefreshDelay == .seconds(15))
    }

    @Test("Background invalidates held reads and their cleanup cannot retire resumed work")
    func backgroundRejectsLateCompletionAndPreservesReplacement() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.skillsAPI.holdNext()
        await fixture.historyAPI.holdNext()
        await fixture.syncAPI.holdNext()
        fixture.coordinator.setActive(true)
        try await fixture.skillsAPI.waitForCalls(1)
        try await fixture.historyAPI.waitForCalls(1)
        try await fixture.syncAPI.waitForCalls(1)
        fixture.coordinator.setActive(false)
        #expect(!fixture.coordinator.isRefreshing)
        await fixture.skillsAPI.succeed(workoutSkillsFixture(xp: 174))
        await fixture.historyAPI.succeed(workoutHistoryFixture(id: "resumed"))
        await fixture.syncAPI.succeed(.init(configured: false))
        await fixture.skillsAPI.holdNext()
        await fixture.historyAPI.holdNext()
        await fixture.syncAPI.holdNext()
        fixture.coordinator.setActive(true)
        try await fixture.skillsAPI.waitForCalls(2)
        try await fixture.historyAPI.waitForCalls(2)
        try await fixture.syncAPI.waitForCalls(2)
        await fixture.skillsAPI.release(1)
        await fixture.historyAPI.release(1)
        await fixture.syncAPI.release(1)
        for _ in 0..<100 { await Task.yield() }
        #expect(fixture.coordinator.isRefreshing)
        #expect(fixture.coordinator.skills.totalLevel == 15)
        let scope = ReadRequestIdentity.current(fixture.reads.settings).scope
        #expect(try fixture.reads.skillsCache.load(scope: scope) == nil)
        #expect(try fixture.reads.historyCache.load(scope: scope) == nil)
        #expect(try fixture.syncCache.load(scope: scope) == nil)
        #expect(fixture.coordinator.syncStatus.snapshot == nil)
        #expect(fixture.coordinator.syncStatus.isLoading)
        await fixture.skillsAPI.release(2)
        await fixture.historyAPI.release(2)
        await fixture.syncAPI.release(2)
        try await waitForWorkoutRefresh(fixture.coordinator)
        #expect(fixture.coordinator.skills.totalLevel == 17)
        #expect(fixture.coordinator.history.workouts.map(\.id) == ["resumed"])
        #expect(fixture.coordinator.syncStatus.snapshot?.configured == false)
    }

    @Test("A saved configuration switch immediately replaces held work and loads the new scope")
    func savedConfigurationStartsCurrentScopeImmediately() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.skillsAPI.holdNext()
        fixture.coordinator.setActive(true)
        try await fixture.skillsAPI.waitForCalls(1)
        await fixture.skillsAPI.succeed(workoutSkillsFixture(xp: 174))
        #expect(fixture.reads.settings.save(serverURLString: "https://new-w3.invalid",
            readKey: "account-b", appWriteKey: "app-key", notificationWriteKey: "notification-key",
            accountTag: nil, appleUserID: nil))
        await fixture.coordinator.refresh()
        #expect(fixture.coordinator.skills.totalLevel == 17)
        await fixture.skillsAPI.release(1)
        for _ in 0..<100 { await Task.yield() }
        #expect(fixture.coordinator.skills.totalLevel == 17)
        #expect(fixture.coordinator.nextRefreshDelay == .seconds(15))
    }

    @Test("An accepted outcome after a completed pass refreshes once; duplicate delivery does not")
    func canonicalAfterCompletionBypassesWaitAndDeduplicates() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        fixture.coordinator.setActive(true)
        try await fixture.clock.waitForSleeps(1)
        let outcome = try phoneOutcomeFixture()
        await fixture.skillsAPI.succeed(workoutSkillsFixture(xp: 174))
        await fixture.inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        try await waitForWorkoutRefresh(fixture.coordinator)
        #expect(await fixture.skillsAPI.calls == 2)
        await fixture.inbox.handle(userInfo: phonePushPayload(eventID: outcome.id), origin: .foreground)
        for _ in 0..<100 { await Task.yield() }
        #expect(await fixture.skillsAPI.calls == 2)
        #expect(fixture.coordinator.skills.totalLevel == 17)
    }

    @Test("Background cancels the scheduled cadence and inactive manual refresh does nothing")
    func inactiveExperienceDoesNotPoll() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        fixture.coordinator.setActive(true)
        try await fixture.clock.waitForSleeps(1)
        fixture.coordinator.setActive(false)
        await fixture.clock.advance()
        await fixture.coordinator.refresh()
        for _ in 0..<100 { await Task.yield() }
        #expect(await fixture.skillsAPI.calls == 1)
        #expect(await fixture.historyAPI.calls == 1)
        #expect(await fixture.syncAPI.calls == 1)
        #expect(fixture.coordinator.nextRefreshDelay == nil)
    }

    @Test("An older unsupported status route does not back off healthy progress reads")
    func unavailableStatusRouteKeepsHealthyCadence() async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        await fixture.syncAPI.fail(.server(status: 404))
        fixture.coordinator.setActive(true)
        try await fixture.clock.waitForSleeps(1)
        #expect(fixture.coordinator.syncStatus.snapshot == nil)
        #expect(fixture.coordinator.syncStatus.readFailure == .routeUnavailable)
        #expect(fixture.coordinator.skills.totalLevel == 16)
        #expect(fixture.coordinator.nextRefreshDelay == .seconds(15))
    }
}

@MainActor
struct WorkoutRefreshFixture {
    let reads = WorkoutReadFixture()
    let skillsAPI = ControlledWorkoutRead(workoutSkillsFixture())
    let historyAPI = ControlledWorkoutRead(workoutHistoryFixture())
    let syncAPI = ControlledWorkoutRead(workoutSyncFixture())
    let massAPI = ControlledMassAPI()
    let outcomesAPI: PhoneOutcomeAPIFake
    let inbox: PhoneOutcomeInbox
    let clock = ControlledWorkoutClock()
    let coordinator: PhoneWorkoutRefreshCoordinator
    var syncCache: ReadSnapshotCache<WorkoutSyncPayload> { .syncStatus(rootURL: reads.directory) }

    init(outcome: WorkoutOutcomePayload? = nil, drops: SessionDropsPayload? = nil) throws {
        let outcome = try outcome ?? phoneOutcomeFixture()
        outcomesAPI = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([], unseenCount: 0),
                                          outcomes: [outcome.id: outcome])
        let api = outcomesAPI
        inbox = PhoneOutcomeInbox(clientProvider: { api })
        let clock = clock
        let syncAPI = syncAPI
        let massAPI = massAPI
        let syncStatus = PhoneWorkoutSyncStatusViewModel(settings: reads.settings,
            cache: .syncStatus(rootURL: reads.directory), request: { _, _ in try await syncAPI.read() })
        coordinator = PhoneWorkoutRefreshCoordinator(settings: reads.settings, inbox: inbox,
            skills: reads.skills(api: skillsAPI), history: reads.history(api: historyAPI, drops: drops.map(ControlledWorkoutRead.init)),
            syncStatus: syncStatus,
            bodyMass: PhoneBodyMassStore(settings: reads.settings, cache: .bodyMass(rootURL: reads.directory),
                persistence: PhoneBodyMassIntentPersistence(directory: reads.directory.appendingPathComponent("mass-intents")),
                clientProvider: { massAPI }),
            characterRequest: { _, _ in .init(currentHitPoints: 10, maximumHitPoints: 10, combatLevel: 3, sampledAt: Date(timeIntervalSince1970: 1000)) },
            sleep: { try await clock.sleep($0) })
    }
    func close() {
        coordinator.setActive(false)
        reads.removeCache()
    }
}

actor ControlledWorkoutClock {
    private(set) var delays: [Duration] = []
    private var waits: [Int: CheckedContinuation<Void, any Error>] = [:]
    private var nextID = 0

    func sleep(_ duration: Duration) async throws {
        nextID += 1
        let id = nextID
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled { continuation.resume(throwing: CancellationError()) }
                else {
                    waits[id] = continuation
                    // Publish the observed sleep only after advance can
                    // actually resume it; the cancellation-handler hop may
                    // otherwise let a caller advance before registration.
                    delays.append(duration)
                }
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }
    func advance() {
        guard let id = waits.keys.min() else { return }
        waits.removeValue(forKey: id)?.resume()
    }
    func cancel(_ id: Int) { waits.removeValue(forKey: id)?.resume(throwing: CancellationError()) }
    func waitForSleeps(_ count: Int) async throws {
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while delays.count < count {
            guard ContinuousClock.now < deadline else { throw WorkoutReadTestError.timedOut }
            await Task.yield()
        }
    }
}

@MainActor
func waitForWorkoutRefresh(_ coordinator: PhoneWorkoutRefreshCoordinator) async throws {
    let deadline = ContinuousClock.now + workoutTestWaitLimit
    while coordinator.isRefreshing {
        guard ContinuousClock.now < deadline else { throw WorkoutReadTestError.timedOut }
        await Task.yield()
    }
}
