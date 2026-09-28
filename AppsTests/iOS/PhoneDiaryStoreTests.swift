import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
struct PhoneDiaryStoreTests {
    private static func task(id: String, completedAt: Date? = nil, evidence: String? = nil) -> DiaryTaskPayload {
        DiaryTaskPayload(id: id, text: "Bench press your body mass for 5 repetitions", detail: nil,
                        completedAt: completedAt, evidence: evidence, progress: nil, strike: nil)
    }

    private static func book(taskDone: Bool) -> DiariesPayload {
        let tasks = [Self.task(id: "t1", completedAt: taskDone ? Date(timeIntervalSince1970: 100) : nil,
                               evidence: taskDone ? "Bench Press (Barbell), 80 kg × 5" : nil)]
        let tier = DiaryTierPayload(tier: .easy, name: "Easy", tasks: tasks, completedCount: taskDone ? 1 : 0,
                                    taskCount: 1, reward: DiaryRewardPayload(items: [], claimable: false, claimedAt: nil))
        let diary = DiaryPayload(id: "barbell", name: "Barbell", motto: "Iron sharpens iron.", icon: "barbell",
                                 tiers: [tier])
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [diary], notices: [])
    }

    @Test("Strike and restore call the right route exactly once, and refresh the book from its reply")
    func strikeAndRestoreCallTheirRoute() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let calls = CallRecorder()
        let struckBook = Self.book(taskDone: false)
        let doneBook = Self.book(taskDone: true)
        let store = PhoneDiaryStore(
            settings: settings, initialBook: doneBook,
            strike: { _, _, _, taskID in await calls.record("strike", taskID); return struckBook },
            restore: { _, _, _, taskID in await calls.record("restore", taskID); return doneBook }
        )
        await store.untick("t1")
        #expect(await calls.all(named: "strike") == ["t1"])
        #expect(store.book?.diaries.first?.tiers.first?.tasks.first?.isComplete == false)
        await store.restoreTask("t1")
        #expect(await calls.all(named: "restore") == ["t1"])
        #expect(store.book?.diaries.first?.tiers.first?.tasks.first?.isComplete == true)
    }

    /// Review finding 14: the test above only ever calls `untick` once,
    /// serially, so `pendingTaskIDs` — the guard that is supposed to make a
    /// double tap safe — was never actually exercised by a second call
    /// arriving while the first was still in flight. This one holds the
    /// first call open with `AsyncGate` and fires a genuine second tap
    /// against it.
    @Test("A double tap on the same task calls the route only once, while the first call is still in flight")
    func doubleTapCallsRouteOnlyOnce() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let calls = CallRecorder()
        let doneBook = Self.book(taskDone: true)
        let struckBook = Self.book(taskDone: false)
        let gate = AsyncGate()
        let store = PhoneDiaryStore(
            settings: settings, initialBook: doneBook,
            strike: { _, _, _, taskID in
                await calls.record("strike", taskID)
                return await gate.waitThenReturn(struckBook)
            }
        )
        let first = Task { await store.untick("t1") }
        await gate.waitUntilFetchStarted()
        // The first call is in flight (`pendingTaskIDs` already holds
        // "t1"); a second tap arriving now must be a genuine no-op.
        await store.untick("t1")
        #expect(await calls.all(named: "strike") == ["t1"])
        await gate.release()
        await first.value
        #expect(await calls.all(named: "strike") == ["t1"])
        #expect(store.book?.diaries.first?.tiers.first?.tasks.first?.isComplete == false)
    }

    @Test("A failed untick springs the row back: the book stays exactly as it was, with a short message")
    func offlineSpringBack() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let doneBook = Self.book(taskDone: true)
        let store = PhoneDiaryStore(
            settings: settings, initialBook: doneBook,
            strike: { _, _, _, _ in throw SkillsAPIError.transport }
        )
        await store.untick("t1")
        #expect(store.book == doneBook)
        #expect(store.book?.diaries.first?.tiers.first?.tasks.first?.isComplete == true)
        #expect(store.actionMessage == DiaryCopy.swipeOfflineMessage)
    }

    @Test("The cached book on disk shows before the network answers, so the tab opens at once and reads offline")
    func cachedBookShownBeforeNetworkAnswers() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        let persistence = PhoneDiaryPersistence(rootOverride: root)
        let cachedBook = Self.book(taskDone: true)
        try await persistence.save(cachedBook, scope: RecoveryEnergyScopeIdentity.make(
            baseURL: settings.cacheBaseURL, readKey: settings.readKey))

        let gate = AsyncGate()
        let store = PhoneDiaryStore(
            settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in await gate.waitThenReturn(Self.book(taskDone: false)) }
        )
        let refreshTask = Task { await store.refresh() }
        await gate.waitUntilFetchStarted()
        #expect(store.book == cachedBook)
        await gate.release()
        await refreshTask.value
        #expect(store.book == Self.book(taskDone: false))
    }

    /// Review finding 1: the switch must show only for a definite "diaries
    /// are on" answer (live, or a cache saved from one) — never for
    /// `.unknown` (unconfigured, never yet fetched), a transport failure, a
    /// timeout, or a 404 from a server that predates this route, since none
    /// of those is evidence the feature is on.
    @Test("The switch shows only for a definite \"diaries are on\" answer, and a later \"off\" answer clears the cache")
    func switchShowsOnlyWhenDefinitelyOn() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = PhoneDiaryPersistence(rootOverride: root)
        let settings = ConnectionSettings.preview()

        let unconfigured = PhoneDiaryStore(settings: settings, persistence: persistence, fetchDiaries: { _, _ in
            Issue.record("must not fetch while unconfigured"); throw SkillsAPIError.notConfigured
        })
        await unconfigured.refresh()
        #expect(!unconfigured.showsAchievementsSwitch)

        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"

        let transportFailureStore = PhoneDiaryStore(settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in throw SkillsAPIError.transport })
        await transportFailureStore.refresh()
        #expect(!transportFailureStore.showsAchievementsSwitch)

        let notFoundStore = PhoneDiaryStore(settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in throw SkillsAPIError.server(status: 404) })
        await notFoundStore.refresh()
        #expect(!notFoundStore.showsAchievementsSwitch)

        let onBook = Self.book(taskDone: true)
        let onStore = PhoneDiaryStore(settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in onBook })
        await onStore.refresh()
        #expect(onStore.showsAchievementsSwitch)

        // A later definite "off" answer hides the switch again, and deletes
        // the cache the "on" answer just saved: a stale cache must never
        // resurface as "available" on a future offline launch.
        let offStore = PhoneDiaryStore(settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in throw SkillsAPIError.diariesDisabled })
        await offStore.refresh()
        #expect(!offStore.showsAchievementsSwitch)
        #expect(offStore.book == nil)

        let afterOffTransportFailure = PhoneDiaryStore(settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in throw SkillsAPIError.transport })
        await afterOffTransportFailure.refresh()
        #expect(!afterOffTransportFailure.showsAchievementsSwitch)
        #expect(afterOffTransportFailure.book == nil)
    }

    /// Review finding 2, second half: uploading must never even ask Health
    /// for outings while the server has diaries off — there would be
    /// nowhere for the server to put them, and it would be evidence-free
    /// network activity for no reason.
    @Test("Nothing uploads to Health while diaries are off, even with Health enabled")
    func noUploadWhileDiariesOff() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let queryRecorder = OutingQueryRecorder()
        let submitRecorder = SubmittedOutingsRecorder()
        let health = FakeHealthOutingReader(outings: [
            DiaryOutingPayload(id: "hike-1", kind: .hiking, startedAt: Date(),
                              endedAt: Date().addingTimeInterval(1_800), durationSeconds: 1_800,
                              distanceMetres: nil, ascentMetres: 120)
        ], recorder: queryRecorder)
        let store = PhoneDiaryStore(
            settings: settings, fetchDiaries: { _, _ in throw SkillsAPIError.diariesDisabled },
            healthEnabled: { true }, health: health,
            submitOutings: { _, _, _, outings in
                await submitRecorder.record(outings)
                return DiaryOutingReceipt(recorded: outings.count, duplicates: 0, conflicts: [], newlyCompleted: [])
            }
        )
        await store.refresh()
        #expect(await !queryRecorder.wasQueried)
        #expect(await submitRecorder.all().isEmpty)
    }

    /// Review finding 2, first half: once a refresh confirms diaries are
    /// on, the Health outings the Hills, Water and Mobility diaries need
    /// upload, and a second refresh does not resend one the ledger already
    /// has recorded.
    @Test("Health outings upload once a refresh confirms diaries are on, and are not resent on a later refresh")
    func uploadsHealthOutingsOnceDiariesAreOn() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let ledger = PhoneDiaryOutingLedger(rootOverride: root)
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let onBook = Self.book(taskDone: true)
        let outing = DiaryOutingPayload(
            id: "hike-1", kind: .hiking, startedAt: Date(timeIntervalSince1970: 100),
            endedAt: Date(timeIntervalSince1970: 2_000), durationSeconds: 1_900,
            distanceMetres: 8_000, ascentMetres: 350
        )
        let health = FakeHealthOutingReader(outings: [outing], recorder: nil)
        let submitRecorder = SubmittedOutingsRecorder()
        let store = PhoneDiaryStore(
            settings: settings, fetchDiaries: { _, _ in onBook },
            healthEnabled: { true }, health: health, outingLedger: ledger,
            submitOutings: { _, _, _, outings in
                await submitRecorder.record(outings)
                return DiaryOutingReceipt(recorded: outings.count, duplicates: 0, conflicts: [], newlyCompleted: [])
            }
        )
        await store.refresh()
        #expect(await submitRecorder.all().map(\.id) == ["hike-1"])

        let scope = RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
        #expect(try await ledger.sentIDs(scope: scope) == ["hike-1"])

        // A second refresh sees the same Health outing again (Health always
        // returns everything in the lookback window), but the ledger has
        // already recorded it, so nothing is resubmitted.
        await store.refresh()
        #expect(await submitRecorder.all().map(\.id) == ["hike-1"])
    }
}

