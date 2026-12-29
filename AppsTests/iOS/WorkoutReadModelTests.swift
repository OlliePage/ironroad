import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Workout read models", .serialized)
@MainActor
struct WorkoutReadModelTests {
    @Test("Fresh skill forecasts show separate risk, never decay state, and clear on offline or scope changes")
    func forecastLifecycle() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let payload = liveSkillForecastFixture(at: at)
        let api = ControlledWorkoutRead(payload)
        let model = fixture.skills(api: api, date: at)
        await model.refresh()
        let chest = try #require(model.snapshots.first { $0.skill == .chest })
        #expect(chest.decayWarning != nil && !chest.isDecaying && chest.decayDaysRemaining == nil)
        #expect(model.snapshots.filter { $0.decayWarning != nil }.map(\.skill) == [.chest])
        #expect(fixture.skills(api: api, date: at).snapshots.allSatisfy { $0.decayWarning == nil })
        model.expireDecayWarnings(at: at.addingTimeInterval(300))
        #expect(model.snapshots.allSatisfy { $0.decayWarning == nil })
        #expect(model.totalLevel == payload.totalLevel)
        await model.refresh()
        #expect(model.snapshots.contains { $0.decayWarning != nil })
        await api.fail(.transport)
        await model.refresh()
        #expect(model.snapshots.allSatisfy { $0.decayWarning == nil })
        #expect(model.totalLevel == payload.totalLevel)
        await api.succeed(payload)
        await model.refresh()
        model.configurationDidChange(version: fixture.settings.configurationVersion + 1)
        #expect(model.snapshots.allSatisfy { $0.decayWarning == nil })
        fixture.settings.readKey = "another-account"
        model.configurationDidChange()
        #expect(model.snapshots.allSatisfy { $0.decayWarning == nil })
    }

    @Test("A skill whose wait is over fades on the grid, and the headline counts what is lost")
    func fadingSkills() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        func payload(_ skill: Skill) -> SkillPayload {
            let faded = skill == .chest, level = faded ? 38 : 40
            let xp = Double(LevelCurve.xp(forLevel: level))
            return .init(skill: skill.rawValue, displayName: skill.displayName, level: level, earnedXP: xp, grantedXP: 0, totalXP: xp,
                         xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: Int(xp)), progress: 0, decayed: 0, peakLevel: 40,
                         decayStartsAt: at.addingTimeInterval(faded ? -86_400 : 86_400), dropsAt: at.addingTimeInterval(4 * 86_400), bestHeldLevel: faded ? 39 : 40)
        }
        let skills = Skill.allCases.map(payload)
        func read(best: Int?) -> SkillsPayload {
            SkillsPayload(skills: skills, totalLevel: skills.reduce(0) { $0 + $1.level }, bestPower: best)
        }
        let model = fixture.skills(api: ControlledWorkoutRead(read(best: 41)), date: at)
        #expect(model.bestFitnessLevel == nil)
        await model.refresh()
        #expect(model.snapshots.filter(\.isDecaying).map(\.skill) == [.chest])
        #expect(model.snapshots.first { $0.skill == .chest }?.fading?.wear == .cracked)
        // To the 39 it stood at. The rules go on using 40.
        #expect(model.levelsToWinBack == 1)
        let chest = try #require(model.snapshots.first { $0.skill == .chest })
        #expect(chest.best == 39 && chest.peakLevel == 40)
        #expect(model.fitnessLevel == 40 && model.bestFitnessLevel == 41)
        // Kept with the rest for when there is no signal.
        #expect(fixture.skills(api: ControlledWorkoutRead(read(best: nil)), date: at).bestFitnessLevel == 41)
        // Power can stand at its best while a skill does not. An older server does not say.
        for best in [40, nil] {
            let other = fixture.skills(api: ControlledWorkoutRead(read(best: best)), date: at)
            await other.refresh()
            #expect(other.levelsToWinBack == 1 && other.bestFitnessLevel == nil)
        }
    }

    @Test("Expired, future and mismatched forecasts never become current grid warnings")
    func invalidForecasts() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        for generatedAt in [at.addingTimeInterval(-300), at.addingTimeInterval(1)] {
            let model = fixture.skills(api: ControlledWorkoutRead(liveSkillForecastFixture(at: generatedAt)), date: at)
            await model.refresh()
            #expect(model.snapshots.allSatisfy { $0.decayWarning == nil })
        }
        let good = liveSkillForecastFixture(at: at)
        let bad = SkillsPayload(skills: workoutSkillsFixture().skills, totalLevel: 16, decayForecast: good.decayForecast)
        let model = fixture.skills(api: ControlledWorkoutRead(bad), date: at)
        await model.refresh()
        #expect(model.snapshots.allSatisfy { $0.decayWarning == nil })
        #expect(model.errorMessage != nil)
    }

    @Test("XP or pause invalidation retires a held warning response")
    func invalidationRejectsHeldForecast() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let api = ControlledWorkoutRead(liveSkillForecastFixture(at: Date(timeIntervalSince1970: 1_800_000_000)))
        let model = fixture.skills(api: api)
        await model.refresh()
        await api.holdNext()
        let task = Task { await model.refresh() }
        try await api.waitForCalls(2)
        #expect(model.snapshots.allSatisfy { $0.decayWarning == nil })
        model.invalidateDecayWarnings()
        await api.release(2)
        await task.value
        #expect(model.snapshots.allSatisfy { $0.decayWarning == nil })
    }

    @Test("The expiry task removes warnings while the grid remains open")
    func warningExpiresWithoutAnotherRefresh() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let generatedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let api = ControlledWorkoutRead(liveSkillForecastFixture(at: generatedAt))
        let timer = ControlledWorkoutRead(())
        await timer.holdNext()
        let model = SkillGridViewModel(settings: fixture.settings, cache: fixture.skillsCache,
            now: { generatedAt }, warningSleep: { _ in _ = try await timer.read() },
            request: { _, _ in try await api.read() })
        await model.refresh()
        try await timer.waitForCalls(1)
        #expect(model.snapshots.contains { $0.decayWarning != nil })
        await timer.release(1)
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while model.snapshots.contains(where: { $0.decayWarning != nil }), ContinuousClock.now < deadline {
            await Task.yield()
        }
        #expect(model.snapshots.allSatisfy { $0.decayWarning == nil })
        #expect(await api.calls == 1)
    }

    @Test("Kinetics shares scoped offline snapshots and rejects malformed carry")
    func kineticsSnapshotOwnership() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let wallet = KineticsWallet(balance: 6, remainderUnits: 2_000_000)
        let base = workoutSkillsFixture()
        let payload = SkillsPayload(skills: base.skills, totalLevel: base.totalLevel, kinetics: wallet)
        let api = ControlledWorkoutRead(payload)
        let skills = fixture.skills(api: api)
        await skills.refresh()
        #expect(skills.kinetics == wallet)
        #expect(fixture.skills(api: api).kinetics == wallet)
        fixture.settings.readKey = "another-account"
        skills.configurationDidChange()
        #expect(skills.kinetics == nil)
        #expect(throws: SkillsAPIError.self) {
            try ReadPayloadValidation.skills(.init(skills: base.skills, totalLevel: base.totalLevel,
                kinetics: .init(balance: 6, remainderUnits: 4_000_000)))
        }
    }

    @Test("Journey selection loss rejects an in-flight write before its view disappearance arrives")
    func outgoingJourneySelectionRejectsLateHistoryWrite() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        var journeySelected = true
        let oldAPI = ControlledWorkoutRead(workoutHistoryFixture(id: "old-journey"))
        let currentAPI = ControlledWorkoutRead(workoutHistoryFixture(id: "current-workouts"))
        let old = PhoneAdventureLogViewModel(settings: fixture.settings, cache: fixture.historyCache,
            request: { _, _ in try await oldAPI.read() }, dropsRequest: noWorkoutDrops,
            permitsRefresh: { journeySelected })
        await oldAPI.holdNext()
        let oldRead = Task { await old.refresh() }
        try await oldAPI.waitForCalls(1)
        journeySelected = false
        await fixture.history(api: currentAPI).refresh()
        await oldAPI.release(1)
        await oldRead.value
        #expect(old.workouts.isEmpty)
        #expect(fixture.history(api: currentAPI).workouts.map(\.id) == ["current-workouts"])
    }

    @Test("A Journey refresh scheduled before exit cannot start after newer Workouts data is saved")
    func scheduledJourneyRefreshCannotStartAfterExit() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let oldAPI = ControlledWorkoutRead(workoutHistoryFixture(id: "departed-journey"))
        let newAPI = ControlledWorkoutRead(workoutHistoryFixture(id: "current-workouts"))
        let old = fixture.history(api: oldAPI)
        let current = fixture.history(api: newAPI)
        let scheduler = ControlledWorkoutRead(())
        await scheduler.holdNext()
        let scheduled = Task {
            _ = try? await scheduler.read()
            await old.refresh()
        }
        try await scheduler.waitForCalls(1)
        old.suspendRefresh()
        await current.refresh()
        await scheduler.release(1)
        await scheduled.value
        #expect(await oldAPI.calls == 0)
        #expect(fixture.history(api: newAPI).workouts.map(\.id) == ["current-workouts"])
    }

    @Test("A URL-only legacy cache cannot identify the connected account")
    func legacyURLCacheCannotSupplyAnotherReadIdentity() throws {
        let settings = ConnectionSettings.preview()
        let url = URL(string: "https://w3-\(UUID().uuidString.lowercased()).invalid")!
        settings.serverURLString = url.absoluteString
        settings.readKey = "new-account-read-key"
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in url.absoluteString.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ironroad")
            .appendingPathComponent("skills-\(String(hash, radix: 16)).json")
        try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(),
                                               withIntermediateDirectories: true)
        try JSONEncoder().encode(workoutSkillsFixture()).write(to: cache)
        defer { try? FileManager.default.removeItem(at: cache) }

        let model = SkillGridViewModel(settings: settings)

        #expect(model.totalLevel == 15)
        #expect(!model.hasLoadedOnce)
    }

    @Test("Successful reads survive offline reconstruction with their original timestamps")
    func successfulSnapshotsSurviveOfflineRelaunch() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let skillsAPI = ControlledWorkoutRead(workoutSkillsFixture())
        let historyAPI = ControlledWorkoutRead(workoutHistoryFixture())
        let skills = fixture.skills(api: skillsAPI, date: date)
        let history = fixture.history(api: historyAPI, date: date)
        await skills.refresh()
        await history.refresh()
        #expect(skills.totalLevel == 16)
        #expect(history.workouts.map(\.id) == ["workout-a"])
        await skillsAPI.fail(.transport)
        await historyAPI.fail(.transport)
        let restoredSkills = fixture.skills(api: skillsAPI, date: date.addingTimeInterval(100))
        let restoredHistory = fixture.history(api: historyAPI, date: date.addingTimeInterval(100))
        await restoredSkills.refresh()
        await restoredHistory.refresh()
        #expect(restoredSkills.totalLevel == 16)
        #expect(restoredHistory.workouts.map(\.id) == ["workout-a"])
        #expect(restoredSkills.lastSuccessfulUpdate == date)
        #expect(restoredHistory.lastSuccessfulUpdate == date)
        #expect(restoredSkills.errorMessage == SkillsAPIError.transport.errorDescription)
        #expect(restoredHistory.errorMessage == SkillsAPIError.transport.errorDescription)
    }

    @Test("Read-key and endpoint switches reset models before reading the new account")
    func scopeChangesClearBothSnapshotsSynchronously() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let skills = fixture.skills(api: ControlledWorkoutRead(workoutSkillsFixture()))
        let history = fixture.history(api: ControlledWorkoutRead(workoutHistoryFixture()))
        await skills.refresh()
        await history.refresh()
        fixture.settings.readKey = "account-b"
        skills.configurationDidChange()
        history.configurationDidChange()
        #expect(skills.totalLevel == 15)
        #expect(history.workouts.isEmpty)
        #expect(skills.lastSuccessfulUpdate == nil && history.lastSuccessfulUpdate == nil)
        fixture.settings.readKey = "account-a"
        skills.configurationDidChange()
        history.configurationDidChange()
        #expect(skills.totalLevel == 16)
        #expect(history.workouts.count == 1)
        fixture.settings.serverURLString = "https://other.invalid"
        skills.configurationDidChange()
        history.configurationDidChange()
        #expect(skills.totalLevel == 15 && history.workouts.isEmpty)
    }

    @Test("Late old-scope success cannot publish or save either snapshot")
    func lateOldScopeReadCannotWriteDisk() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let skillsAPI = ControlledWorkoutRead(workoutSkillsFixture())
        let historyAPI = ControlledWorkoutRead(workoutHistoryFixture())
        let skills = fixture.skills(api: skillsAPI)
        let history = fixture.history(api: historyAPI)
        let oldScope = ReadRequestIdentity.current(fixture.settings).scope
        await skillsAPI.holdNext()
        await historyAPI.holdNext()
        let oldSkills = Task { await skills.refresh() }
        let oldHistory = Task { await history.refresh() }
        try await skillsAPI.waitForCalls(1)
        try await historyAPI.waitForCalls(1)
        fixture.settings.readKey = "account-b"
        skills.configurationDidChange()
        history.configurationDidChange()
        await skillsAPI.succeed(workoutSkillsFixture(xp: 174))
        await historyAPI.succeed(workoutHistoryFixture(id: "workout-b"))
        await skills.refresh()
        await history.refresh()
        await skillsAPI.release(1)
        await historyAPI.release(1)
        await oldSkills.value
        await oldHistory.value
        #expect(skills.totalLevel == 17)
        #expect(history.workouts.map(\.id) == ["workout-b"])
        #expect(try fixture.skillsCache.load(scope: oldScope) == nil)
        #expect(try fixture.historyCache.load(scope: oldScope) == nil)
    }

    @Test("Cancelled reads cannot publish or persist despite a transport that completes")
    func cancelledReadCannotPersistOrPublish() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let skillsAPI = ControlledWorkoutRead(workoutSkillsFixture())
        let historyAPI = ControlledWorkoutRead(workoutHistoryFixture())
        let skills = fixture.skills(api: skillsAPI)
        let history = fixture.history(api: historyAPI)
        await skillsAPI.holdNext()
        await historyAPI.holdNext()
        let first = Task { await skills.refresh() }
        let second = Task { await history.refresh() }
        try await skillsAPI.waitForCalls(1)
        try await historyAPI.waitForCalls(1)
        first.cancel()
        second.cancel()
        await skillsAPI.release(1)
        await historyAPI.release(1)
        await first.value
        await second.value
        #expect(skills.totalLevel == 15 && history.workouts.isEmpty)
        #expect(skills.errorMessage == nil && history.errorMessage == nil)
        #expect(!skills.isLoading && !history.isLoading)
        let scope = ReadRequestIdentity.current(fixture.settings).scope
        #expect(try fixture.skillsCache.load(scope: scope) == nil)
        #expect(try fixture.historyCache.load(scope: scope) == nil)
    }

    @Test("Old read error and cleanup cannot retire a held replacement")
    func oldCleanupCannotRetireReplacement() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let api = ControlledWorkoutRead(workoutSkillsFixture())
        await api.fail(.transport)
        let model = fixture.skills(api: api)
        await api.holdNext()
        let old = Task { await model.refresh() }
        try await api.waitForCalls(1)
        model.cancelRefresh()
        await api.succeed(workoutSkillsFixture())
        await api.holdNext()
        let replacement = Task { await model.refresh() }
        try await api.waitForCalls(2)
        await api.release(1)
        await old.value
        #expect(model.isLoading)
        #expect(model.errorMessage == nil)
        await api.release(2)
        await replacement.value
        #expect(model.totalLevel == 16 && !model.isLoading)
    }

    @Test("Saved notification-key rotation preserves cache and rejects an old in-flight response")
    func notificationKeyRotationPreservesCacheButRejectsOldRead() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let api = ControlledWorkoutRead(workoutSkillsFixture())
        let model = fixture.skills(api: api)
        await model.refresh()
        let savedAt = model.lastSuccessfulUpdate
        await api.succeed(workoutSkillsFixture(xp: 174))
        await api.holdNext()
        let old = Task { await model.refresh() }
        try await api.waitForCalls(2)
        #expect(fixture.settings.save(serverURLString: fixture.settings.serverURLString,
            readKey: fixture.settings.readKey, appWriteKey: "app-key", notificationWriteKey: "new-notification-key",
            accountTag: nil, appleUserID: nil))
        #expect(model.totalLevel == 16)
        await api.release(2)
        await old.value
        #expect(model.totalLevel == 16)
        #expect(model.lastSuccessfulUpdate == savedAt)
    }

    @Test("Malformed or duplicate payloads retain good data and never replace its cache")
    func malformedReadRetainsLastGoodSnapshot() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let api = ControlledWorkoutRead(workoutSkillsFixture())
        let historyAPI = ControlledWorkoutRead(workoutHistoryFixture())
        let skills = fixture.skills(api: api)
        let history = fixture.history(api: historyAPI)
        await skills.refresh()
        await history.refresh()
        let row = workoutSkillsFixture().skills[0]
        await api.succeed(.init(skills: [row, row], totalLevel: 17))
        let workout = workoutHistoryFixture().workouts[0]
        await historyAPI.succeed(.init(workouts: [workout, workout]))
        await skills.refresh()
        await history.refresh()
        #expect(skills.totalLevel == 16)
        #expect(history.workouts.count == 1)
        #expect(skills.errorMessage == SkillsAPIError.malformedResponse.errorDescription)
        #expect(history.errorMessage == SkillsAPIError.malformedResponse.errorDescription)
        let scope = ReadRequestIdentity.current(fixture.settings).scope
        #expect(try fixture.skillsCache.load(scope: scope)?.value == workoutSkillsFixture())
        #expect(try fixture.historyCache.load(scope: scope)?.value == workoutHistoryFixture())
    }

    @Test("A lift that waits for the player's weight is in the Log, with no signal too, until it is paid")
    func waitingForWeight() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let lift = WaitingWorkoutPayload(id: "ironroad-1", title: "Push", startedAt: Date(timeIntervalSince1970: 1_799_996_400),
                                         endedAt: Date(timeIntervalSince1970: 1_800_000_000), setCount: 16)
        let api = ControlledWorkoutRead(WorkoutListPayload(workouts: [], waiting: [lift])), history = fixture.history(api: api)
        await history.refresh()
        #expect(history.waiting == [lift] && history.workouts.isEmpty)
        #expect(fixture.history(api: api).waiting == [lift])
        await api.succeed(workoutHistoryFixture(id: "ironroad-1"))
        await history.refresh()
        #expect(history.waiting.isEmpty && history.workouts.map(\.id) == ["ironroad-1"])
    }

    @Test("Disk failure reports lost offline storage without discarding a valid network read")
    func saveFailureKeepsCurrentReadAndReportsError() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        try Data("not a directory".utf8).write(to: fixture.directory)
        let model = fixture.skills(api: ControlledWorkoutRead(workoutSkillsFixture()))
        await model.refresh()
        #expect(model.totalLevel == 16)
        #expect(model.errorMessage == nil)
        #expect(model.cacheErrorMessage == ReadSnapshotCacheError.cannotSave.localizedDescription)
        #expect(model.lastSuccessfulUpdate != nil)
    }
}

