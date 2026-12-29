import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// What an outing's journey came to, whichever words the server used.
private enum Ending: Equatable {
    case taken(String), alreadyHeld, rejected, busy, wait(WatchOutingWait)

    init(_ result: WatchOutingSendResult) {
        self = switch result {
        case .taken(let receipt): .taken(receipt.submissionID)
        case .alreadyHeld: .alreadyHeld
        case .rejected: .rejected
        case .busy: .busy
        case .wait(let reason): .wait(reason)
        }
    }

    init(_ result: WatchVisitResult) {
        self = switch result {
        case .settled(let receipt): .taken("\(receipt.eventID)")
        case .refused: .rejected
        case .busy: .busy
        case .wait(let reason): .wait(reason)
        }
    }
}

@MainActor
@Suite("Sending an outing from the Watch", .serialized)
struct WatchOutingActionsTests {
    /// Not what an encoder would write, so that a test can see them unchanged.
    private let body = Data(#"{ "distance_metres": 8000.0 }"#.utf8)
    private let submissionID = "activity-health-fixture"

    private func receipt() throws -> Data {
        try APIJSONCoding.encode(HealthActivityReceiptPayload(submissionID: submissionID, activityID: "a1", linkState: .founding,
            method: .performanceDistance, explanation: "Paid by distance.", baseXP: [], duplicate: false))
    }

    private func refusal(_ code: String, reason: String? = nil) -> Data {
        let reason = reason.map { #","reason":"\#($0)""# } ?? ""
        return Data(#"{"error":{"code":"\#(code)","message":"Said by the server."\#(reason)}}"#.utf8)
    }

    @Test("An outing goes with the Watch's own key and exactly the bytes it was kept as")
    func sends() async throws {
        let watch = ActionFixture()
        watch.wire.answer = .reply(200, try receipt())
        #expect(Ending(await watch.actions.sendOuting(body)) == .taken(submissionID))
        let request = try #require(watch.wire.requests.last)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://a.invalid/api/activities/health")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "irw1_fixture-watch-key")
        #expect(request.value(forHTTPHeaderField: HealthActivitySubmission.recordedHereHeader) == "0", "it was read in Health")
        #expect(request.httpBody == body)
    }

    @Test("Each answer to an outing is what becomes of it", arguments: [
        (409, "health_activity_conflict", nil, Ending.alreadyHeld), (429, "too_many_requests", nil, .busy),
        (400, "health_activity_invalid", "distance_too_fast", .rejected), (400, "invalid_request", nil, .rejected),
        // The server's clock is behind this Watch's. In a while it will not be.
        (400, "health_activity_invalid", "occurred_in_the_future", .wait(.serverBusy)),
        (404, "not_found", nil, .wait(.serverBusy)), (500, "internal", nil, .wait(.serverBusy)),
        (503, "unavailable", nil, .wait(.serverBusy)), (403, "forbidden", nil, .wait(.notAllowed)),
        (401, "unauthorized", nil, .wait(.needsKey))
    ] as [(Int, String, String?, Ending)])
    private func answers(status: Int, code: String, reason: String?, expected: Ending) async {
        let watch = ActionFixture()
        watch.wire.answer = .reply(status, refusal(code, reason: reason))
        #expect(Ending(await watch.actions.sendOuting(body)) == expected)
        await watch.finishAsking()
        // The iPhone is asked once, and only for a key the server does not know.
        #expect(watch.asked.map(\.reason) == (status == 401 ? [.refused] : []))
        #expect(watch.wire.requests.count == 1)
    }

    @Test("Without an answer an outing waits: for signal when there is none, or for the server")
    func noAnswer() async throws {
        for (answer, expected) in [
            (FakeWire.Answer.fails(.notConnectedToInternet), WatchOutingWait.noSignal), (.fails(.dataNotAllowed), .noSignal),
            (.fails(.cannotConnectToHost), .serverBusy), (.fails(.timedOut), .serverBusy), (.fails(.networkConnectionLost), .serverBusy),
            (.cancelled, .serverBusy), (.reply(200, Data("<html>".utf8)), .serverBusy)
        ] {
            let watch = ActionFixture()
            watch.wire.answer = answer
            #expect(Ending(await watch.actions.sendOuting(body)) == .wait(expected), "\(answer)")
            #expect(Ending(await watch.actions.completeVisit(7, body: body)) == .wait(expected), "\(answer)")
        }
    }

    @Test("Without a key nothing is sent, and the iPhone is asked for one")
    func noKey() async {
        let watch = ActionFixture(holdsKey: false)
        #expect(Ending(await watch.actions.sendOuting(body)) == .wait(.needsKey))
        await watch.finishAsking()
        #expect(watch.asked.map(\.reason) == [.none])
        #expect(watch.wire.requests.isEmpty)
    }

    @Test("When the iPhone can get no key, an outing waits for as long as that lasts, and nobody is asked for one")
    func noKeyToBeHad() async throws {
        let watch = ActionFixture()
        watch.take(revision: 101, key: nil, changes: .unavailable)
        #expect(Ending(await watch.actions.sendOuting(body)) == .wait(.notPossible))
        #expect(Ending(await watch.actions.completeVisit(7, body: body)) == .wait(.notPossible))
        await watch.finishAsking()
        #expect(watch.asked.isEmpty && watch.wire.requests.isEmpty)
        // A full setup code on the iPhone brings one, and the outing goes at once.
        watch.take(revision: 102)
        watch.wire.answer = .reply(200, try receipt())
        guard case .taken = Ending(await watch.actions.sendOuting(body)) else { Issue.record("It still waits."); return }
    }

    @Test("Another account's answer is not this one's")
    func accountChange() async throws {
        let watch = ActionFixture()
        watch.wire.answer = .reply(200, try receipt())
        watch.wire.whileOut = { watch.connect("b") }
        #expect(Ending(await watch.actions.sendOuting(body)) == .wait(.serverBusy))
    }

    // MARK: - The visitor

    @Test("The visits are read with the read key, and only a good answer counts")
    func visits() async throws {
        let watch = ActionFixture()
        let visitor = OutingBench.roadwarden()
        let payload = RandomEventsPayload(enabled: true, active: visitor, completed: [])
        watch.wire.answer = .reply(200, try APIJSONCoding.encode(payload))
        #expect(await watch.actions.visits()?.active?.id == visitor.id)
        let request = try #require(watch.wire.requests.last)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "https://a.invalid/api/events")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "a-read")

        // The account changed while it was out: he visited somebody else.
        watch.wire.whileOut = { watch.connect("b") }
        #expect(await watch.actions.visits() == nil)
        for answer in [FakeWire.Answer.reply(503, Data()), .reply(200, Data()), .fails(.timedOut)] {
            watch.wire.answer = answer
            #expect(await watch.actions.visits() == nil)
        }
        #expect(watch.asked.isEmpty)
    }

    @Test("He is settled with the Watch's own key and the bytes first written for him")
    func completesVisit() async throws {
        let watch = ActionFixture()
        watch.wire.answer = .reply(200, try APIJSONCoding.encode(
            RandomEventCompletionReceipt(eventID: 7, duplicate: true, rewardWorkoutID: "event-7")))
        #expect(Ending(await watch.actions.completeVisit(7, body: body)) == .taken("7"))
        let request = try #require(watch.wire.requests.last)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://a.invalid/api/events/7/complete")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "irw1_fixture-watch-key")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.httpBody == body)
        // Another visitor's receipt settles nothing about this one.
        #expect(Ending(await watch.actions.completeVisit(8, body: body)) == .wait(.serverBusy))
    }

    @Test("Each refusal for the visitor either ends the matter or waits", arguments: [
        (400, Ending.rejected), (404, .rejected), (409, .rejected), (429, .busy), (500, .wait(.serverBusy)),
        (403, .wait(.notAllowed)), (401, .wait(.needsKey))
    ])
    private func visitAnswers(status: Int, expected: Ending) async {
        let watch = ActionFixture()
        watch.wire.answer = .reply(status, refusal("some_code"))
        #expect(Ending(await watch.actions.completeVisit(7, body: body)) == expected)
        await watch.finishAsking()
        #expect(watch.asked.map(\.reason) == (status == 401 ? [.refused] : []))
    }
}
