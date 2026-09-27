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

    @Test("A definite diaries_unavailable answer hides the Achievements switch; any other failure does not")
    func diariesOffHidesSwitch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = PhoneDiaryPersistence(rootOverride: root)
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        let offStore = PhoneDiaryStore(settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in throw SkillsAPIError.diariesDisabled })
        await offStore.refresh()
        #expect(!offStore.showsAchievementsSwitch)
        #expect(offStore.book == nil)

        settings.readKey = "read-2"
        let transportFailureStore = PhoneDiaryStore(settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in throw SkillsAPIError.transport })
        await transportFailureStore.refresh()
        #expect(transportFailureStore.showsAchievementsSwitch)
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