func workoutSkillsFixture(xp: Double = 83) -> SkillsPayload {
    let level = LevelCurve.level(forXP: Int(xp))
    return SkillsPayload(skills: [SkillPayload(skill: Skill.chest.rawValue,
        displayName: Skill.chest.displayName, level: level, earnedXP: xp,
        grantedXP: 0, totalXP: xp, xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: Int(xp)),
        progress: LevelCurve.progressThroughLevel(fromXP: Int(xp)))], totalLevel: level + 14)
}

func workoutHistoryFixture(id: String = "workout-a") -> WorkoutListPayload {
    .init(workouts: [.init(id: id, title: "Bench day", startedAt: nil,
        endedAt: Date(timeIntervalSince1970: 1_800_000_000), exerciseCount: 1,
        attributions: [.init(skill: .chest, xp: 83)], detailsAvailable: true)])
}

@MainActor
struct WorkoutReadFixture {
    let settings: ConnectionSettings
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var skillsCache: ReadSnapshotCache<SkillsPayload> { .skills(rootURL: directory) }
    var historyCache: ReadSnapshotCache<WorkoutListPayload> { .history(rootURL: directory) }

    init() {
        settings = .preview()
        settings.serverURLString = "https://w3.invalid"
        settings.readKey = "account-a"
    }
    func removeCache() { try? FileManager.default.removeItem(at: directory) }
    func skills(api: ControlledWorkoutRead<SkillsPayload>, date: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> SkillGridViewModel {
        SkillGridViewModel(settings: settings, cache: skillsCache, now: { date },
                          request: { _, _ in try await api.read() })
    }
    func history(api: ControlledWorkoutRead<WorkoutListPayload>,
                 drops: ControlledWorkoutRead<SessionDropsPayload>? = nil,
                 opener: DropOpenRecorder? = nil,
                 date: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> PhoneAdventureLogViewModel {
        PhoneAdventureLogViewModel(settings: settings, cache: historyCache, now: { date },
                                   request: { _, _ in try await api.read() },
                                   dropsRequest: { url, key in
                                       guard let drops else { return try await noWorkoutDrops(url, key) }
                                       return try await drops.read()
                                   },
                                   openDropRequest: { _, _, writeKey, workoutID in
                                       guard let opener else { throw SkillsAPIError.transport }
                                       return try await opener.open(writeKey: writeKey, workoutID: workoutID)
                                   })
    }
}

/// Keeps a history model that is not about drops off the network: the
/// production default reads `GET /drops` beside every `GET /workouts`.
let noWorkoutDrops: @Sendable (URL, String) async throws -> SessionDropsPayload = { _, _ in
    SessionDropsPayload(bundles: [], fragmentSets: [])
}

actor ControlledWorkoutRead<Value: Sendable> {
    private var response: Result<Value, SkillsAPIError>
    private var holdsNext = false
    private var held: [Int: CheckedContinuation<Void, Never>] = [:]
    private(set) var calls = 0

    init(_ value: Value) { response = .success(value) }
    func succeed(_ value: Value) { response = .success(value) }
    func fail(_ error: SkillsAPIError) { response = .failure(error) }
    func holdNext() { holdsNext = true }
    func release(_ call: Int) { held.removeValue(forKey: call)?.resume() }
    /// Teardown must also disarm a not-yet-started held read.
    func releaseAll() {
        holdsNext = false
        let continuations = Array(held.values)
        held.removeAll()
        for continuation in continuations { continuation.resume() }
    }
    func read() async throws -> Value {
        calls += 1
        let call = calls
        let captured = response
        if holdsNext {
            holdsNext = false
            await withCheckedContinuation { held[call] = $0 }
        }
        return try captured.get()
    }
    func waitForCalls(_ expected: Int) async throws {
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while calls < expected {
            guard ContinuousClock.now < deadline else { throw WorkoutReadTestError.timedOut }
            await Task.yield()
        }
    }
}

enum WorkoutReadTestError: Error { case timedOut }

// A count of Task.yield() calls is not a timeout. On 22 September 2026, on a
// loaded Mac mini simulator, 10,000 yields lasted 11-18 ms while the main actor
// needed 32-89 ms to start the refresh the test awaited behind a full-screen
// outcome, so the wait gave up before the app did. Bound waits by the clock.
let workoutTestWaitLimit: Duration = .seconds(5)

func liveSkillForecastFixture(at: Date) -> SkillsPayload {
    let base = workoutSkillsFixture(xp: 174)
    return SkillsPayload(skills: base.skills, totalLevel: base.totalLevel,
        decayForecast: .init(generatedAt: at, skills: [
            .init(skill: .chest, totalXPBefore: 174, totalXPAfter: 83, levelBefore: 3, levelAfter: 2)
        ]))
}
