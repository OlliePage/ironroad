import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
struct PhoneDiaryCelebrationQueueTests {
    private static func task(id: String, text: String = "Bench press your body mass for 5 repetitions",
                             completedAt: Date? = Date()) -> DiaryTaskPayload {
        DiaryTaskPayload(id: id, text: text, detail: nil, completedAt: completedAt,
                         evidence: completedAt == nil ? nil : "done", progress: nil, strike: nil)
    }

    private static func tier(_ tier: DiaryTier, tasks: [DiaryTaskPayload]) -> DiaryTierPayload {
        let completed = tasks.filter(\.isComplete).count
        return DiaryTierPayload(tier: tier, name: DiaryCopy.tierName(tier), tasks: tasks, completedCount: completed,
                                taskCount: tasks.count, reward: DiaryRewardPayload(
                                    items: [DiaryRewardItemPayload(itemID: "lamp", name: "Standard Lamp", quantity: 1)],
                                    claimable: completed == tasks.count, claimedAt: nil))
    }

    private static func book(diaries: [DiaryPayload], notices: [DiaryNoticePayload]) -> DiariesPayload {
        DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: diaries, notices: notices)
    }

    private static func store(book: DiariesPayload, seen: @escaping PhoneDiaryStore.Seen) -> PhoneDiaryStore {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        return PhoneDiaryStore(settings: settings, initialBook: book, seen: seen)
    }

    @Test("presentIfNeeded builds a session from the store's unseen notices and does nothing with none")
    func presentIfNeededBuildsFromNotices() async throws {
        let tasks = [Self.task(id: "e1")]
        let diary = DiaryPayload(id: "road", name: "Road", motto: "—", icon: "road", tiers: [Self.tier(.easy, tasks: tasks)])
        let notice = DiaryNoticePayload(taskID: "e1", diary: "road", tier: .easy, completedAt: Date(), message: "Well done!", tierMessage: nil)
        let recorder = SeenRecorder()
        let store = Self.store(book: Self.book(diaries: [diary], notices: [notice]),
                               seen: { _, _, _, ids in await recorder.record(ids); return DiaryAcknowledgementReceipt(acknowledged: ids.count) })
        let queue = PhoneDiaryCelebrationQueue(diaries: store)
        #expect(!queue.isPresenting)
        queue.presentIfNeeded()
        #expect(queue.isPresenting)
        #expect(queue.pages.count == 1)

        let emptyStore = Self.store(book: Self.book(diaries: [], notices: []), seen: { _, _, _, ids in
            await recorder.record(ids); return DiaryAcknowledgementReceipt(acknowledged: ids.count)
        })
        let emptyQueue = PhoneDiaryCelebrationQueue(diaries: emptyStore)
        emptyQueue.presentIfNeeded()
        #expect(!emptyQueue.isPresenting)
    }

    @Test("Acknowledgement posts each task id exactly once as the session advances")
    func acknowledgesOncePerAdvance() async throws {
        let tasks = ["a1", "a2", "a3"].map { Self.task(id: $0) }
        let diary = DiaryPayload(id: "barbell", name: "Barbell", motto: "—", icon: "barbell", tiers: [Self.tier(.easy, tasks: tasks)])
        let notices = ["a1", "a2", "a3"].map {
            DiaryNoticePayload(taskID: $0, diary: "barbell", tier: .easy, completedAt: Date(), message: "Well done!", tierMessage: nil)
        }
        let recorder = SeenRecorder()
        let store = Self.store(book: Self.book(diaries: [diary], notices: notices),
                               seen: { _, _, _, ids in await recorder.record(ids); return DiaryAcknowledgementReceipt(acknowledged: ids.count) })
        let queue = PhoneDiaryCelebrationQueue(diaries: store)
        queue.presentIfNeeded()
        #expect(queue.pageCount == 3)

        queue.advance()
        #expect(await recorder.all(1) == [["a1"]])

        queue.advance()
        #expect(await recorder.all(2) == [["a1"], ["a2"]])

        queue.advance() // the last page: advancing past it closes the session
        #expect(await recorder.all(3) == [["a1"], ["a2"], ["a3"]])
        #expect(!queue.isPresenting)
    }

    @Test("Closing all acknowledges every page not yet passed, exactly once each")
    func closeAllAcknowledgesRemaining() async throws {
        let tasks = ["a1", "a2", "a3"].map { Self.task(id: $0) }
        let diary = DiaryPayload(id: "barbell", name: "Barbell", motto: "—", icon: "barbell", tiers: [Self.tier(.easy, tasks: tasks)])
        let notices = ["a1", "a2", "a3"].map {
            DiaryNoticePayload(taskID: $0, diary: "barbell", tier: .easy, completedAt: Date(), message: "Well done!", tierMessage: nil)
        }
        let recorder = SeenRecorder()
        let store = Self.store(book: Self.book(diaries: [diary], notices: notices),
                               seen: { _, _, _, ids in await recorder.record(ids); return DiaryAcknowledgementReceipt(acknowledged: ids.count) })
        let queue = PhoneDiaryCelebrationQueue(diaries: store)
        queue.presentIfNeeded()
        queue.advance() // acknowledges a1, moves to page 2

        // The cross closes at any instant, even mid-session: everything not
        // yet passed (a2, a3) is acknowledged as the session closes.
        queue.closeAll()
        #expect(!queue.isPresenting)
        let all = await recorder.all(3).flatMap { $0 }
        #expect(Set(all) == ["a1", "a2", "a3"])
        #expect(all.filter { $0 == "a1" }.count == 1)
    }

    @Test("A closed session is not rebuilt while its acknowledgement is still in flight")
    func closedSessionStaysClosedWhileAcknowledging() async throws {
        let tasks = [Self.task(id: "e1")]
        let diary = DiaryPayload(id: "road", name: "Road", motto: "—", icon: "road", tiers: [Self.tier(.easy, tasks: tasks)])
        let notice = DiaryNoticePayload(taskID: "e1", diary: "road", tier: .easy, completedAt: Date(), message: "Well done!", tierMessage: nil)
        let recorder = SeenRecorder()
        let store = Self.store(book: Self.book(diaries: [diary], notices: [notice]),
                               seen: { _, _, _, ids in await recorder.record(ids); return DiaryAcknowledgementReceipt(acknowledged: ids.count) })
        let queue = PhoneDiaryCelebrationQueue(diaries: store)
        queue.presentIfNeeded()
        queue.closeAll()
        // The next safe moment arrives before the seen route has answered:
        // the notice is still in the book, but must not reopen the session.
        queue.presentIfNeeded()
        #expect(!queue.isPresenting)
        #expect(await recorder.all(1) == [["e1"]])
    }

    @Test("A notice whose task has since unticked never reaches the queue's pages")
    func dropsUnTickedNotice() {
        let tasks = [Self.task(id: "e1", completedAt: nil), Self.task(id: "e2")]
        let diary = DiaryPayload(id: "road", name: "Road", motto: "—", icon: "road", tiers: [Self.tier(.easy, tasks: tasks)])
        let notices = [
            DiaryNoticePayload(taskID: "e1", diary: "road", tier: .easy, completedAt: Date(), message: "Well done!", tierMessage: nil),
            DiaryNoticePayload(taskID: "e2", diary: "road", tier: .easy, completedAt: Date(), message: "Well done!", tierMessage: nil)
        ]
        let store = Self.store(book: Self.book(diaries: [diary], notices: notices),
                               seen: { _, _, _, ids in DiaryAcknowledgementReceipt(acknowledged: ids.count) })
        let queue = PhoneDiaryCelebrationQueue(diaries: store)
        queue.presentIfNeeded()
        guard case .task(let page) = queue.currentPage else { Issue.record("expected a task page"); return }
        #expect(page.rows.map(\.id) == ["e2"])
    }

    // MARK: The player's other device

    /// A finished tier with its chest: still to be celebrated, or already
    /// celebrated and opened on another device.
    private static func finishedTier(waiting: Bool) -> DiariesPayload {
        let task = Self.task(id: "e1", completedAt: Date(timeIntervalSince1970: 100))
        let reward = DiaryRewardPayload(items: [DiaryRewardItemPayload(itemID: "lamp", name: "Standard Lamp", quantity: 1)],
                                        claimable: waiting, claimedAt: waiting ? nil : Date(timeIntervalSince1970: 200))
        let tier = DiaryTierPayload(tier: .easy, name: "Easy", tasks: [task], completedCount: 1, taskCount: 1, reward: reward)
        let notice = DiaryNoticePayload(taskID: "e1", diary: "road", tier: .easy, completedAt: Date(timeIntervalSince1970: 100),
                                        message: "Well done!", tierMessage: "Easy tier complete")
        return book(diaries: [DiaryPayload(id: "road", name: "Road", motto: "—", icon: "road", tiers: [tier])],
                    notices: waiting ? [notice] : [])
    }

    /// A device that has just read the book from `server`, and its clock.
    private static func device(_ server: DiaryServer, health: SlowOutings? = nil) async
        -> (PhoneDiaryStore, PhoneDiaryCelebrationQueue, WallClock) {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let clock = WallClock()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = PhoneDiaryStore(settings: settings, persistence: PhoneDiaryPersistence(rootOverride: root),
                                    fetchDiaries: { _, _ in try await server.diaries() },
                                    seen: { _, _, _, ids in DiaryAcknowledgementReceipt(acknowledged: ids.count) },
                                    healthEnabled: { health != nil }, health: health,
                                    now: { clock.now })
        await store.refresh()
        return (store, PhoneDiaryCelebrationQueue(diaries: store), clock)
    }

    private static func until(_ done: @MainActor () async -> Bool) async {
        for _ in 0..<1_000 {
            if await done() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test("A celebration played on another device while this one waited does not play again")
    func playedElsewhereDoesNotPlayAgain() async {
        let server = DiaryServer(.book(Self.finishedTier(waiting: true)))
        let (store, queue, clock) = await Self.device(server)
        // Left open on the Log, where a celebration may not start.
        clock.advance(by: 60)
        await server.answer(.book(Self.finishedTier(waiting: false)))
        queue.presentIfNeeded()
        #expect(!queue.isPresenting)
        await Self.until { store.book?.notices.isEmpty == true }
        queue.presentIfNeeded()
        #expect(!queue.isPresenting)
        #expect(await server.reads == 2)
    }

    @Test("A book from moments ago plays at once, and an older one after one more read")
    func aFreshBookNeedsNoSecondRead() async {
        let server = DiaryServer(.book(Self.finishedTier(waiting: true)))
        let (_, first, _) = await Self.device(server)
        first.presentIfNeeded()
        #expect(first.isPresenting)
        #expect(await server.reads == 1)

        let (store, second, clock) = await Self.device(server)
        clock.advance(by: 60)
        second.presentIfNeeded()
        #expect(!second.isPresenting)
        await Self.until { store.answeredAt == clock.now }
        second.presentIfNeeded()
        #expect(second.isPresenting)
        #expect(await server.reads == 3)
    }

    @Test("With no connection a celebration waits, and plays once the server answers")
    func offlineCelebrationWaits() async {
        let server = DiaryServer(.book(Self.finishedTier(waiting: true)))
        let (store, queue, clock) = await Self.device(server)
        clock.advance(by: 60)
        await server.answer(.offline)
        queue.presentIfNeeded()
        await Self.until { await server.reads == 2 }
        await Self.until { !store.isLoading }
        queue.presentIfNeeded()
        #expect(!queue.isPresenting && store.book?.notices.count == 1)
        await Self.until { await server.reads == 3 }
        await Self.until { !store.isLoading }
        await server.answer(.book(Self.finishedTier(waiting: true)))
        queue.presentIfNeeded()
        await Self.until { store.answeredAt == clock.now }
        queue.presentIfNeeded()
        #expect(queue.isPresenting)
    }

    @Test("A read that never answers is waited for only for moments")
    func aReadThatNeverAnswersIsReplaced() async {
        let server = DiaryServer(.book(Self.finishedTier(waiting: true)))
        let (store, queue, clock) = await Self.device(server)
        clock.advance(by: 60)
        await server.answer(.never)
        queue.presentIfNeeded()
        await Self.until { await server.reads == 2 }
        // The next safe moment comes while that read is still young.
        queue.presentIfNeeded()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(await server.reads == 2)
        clock.advance(by: 10)
        await server.answer(.book(Self.finishedTier(waiting: true)))
        queue.presentIfNeeded()
        await Self.until { store.answeredAt == clock.now }
        queue.presentIfNeeded()
        #expect(queue.isPresenting)
        #expect(await server.reads == 3)
    }

    @Test("A tapped notice opens the diary when the server cannot say whether its tier was celebrated")
    func aTappedNoticeWaitsForAnAnswer() async {
        let server = DiaryServer(.book(Self.finishedTier(waiting: true)))
        let (_, queue, clock) = await Self.device(server)
        let push = DiaryTierPushPayload(diary: "road", tier: .easy, diaryComplete: false)
        clock.advance(by: 60)
        await server.answer(.offline)
        #expect(await queue.handlePushTap(push) == .openDiary("road"))
        #expect(!queue.isPresenting)
        await server.answer(.book(Self.finishedTier(waiting: true)))
        #expect(await queue.handlePushTap(push) == .openedCelebration)
        #expect(queue.isPresenting)
    }

    @Test("A tapped notice and a celebration that comes due together share one read")
    func aTappedNoticeIsNotOvertaken() async {
        let server = DiaryServer(.book(Self.finishedTier(waiting: true)))
        let (_, queue, clock) = await Self.device(server)
        clock.advance(by: 60)
        queue.presentIfNeeded()
        let push = DiaryTierPushPayload(diary: "road", tier: .easy, diaryComplete: false)
        #expect(await queue.handlePushTap(push) == .openedCelebration)
        #expect(await server.reads == 2)
    }

    /// The book is on hand before the read is over: the outings in Health are
    /// sent next. The celebration can begin by itself meanwhile.
    @Test("A tapped notice leaves a celebration alone that began while the book was read")
    func aTappedNoticeDoesNotStartItAgain() async throws {
        let server = DiaryServer(.book(Self.finishedTier(waiting: true)))
        let health = SlowOutings()
        let (_, queue, clock) = await Self.device(server, health: health)
        clock.advance(by: 60)
        await health.hold()
        let push = DiaryTierPushPayload(diary: "road", tier: .easy, diaryComplete: false)
        async let opened = queue.handlePushTap(push)
        await Self.until { await health.isAsked }
        queue.presentIfNeeded()
        let page = try #require(queue.currentPage)
        #expect(queue.begin(page, chest: .closed))
        queue.showChest()
        let playing = queue.show
        await health.release()
        #expect(await opened == .openedCelebration)
        #expect(queue.currentPage?.id == page.id && queue.show == playing)
        #expect(!queue.begin(page), "Its sound would play again")
    }
}

/// Health, which can be slow to say what outings there were.
private actor SlowOutings: DiaryOutingHealthReading {
    private(set) var isAsked = false
    private var isHeld = false
    private var waiting: CheckedContinuation<Void, Never>?
    func hold() { isHeld = true; isAsked = false }
    func release() { isHeld = false; waiting?.resume(); waiting = nil }
    func outings(since: Date, until: Date) async throws -> [DiaryOutingPayload] {
        isAsked = true
        if isHeld { await withCheckedContinuation { waiting = $0 } }
        return []
    }
}

/// The one book the player's devices share.
private actor DiaryServer {
    enum Answer { case book(DiariesPayload), offline, never }
    private var next: Answer
    private(set) var reads = 0
    init(_ answer: Answer) { next = answer }
    func answer(_ answer: Answer) { next = answer }
    func diaries() async throws -> DiariesPayload {
        reads += 1
        switch next {
        case .book(let book): return book
        case .offline: throw SkillsAPIError.transport
        case .never:
            try await Task.sleep(for: .seconds(600))
            throw SkillsAPIError.transport
        }
    }
}

/// A device's own clock, moved only by the test.
private final class WallClock: @unchecked Sendable {
    private let lock = NSLock()
    private var instant = Date(timeIntervalSince1970: 1_800_000_000)
    var now: Date { lock.withLock { instant } }
    func advance(by seconds: TimeInterval) { lock.withLock { instant.addTimeInterval(seconds) } }
}

private actor SeenRecorder {
    private var calls: [[String]] = []
    func record(_ ids: [String]) { calls.append(ids) }
    /// Every call so far, waiting for `count` tasks to be acknowledged: the
    /// queue sends each one from a task of its own, which can start late.
    func all(_ count: Int) async -> [[String]] {
        let deadline = ContinuousClock.now + .seconds(10)
        while calls.joined().count < count, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
        return calls
    }
}
