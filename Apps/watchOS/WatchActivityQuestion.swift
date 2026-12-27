import IronroadCore
import Observation
import SwiftUI

/// What answering needs from the rest of the app.
struct WatchQuestionRequests {
    /// The account being asked. An answer for another one is dropped whole.
    var account: @MainActor () -> String
    var answer: @MainActor (_ recordID: String, ActivityAnswer) async -> WatchActionResult<ActivityAnswerReceiptPayload, QuestionSettled>
    /// Reads again what an answer changes, beside the entry it is on: history, skills and results.
    var reread: @MainActor () async -> Void
}

/// The "Same activity?" answers on their way from this Watch. The hub keeps it, so an answer outlives the
/// page it was given on.
@MainActor
@Observable
final class WatchQuestionStore {
    /// Told of every answer the server has taken from this Watch: a kept outing may be waiting for it.
    @ObservationIgnored var answered: (@MainActor (_ recordID: String) async -> Void)?
    /// Told once a question no longer stands, whoever settled it: its entry may have been left and opened
    /// again meanwhile, and would go on showing it.
    @ObservationIgnored var settled: (@MainActor () -> Void)?
    /// Why the last answer to each question has not settled it.
    private(set) var messages: [String: String] = [:]
    private var sending: Set<String> = []
    /// Questions answered without a reply, so that no later sentence says that nothing was sent.
    @ObservationIgnored private var unanswered: Set<String> = []
    @ObservationIgnored private var account: String
    @ObservationIgnored private let requests: WatchQuestionRequests

    init(requests: WatchQuestionRequests) {
        self.requests = requests
        account = requests.account()
    }

    func isSending(_ recordID: String) -> Bool { sending.contains(recordID) }

    /// Sends the player's answer. Returns nil while an earlier one to the same question is on its way.
    ///
    /// Taken, already settled or gone: each means that the entry has changed, so it is read again, and the
    /// buttons stay out of use until it has been. Anything else leaves the question open.
    @discardableResult
    func answer(_ recordID: String, _ answer: ActivityAnswer,
                reloadEntry: @escaping @MainActor () async -> Void) -> Task<Void, Never>? {
        guard sending.insert(recordID).inserted else { return nil }
        messages[recordID] = nil
        let asked = requests.account()
        return Task {
            let result = await requests.answer(recordID, answer)
            // Another account's page has nothing to do with this one.
            guard asked == requests.account() else { return }
            var isSettled = false, isTaken = false
            switch result {
            case .done: (isSettled, isTaken) = (true, true)
            case .refused: isSettled = true
            case .notSent(let reason):
                messages[recordID] = WatchActionCopy.message(for: reason, isRetry: unanswered.contains(recordID))
            case .unanswered:
                unanswered.insert(recordID)
                messages[recordID] = WatchActionCopy.unanswered
            case .superseded: return
            }
            if isSettled { unanswered.remove(recordID) } else { sending.remove(recordID) }
            async let entry: Void = reloadEntry()
            await requests.reread()
            await entry
            guard asked == requests.account() else { return }
            if isSettled {
                sending.remove(recordID)
                settled?()
            }
            if isTaken { await answered?(recordID) }
        }
    }

    /// The page has gone, and with it the reason an answer failed. That may no longer be so on the next visit.
    func forget(_ recordID: String) { messages[recordID] = nil }

    /// Another account has other questions. The same one, connected again, loses nothing.
    func accountMayHaveChanged() {
        guard account != requests.account() else { return }
        account = requests.account()
        messages = [:]
        sending = []
        unanswered = []
    }
}

/// Where a receipt sends the answer to its question.
struct WatchQuestionAnswers {
    let store: WatchQuestionStore
    /// Reads the entry the question is on again.
    let reloadEntry: @MainActor () async -> Void
}

/// "Same activity?" in the server's own words, with its two buttons.
struct WatchActivityQuestion: View {
    let question: ActivityQuestionPayload
    let answers: WatchQuestionAnswers?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(question.prompt).ironroadText(.body, size: 16).foregroundStyle(WatchMasterStyle.gold)
            Text(question.detail).ironroadText(.body, size: 13).foregroundStyle(WatchMasterStyle.cream)
            if let answers {
                VStack(spacing: 6) {
                    button(question.sameLabel, .same, answers)
                    button(question.separateLabel, .separate, answers)
                }
                .disabled(answers.store.isSending(question.recordID))
                if let message = answers.store.messages[question.recordID] {
                    Text(message).ironroadText(.body, size: 13).foregroundStyle(IronroadStyle.lagging)
                        .accessibilityIdentifier("watch.question.message")
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .containerIdentifier("watch.question")
        .onDisappear { answers?.store.forget(question.recordID) }
    }

    private func button(_ label: String, _ answer: ActivityAnswer, _ answers: WatchQuestionAnswers) -> some View {
        Button(label) { answers.store.answer(question.recordID, answer, reloadEntry: answers.reloadEntry) }
            .buttonStyle(WatchWorkoutButtonStyle(emphasized: true))
            .accessibilityIdentifier("watch.question.\(answer.rawValue)")
    }
}
