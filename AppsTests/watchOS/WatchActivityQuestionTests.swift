import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// "Same activity?", answered on the Watch with its own key.
@MainActor
@Suite("Answering Same activity? on the Watch", .serialized, .timeLimit(.minutes(1)))
final class WatchActivityQuestionTests {
    private typealias Reply = WatchActionResult<ActivityAnswerReceiptPayload, QuestionSettled>

    private var reply = Reply.unanswered
    private var account = "a"
    private var sent: [String] = []
    /// What was read again, in order.
    private var reads: [String] = []
    private var told: [String] = []
    private let sending = Gate(), reading = Gate()
    private lazy var store: WatchQuestionStore = {
        let store = WatchQuestionStore(requests: .init(account: { self.account }, answer: { id, answer in
            self.sent.append("\(id) \(answer.rawValue)")
            await self.sending.pass()
            return self.reply
        }, reread: { self.reads.append("others") }))
        store.answered = { self.told.append($0) }
        return store
    }()

    private func answer(_ answer: ActivityAnswer) -> Task<Void, Never>? {
        store.answer("health-a", answer, reloadEntry: {
            await self.reading.pass()
            self.reads.append("entry")
        })
    }

    private static func taken(_ answer: ActivityAnswer) -> Reply {
        .done(.init(recordID: "health-a", answer: answer, activityIDs: ["activity-health-a"], duplicate: false))
    }

    @Test("Taken: the entry and the rest are read again, the buttons rest until then, and a kept outing hears of it")
    func taken() async throws {
        reply = Self.taken(.separate)
        reading.isShut = true
        let answering = try #require(answer(.separate))
        #expect(store.isSending("health-a"))
        #expect(answer(.same) == nil, "One answer at a time.")
        try await reading.waitFor(1)
        #expect(store.isSending("health-a"), "The old question is still on the page.")
        reading.isShut = false
        await answering.value
        #expect(!store.isSending("health-a"))
        #expect(sent == ["health-a separate"])
        #expect(Set(reads) == ["entry", "others"] && reads.count == 2)
        #expect(told == ["health-a"])
        #expect(store.messages.isEmpty)
    }

    @Test("Settled elsewhere, or gone: everything is read again without a word, and no outing is told")
    func settled() async throws {
        reply = .refused(.init())
        await answer(.same)?.value
        #expect(Set(reads) == ["entry", "others"])
        #expect(store.messages.isEmpty)
        #expect(!store.isSending("health-a"))
        #expect(told.isEmpty)
    }

    @Test("Settled here or elsewhere: an entry opened again meanwhile is told, once the buttons are free",
          arguments: [Reply.done(.init(recordID: "health-a", answer: .same, activityIDs: [], duplicate: false)), .refused(.init()),
                      .unanswered, .notSent(.noSignal)])
    fileprivate func tellsOtherPages(reply: WatchActionResult<ActivityAnswerReceiptPayload, QuestionSettled>) async throws {
        self.reply = reply
        var heard: [Bool] = []
        store.settled = { heard.append(self.store.isSending("health-a") || Set(self.reads) != ["entry", "others"]) }
        await answer(.same)?.value
        let isSettled = switch reply { case .done, .refused: true; default: false }
        #expect(heard == (isSettled ? [false] : []))
    }

    @Test("Leaving the page forgets why an answer failed, but not that it may have arrived")
    func leaving() async throws {
        await answer(.same)?.value
        store.forget("health-b")
        #expect(store.messages.count == 1)
        store.forget("health-a")
        #expect(store.messages.isEmpty, "On the next visit there may be signal again.")
        reply = .notSent(.unreachable)
        await answer(.same)?.value
        #expect(store.messages == ["health-a": "Can't reach Ironroad. Try again."])
    }

    @Test("No signal: it says so and stays open")
    func noSignal() async throws {
        reply = .notSent(.noSignal)
        await answer(.same)?.value
        #expect(store.messages == ["health-a": "No signal. Try again when this Watch is online."])
        #expect(!store.isSending("health-a"))
        #expect(told.isEmpty)
        reply = Self.taken(.same)
        await answer(.same)?.value
        #expect(store.messages.isEmpty)
        #expect(sent.count == 2)
    }

    @Test("No answer: it may have arrived, so all is read again and nothing later says that nothing was sent")
    func noAnswer() async throws {
        await answer(.same)?.value
        #expect(store.messages == ["health-a": "No answer yet. Tap to check."])
        #expect(Set(reads) == ["entry", "others"])
        reply = .notSent(.unreachable)
        await answer(.same)?.value
        #expect(store.messages == ["health-a": "Can't reach Ironroad. Try again."])
    }

    @Test("After a failure the buttons work again at once, however long the reading takes")
    func failureDoesNotWait() async throws {
        reply = .notSent(.noSignal)
        reading.isShut = true
        let first = try #require(answer(.same))
        try await reading.waitFor(1)
        #expect(!store.isSending("health-a"))
        sending.isShut = true
        let second = try #require(answer(.same))
        try await sending.waitFor(1)
        reading.isShut = false
        await first.value
        #expect(store.isSending("health-a"), "The first answer's reading must not free the second's buttons.")
        sending.isShut = false
        await second.value
        #expect(!store.isSending("health-a"))
    }

    @Test("Another account shows none of it and reads nothing; the same one connected again loses nothing",
          arguments: [Reply.unanswered, .superseded, .refused(.init())])
    fileprivate func anotherAccount(answered: WatchActionResult<ActivityAnswerReceiptPayload, QuestionSettled>) async throws {
        reply = answered
        sending.isShut = true
        let answering = try #require(answer(.same))
        try await sending.waitFor(1)
        store.accountMayHaveChanged()
        #expect(store.isSending("health-a"))
        account = "b"
        store.accountMayHaveChanged()
        #expect(!store.isSending("health-a"))
        sending.isShut = false
        await answering.value
        #expect(store.messages.isEmpty && reads.isEmpty && told.isEmpty)
    }
}
