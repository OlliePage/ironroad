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