private struct FakeHealthOutingReader: DiaryOutingHealthReading {
    let outings: [DiaryOutingPayload]
    let recorder: OutingQueryRecorder?

    func outings(since: Date, until: Date) async throws -> [DiaryOutingPayload] {
        await recorder?.record(since: since, until: until)
        return outings
    }
}

private actor OutingQueryRecorder {
    private(set) var wasQueried = false

    func record(since: Date, until: Date) {
        wasQueried = true
    }
}

private actor SubmittedOutingsRecorder {
    private var batches: [[DiaryOutingPayload]] = []

    func record(_ outings: [DiaryOutingPayload]) {
        batches.append(outings)
    }

    func all() -> [DiaryOutingPayload] {
        batches.flatMap { $0 }
    }
}

/// Records calls made from `@Sendable` route closures, which a plain `var`
/// captured by value cannot do under strict concurrency.
private actor CallRecorder {
    private var calls: [(name: String, taskID: String)] = []

    func record(_ name: String, _ taskID: String) { calls.append((name, taskID)) }

    func all(named name: String) -> [String] {
        calls.filter { $0.name == name }.map(\.taskID)
    }
}

/// Lets a test observe that a fetch has actually started (not merely been
/// scheduled) before asserting on the cached value it should not yet have
/// overwritten, then releases it to complete.
private actor AsyncGate {
    private var started: CheckedContinuation<Void, Never>?
    private var releaseContinuation: CheckedContinuation<Void, Never>?
    private var hasStarted = false

    func waitThenReturn(_ value: DiariesPayload) async -> DiariesPayload {
        hasStarted = true
        started?.resume(); started = nil
        await withCheckedContinuation { releaseContinuation = $0 }
        return value
    }

    func waitUntilFetchStarted() async {
        if hasStarted { return }
        await withCheckedContinuation { started = $0 }
    }

    func release() { releaseContinuation?.resume(); releaseContinuation = nil }
}
