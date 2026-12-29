import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Watch outings: sending", .serialized)
struct WatchOutingSendingTests {
    private let bench = OutingBench()
    private var store: WatchOutingStore { bench.store }
    private var reasons: [WatchOutingWait?] { store.rows.map(\.reason) }

    /// Three outings on three different hours, handed over newest first.
    private func three() -> [RecordedCardioWorkout] {
        (0..<3).map { OutingBench.outing(endedAt: OutingBench.noon.addingTimeInterval(Double(-$0) * 3_600)) }
    }

    @Test("An answer that settles it removes the outing: 200, 409 and 400")
    func settledAnswers() async throws {
        await bench.startLooking()
        bench.server.answers = [StandInServer.answer(), { _ in .alreadyHeld }, { _ in .rejected }]
        let found = three()
        try await bench.hand(found[0], found[1], found[2])
        try await bench.until { store.rows.isEmpty }
        #expect(bench.server.bodies.count == 3)
        #expect(try bench.saved().kept.isEmpty)
        #expect(bench.news.map(\.newest?.activityID) == ["activity-" + found[2].id])
    }

    @Test("No signal, or no key: it stops there, keeps every outing and tries at the next round",
          arguments: [WatchOutingWait.noSignal, .needsKey, .notPossible])
    func stopsAndTriesAgain(_ wait: WatchOutingWait) async throws {
        await bench.startLooking()
        bench.server.answers = [{ _ in .wait(wait) }]
        let found = three()
        try await bench.hand(found[0], found[1], found[2])
        #expect(reasons == [wait, wait, wait] && bench.server.bodies.count == 1)
        await store.refresh()
        #expect(store.rows.isEmpty && bench.server.bodies.count == 4)
    }

    @Test("Refused by the server: no more until the next day, a restart included")
    func refused() async throws {
        await bench.startLooking()
        bench.server.answers = [{ _ in .wait(.notAllowed) }]
        try await bench.hand(OutingBench.outing())
        #expect(reasons == [.notAllowed])
        bench.now = OutingBench.startOfDay.addingTimeInterval(86_399)
        bench.restart()
        await store.setActive(true)
        #expect(bench.server.bodies.count == 1 && reasons == [.notAllowed])
        bench.now += 1
        await store.refresh()
        #expect(bench.server.bodies.count == 2 && store.rows.isEmpty)
    }

    @Test("Too many requests: a minute's wait")
    func busy() async throws {
        await bench.startLooking()
        bench.server.answers = [{ _ in .busy }]
        let found = three()
        try await bench.hand(found[0], found[1], found[2])
        #expect(reasons == [.serverBusy, .serverBusy, .serverBusy])
        bench.now += 59
        await store.refresh()
        #expect(bench.server.bodies.count == 1)
        bench.now += 1
        await store.refresh()
        #expect(bench.server.bodies.count == 4 && store.rows.isEmpty)
    }

    @Test("A clock put back ends a wait, rather than making it longer")
    func clockPutBack() async throws {
        await bench.startLooking()
        bench.server.answers = [{ _ in .busy }]
        try await bench.hand(OutingBench.outing(endedAt: OutingBench.startOfDay.addingTimeInterval(60)))
        bench.now -= 3_600
        await store.refresh()
        #expect(bench.server.bodies.count == 2 && store.rows.isEmpty)
    }

    @Test("One outing the server fails on holds back no other, and three failures end the round")
    func serverFailures() async throws {
        await bench.startLooking()
        let down: (HealthActivitySubmission) -> WatchOutingSendResult = { _ in .wait(.serverBusy) }
        bench.server.answers = [down]
        let found = three()
        try await bench.hand(found[0], found[1], found[2])
        #expect(store.rows.map(\.id) == [found[2].id] && reasons == [.serverBusy])
        #expect(bench.server.bodies.count == 3)

        // The minute that the failure costs.
        bench.now += 60
        bench.server.answers = Array(repeating: down, count: 3)
        let more = (3..<7).map { OutingBench.outing(endedAt: OutingBench.noon.addingTimeInterval(Double(-$0) * 3_600)) }
        try await bench.hand(more[0], more[1], more[2], more[3])
        #expect(bench.server.bodies.count == 6)
        #expect(reasons == Array(repeating: .serverBusy, count: 5))
    }

    @Test("After a round the server fails in, outings are held for 1, 2, 4, 8, then 15 minutes, whatever is opened")
    func heldLongerEachTime() async throws {
        await bench.startLooking()
        bench.server.answers = Array(repeating: { _ in .wait(.serverBusy) }, count: 6)
        try await bench.hand(OutingBench.outing())
        for (round, minutes) in [1.0, 2, 4, 8, 15, 15].enumerated() {
            #expect(bench.server.bodies.count == round + 1)
            bench.now += minutes * 60 - 1
            await store.refresh()
            await store.setActive(false)
            await store.setActive(true)
            #expect(bench.server.bodies.count == round + 1 && reasons == [.serverBusy], "Held for \(minutes) minutes")
            bench.now += 1
            await store.refresh()
        }
        #expect(bench.server.bodies.count == 7 && store.rows.isEmpty)
    }

    @Test("One found while outings are held waits with them, and says why")
    func foundWhileHeld() async throws {
        await bench.startLooking()
        bench.server.answers = [{ _ in .wait(.serverBusy) }]
        try await bench.hand(OutingBench.outing())
        try await bench.hand(OutingBench.outing(.walking, metres: 4_000))
        #expect(bench.server.bodies.count == 1 && reasons == [.serverBusy, .serverBusy])
        bench.now += 60
        await store.refresh()
        #expect(bench.server.bodies.count == 3 && store.rows.isEmpty)
    }

    @Test("The first answer that settles an outing makes the next wait a minute again",
          arguments: [nil, WatchOutingSendResult.alreadyHeld, .rejected])
    func anAnswerEndsTheHold(_ answer: WatchOutingSendResult?) async throws {
        await bench.startLooking()
        let down: (HealthActivitySubmission) -> WatchOutingSendResult = { _ in .wait(.serverBusy) }
        bench.server.answers = [down, down, { answer ?? StandInServer.answer()($0) }, down]
        try await bench.hand(OutingBench.outing())
        for minutes in [1.0, 2] {
            bench.now += minutes * 60
            await store.refresh()
        }
        #expect(bench.server.bodies.count == 3 && store.rows.isEmpty)
        try await bench.hand(OutingBench.outing())
        #expect(bench.server.bodies.count == 4 && reasons == [.serverBusy])
        bench.now += 60
        await store.refresh()
        #expect(bench.server.bodies.count == 5 && store.rows.isEmpty)
    }

    @Test("A clock put back before the hold began ends it, and the next wait is a minute again")
    func clockPutBackWhileHeld() async throws {
        await bench.startLooking()
        bench.server.answers = Array(repeating: { _ in .wait(.serverBusy) }, count: 3)
        try await bench.hand(OutingBench.outing(endedAt: OutingBench.startOfDay.addingTimeInterval(60)))
        bench.now += 60
        await store.refresh()
        bench.now -= 3_600
        await store.refresh()
        #expect(bench.server.bodies.count == 3 && reasons == [.serverBusy])
        bench.now += 60
        await store.refresh()
        #expect(bench.server.bodies.count == 4 && store.rows.isEmpty)
    }

    @Test("Oldest first, and at most twenty in a round")
    func twentyAtATime() async throws {
        await bench.startLooking()
        bench.permission = nil
        let ends = (0..<25).map { OutingBench.startOfDay.addingTimeInterval(Double($0) * 60) }
        let files = WatchOutingFiles(root: bench.folder)
        for end in ends.shuffled() {
            let outing = OutingBench.outing(endedAt: end)
            guard case .submit(let submission, _) = try HealthActivityAdapter.outcome(
                for: outing, maximumHeartRate: nil, restingHeartRate: nil, version: .current, now: bench.now)
            else { Issue.record("Not an outing."); return }
            try files.save(.init(id: outing.id, activity: .running, start: outing.start, end: end, distanceMetres: 8_000,
                                 body: APIJSONCoding.encode(submission)), scope: "first")
        }
        bench.permission = .init(scope: "first", readsOutings: true, changesOff: false)
        bench.restart()
        await store.refresh()
        let sent = try bench.server.bodies.map { try APIJSONCoding.decode(HealthActivitySubmission.self, from: $0).endedAt }
        #expect(sent == Array(ends.prefix(20)))
        #expect(store.rows.count == 5)
        await store.refresh()
        #expect(store.rows.isEmpty)
    }

    @Test("A receipt for something else is not an answer")
    func anotherReceipt() async throws {
        await bench.startLooking()
        bench.server.answers = [{ submission in
            let receipt = StandInServer.receipt(submission)
            return .taken(.init(submissionID: "health-other", activityID: receipt.activityID, linkState: receipt.linkState,
                                method: receipt.method, explanation: receipt.explanation, baseXP: receipt.baseXP, duplicate: false))
        }]
        try await bench.hand(OutingBench.outing())
        #expect(reasons == [.serverBusy] && bench.news.isEmpty)
    }

    @Test("An outing the disk will not let go of is sent again, and opens its result once")
    func theDiskWillNotLetGo() async throws {
        await bench.startLooking()
        try await bench.keepOffline(OutingBench.outing())
        try bench.setFolder(writable: false)
        await store.refresh()
        #expect(store.rows.count == 1 && bench.news.count == 1)
        try bench.setFolder(writable: true)
        bench.server.answers = [StandInServer.answer(duplicate: true)]
        await store.refresh()
        #expect(store.rows.isEmpty && bench.news.count == 1)
        #expect(bench.server.bodies.count == 3 && Set(bench.server.bodies).count == 1)
    }

    @Test("Two calls at once send an outing once")
    func twoAtOnce() async throws {
        await bench.startLooking()
        try await bench.keepOffline(OutingBench.outing())
        async let first: Void = store.refresh()
        async let second: Void = store.refresh()
        _ = await (first, second)
        await bench.quiet()
        #expect(store.rows.isEmpty && bench.server.bodies.count == 2)
    }

    /// The gap is between the end of a round and whoever waited for it going on.
    @Test("Asked to send in the moment a round ends, it goes round again")
    func askedAsARoundEnds() async throws {
        await bench.startLooking()
        try await bench.keepOffline(OutingBench.outing())
        await bench.quiet()
        bench.server.answers = [{ _ in .wait(.noSignal) }]
        bench.server.duringSend = { [server = bench.server, store] in
            server.duringSend = nil
            Task { await store.refresh() }
        }
        await store.refresh()
        try await bench.until { store.rows.isEmpty }
        #expect(bench.server.bodies.count == 3)
    }

    @Test("Closing Ironroad mid-send does not lose the answer")
    func closedMidSend() async throws {
        await bench.startLooking()
        try await bench.keepOffline(OutingBench.outing())
        let round = Task { await store.refresh() }
        bench.server.duringSend = { round.cancel() }
        await round.value
        #expect(store.rows.isEmpty && bench.news.count == 1)
    }

    @Test("Several new ones open one result, the newest; a repeat and a question open none")
    func news() async throws {
        await bench.startLooking()
        // Oldest first: two new ones, then a repeat.
        bench.server.answers = [StandInServer.answer(), StandInServer.answer(.linked), StandInServer.answer(duplicate: true)]
        let found = three()
        try await bench.hand(found[0], found[1], found[2])
        #expect(bench.news.map(\.newest?.activityID) == ["activity-" + found[1].id])
        #expect(bench.news.map(\.settledVisitor) == [false])

        bench.server.answers = [StandInServer.answer(.pending)]
        try await bench.hand(OutingBench.outing())
        #expect(store.rows.isEmpty && bench.news.count == 1)
    }

    // MARK: The visitor

    @Test("An outing that answers the visitor settles him in the same round")
    func settlesTheVisitor() async throws {
        await bench.startLooking()
        bench.server.visit = .init(enabled: true, active: OutingBench.roadwarden(), completed: [])
        let run = OutingBench.outing()
        try await bench.hand(run)
        let proof = try #require(bench.server.proofs.first)
        #expect(bench.server.proofs.count == 1 && proof.eventID == 7)
        let request = try APIJSONCoding.decode(RandomEventCompletionRequest.self, from: proof.body)
        #expect(request.awardID == "derived-" + run.id && request.satisfied)
        #expect(request.startedAt == run.start && request.endedAt == run.end)
        #expect(bench.news.map(\.settledVisitor) == [false, true])
        #expect(try bench.saved().visitor == .init())
    }

    @Test("An outing's result does not wait for the visitor, who may take a minute to answer")
    func resultBeforeTheVisitor() async throws {
        await bench.startLooking()
        bench.server.visit = .init(enabled: true, active: OutingBench.roadwarden(), completed: [])
        bench.server.holdsVisits = true
        let run = OutingBench.outing()
        try await bench.hand(run)
        try await bench.until { bench.server.timesAskedForVisits == 1 }
        #expect(bench.news.map(\.newest?.activityID) == ["activity-" + run.id])
        #expect(bench.server.proofs.isEmpty)
        bench.server.holdsVisits = false
        try await bench.until { bench.server.proofs.count == 1 && store.rows.isEmpty }
        await bench.quiet()
        #expect(bench.news.last == .init(newest: nil, settledVisitor: true) && bench.news.count == 2)
    }

    @Test("Another account while the visitor answers: only the outing's own result was told of")
    func anotherAccountDuringTheVisit() async throws {
        await bench.startLooking()
        bench.server.visit = .init(enabled: true, active: OutingBench.roadwarden(), completed: [])
        bench.server.holdsVisits = true
        try await bench.hand(OutingBench.outing())
        try await bench.until { bench.server.timesAskedForVisits == 1 }
        bench.permission = .init(scope: "second", readsOutings: true, changesOff: false)
        bench.server.holdsVisits = false
        await store.refresh()
        // The round that follows is the other account's, which has not asked for Health.
        try await bench.until { !bench.health.isListening }
        await bench.quiet()
        #expect(bench.server.proofs.isEmpty && bench.news.map(\.settledVisitor) == [false])
    }

    @Test("An outing the server had already taken still settles the visitor when it is sent again")
    func aRepeatSettlesTheVisitor() async throws {
        await bench.startLooking()
        try await bench.keepOffline(OutingBench.outing())
        bench.server.answers = [StandInServer.answer(duplicate: true)]
        bench.server.visit = .init(enabled: true, active: OutingBench.roadwarden(), completed: [])
        await store.refresh()
        #expect(bench.server.proofs.map(\.eventID) == [7])
        #expect(bench.news == [.init(newest: nil, settledVisitor: true)])
    }

    @Test("Stopping after the visitor's facts are written and before the outing goes settles both")
    func stoppedBetweenTheTwo() async throws {
        await bench.startLooking()
        try await bench.keepOffline(OutingBench.outing())
        let kept = try #require(try bench.saved().kept.first)
        let submission = try APIJSONCoding.decode(HealthActivitySubmission.self, from: kept.body)
        var notes = WatchVisitorNotes()
        let isHis = notes.note(kept, StandInServer.receipt(submission), now: bench.now)
        #expect(isHis)
        try WatchOutingFiles(root: bench.folder).save(notes, scope: "first")
        bench.restart()
        bench.server.answers = [StandInServer.answer(duplicate: true)]
        bench.server.visit = .init(enabled: true, active: OutingBench.roadwarden(), completed: [])
        await store.setActive(true)
        #expect(bench.server.proofs.map(\.eventID) == [7])
        #expect(try bench.saved().kept.isEmpty && bench.saved().visitor == .init())
    }

    @Test("Signal lost before the visitor's answer: the same bytes go again after a restart, and the outing is done")
    func signalLostBeforeTheProof() async throws {
        await bench.startLooking()
        bench.server.visit = .init(enabled: true, active: OutingBench.roadwarden(), completed: [])
        bench.server.proofAnswers = [.wait(.noSignal)]
        try await bench.hand(OutingBench.outing())
        #expect(store.rows.isEmpty && bench.news.map(\.settledVisitor) == [false])
        bench.server.visit = nil
        bench.restart()
        await store.setActive(true)
        #expect(bench.server.bodies.count == 1)
        #expect(bench.server.proofs.count == 2 && bench.server.proofs[0].body == bench.server.proofs[1].body)
        #expect(bench.news.last == .init(newest: nil, settledVisitor: true))
        #expect(try bench.saved().visitor == .init())
    }

    @Test("Signal lost before the list of visits: the outing's facts wait for it")
    func signalLostBeforeTheVisits() async throws {
        await bench.startLooking()
        let run = OutingBench.outing()
        try await bench.hand(run)
        #expect(store.rows.isEmpty && bench.server.proofs.isEmpty)
        let facts = try #require(try bench.saved().visitor.facts.first)
        #expect(facts == .init(id: run.id, activity: .running, start: run.start, end: run.end, distanceMetres: 8_000,
                               awardID: "derived-" + run.id, isPending: false))
        bench.server.visit = .init(enabled: true, active: OutingBench.roadwarden(), completed: [])
        bench.restart()
        await store.setActive(true)
        #expect(bench.server.proofs.count == 1)
    }

    @Test("A visit left unfinished counts if the outing ended before he went, and no other visit does")
    func whichVisitsCount() async throws {
        await bench.startLooking()
        let run = OutingBench.outing()
        let day = OutingBench.noon.addingTimeInterval(-86_400)
        bench.server.visit = .init(
            enabled: true, active: OutingBench.roadwarden(id: 1, arrivedAt: run.start.addingTimeInterval(1)), completed: [],
            departed: [OutingBench.roadwarden(id: 2, arrivedAt: day, departsAt: run.end.addingTimeInterval(1)),
                       OutingBench.roadwarden(id: 3, arrivedAt: day, departsAt: run.end),
                       OutingBench.roadwarden(id: 4, metres: 9_000, arrivedAt: day)])
        try await bench.hand(run)
        #expect(bench.server.proofs.map(\.eventID) == [2])
        // Looked at once: nothing is left to ask about.
        await store.refresh()
        #expect(bench.server.timesAskedForVisits == 1)
    }

    @Test("A refused answer goes no more; a busy server is left alone for a minute")
    func refusedProof() async throws {
        await bench.startLooking()
        bench.server.visit = .init(enabled: true, active: OutingBench.roadwarden(), completed: [])
        bench.server.proofAnswers = [.busy, .refused]
        try await bench.hand(OutingBench.outing())
        await store.refresh()
        #expect(bench.server.proofs.count == 1)
        bench.now += 60
        await store.refresh()
        await store.refresh()
        #expect(bench.server.proofs.count == 2)
        #expect(try bench.saved().visitor == .init())
    }

    @Test("One account's failing server holds nothing back for another, also when the Watch moves mid-round", arguments: [false, true])
    func holdIsOneAccounts(movesMidRound: Bool) async throws {
        let second = WatchOutingPermission(scope: "second", readsOutings: true, changesOff: false)
        await bench.startLooking()
        bench.server.answers = [{ _ in .wait(.serverBusy) }]
        if movesMidRound {
            bench.server.duringSend = { [bench] in if bench.server.bodies.count == 2 { bench.permission = second } }
            bench.health.hand([OutingBench.outing(.walking, metres: 4_000), OutingBench.outing()], anchor: "both")
            try await bench.until { self.bench.server.bodies.count == 2 }
            await bench.quiet()
        } else {
            try await bench.hand(OutingBench.outing())
            bench.permission = second
            await store.refresh()
        }
        let sent = bench.server.bodies.count
        await store.lookInHealth()
        bench.health.hand([OutingBench.outing()], anchor: "second's")
        try await bench.until { try self.bench.saved("second").progress.anchor == Data("second's".utf8) }
        await bench.quiet()
        #expect(bench.server.bodies.count == sent + 1 && store.rows.isEmpty)
    }

    @Test("An outing under \"Same activity?\" waits for the answer before it is the visitor's")
    func pendingOuting() async throws {
        await bench.startLooking()
        bench.server.visit = .init(enabled: true, active: OutingBench.roadwarden(), completed: [])
        bench.server.answers = [StandInServer.answer(.pending)]
        let run = OutingBench.outing()
        try await bench.hand(run)
        bench.restart()
        await store.setActive(true)
        #expect(store.rows.isEmpty && bench.server.proofs.isEmpty && bench.server.timesAskedForVisits == 0)
        await store.questionAnswered(recordID: "health-other")
        #expect(bench.server.proofs.isEmpty)
        await store.questionAnswered(recordID: "health-" + run.id)
        #expect(bench.server.proofs.map(\.eventID) == [7])
    }

    /// The visitor is on the road, and `run` has been sent and waits under
    /// "Same activity?".
    private func askSameActivity(_ run: RecordedCardioWorkout) async throws {
        await bench.startLooking()
        bench.server.visit = .init(enabled: true, active: OutingBench.roadwarden(), completed: [])
        bench.server.answers = [StandInServer.answer(.pending)]
        try await bench.hand(run)
        #expect(bench.server.bodies.count == 1 && bench.server.answers.isEmpty)
    }

    @Test("\"Same activity?\" answered on the iPhone: the same bytes are sent an hour later, and the outing is the visitor's",
          arguments: [true, false])
    func answeredElsewhere(isRepeat: Bool) async throws {
        let run = OutingBench.outing()
        try await askSameActivity(run)
        bench.now += 3_599
        await store.refresh()
        #expect(bench.server.bodies.count == 1 && bench.server.proofs.isEmpty)
        bench.now += 1
        bench.server.answers = [StandInServer.answer(.linked, duplicate: isRepeat)]
        await store.refresh()
        #expect(bench.server.bodies.count == 2 && Set(bench.server.bodies).count == 1)
        #expect(bench.server.proofs.map(\.eventID) == [7])
        // Only an outing paid for the first time opens its result.
        #expect(bench.news.compactMap(\.newest?.activityID) == (isRepeat ? [] : ["activity-" + run.id]))
        #expect(bench.news.map(\.settledVisitor) == (isRepeat ? [true] : [false, true]))
        #expect(try store.rows.isEmpty && bench.saved().visitor == .init())
    }

    @Test("A question filed under the iPhone's record: its answer here names another outing, and the hour still brings it")
    func answeredUnderAnotherRecord() async throws {
        try await askSameActivity(OutingBench.outing())
        await store.questionAnswered(recordID: "health-the-iphones-own")
        #expect(bench.server.bodies.count == 1 && bench.server.proofs.isEmpty)
        bench.now += 3_600
        bench.server.answers = [StandInServer.answer(.founding, duplicate: true)]
        await store.refresh()
        #expect(bench.server.proofs.map(\.eventID) == [7])
    }

    @Test("A question still waiting is asked about once an hour, a restart included, and shows nothing")
    func stillPending() async throws {
        try await askSameActivity(OutingBench.outing())
        for hour in 1...3 {
            bench.now += 3_600
            bench.server.answers = [StandInServer.answer(.pending, duplicate: true)]
            await store.refresh()
            #expect(bench.server.bodies.count == hour + 1)
            await store.refresh()
            bench.now += 3_599
            bench.restart()
            await store.setActive(true)
            #expect(bench.server.bodies.count == hour + 1)
            bench.now -= 3_599
        }
        #expect(try bench.saved().visitor.facts.map(\.isPending) == [true])
        #expect(store.rows.isEmpty && bench.news.isEmpty && bench.server.proofs.isEmpty)
    }

    @Test("Several questions take turns, one each hour, so that they cannot use up the day; a new outing still goes")
    func questionsTakeTurns() async throws {
        await bench.startLooking()
        bench.server.answers = Array(repeating: StandInServer.answer(.pending), count: 3)
        let hour: TimeInterval = 3_600
        try await bench.hand(OutingBench.outing(endedAt: bench.now - 2 * hour), OutingBench.outing(endedAt: bench.now - hour),
                             OutingBench.outing(endedAt: bench.now))
        let first = bench.server.bodies
        #expect(first.count == 3)
        for asked in 1...4 {
            bench.now += hour
            bench.server.answers = [StandInServer.answer(.pending, duplicate: true)]
            await store.refresh()
            await store.refresh()
            #expect(bench.server.bodies.count == 3 + asked)
        }
        #expect(Array(bench.server.bodies.suffix(4)) == first + first.prefix(1))
        try await bench.hand(OutingBench.outing(.walking, endedAt: bench.now, metres: 4_000))
        #expect(bench.server.bodies.count == 8 && store.rows.isEmpty)
    }

    @Test("A question the server refuses to hear about again, or pays no endurance for, is dropped",
          arguments: [nil, WatchOutingSendResult.alreadyHeld, .rejected])
    func questionDropped(_ answer: WatchOutingSendResult?) async throws {
        try await askSameActivity(OutingBench.outing())
        bench.now += 3_600
        bench.server.answers = [{ submission in
            answer ?? .taken(.init(submissionID: submission.submissionID, activityID: "a", linkState: .linked,
                                   method: submission.method, explanation: "", baseXP: [], duplicate: true))
        }]
        await store.refresh()
        #expect(bench.server.bodies.count == 2)
        #expect(try bench.saved().visitor == .init())
        bench.now += 3_600
        await store.refresh()
        #expect(bench.server.bodies.count == 2 && bench.news.isEmpty && bench.server.timesAskedForVisits == 0)
    }

    @Test("A question that gets no answer waits: for the next round without signal, for the next hour if the server fails")
    func questionNotAnswered() async throws {
        try await askSameActivity(OutingBench.outing())
        bench.now += 3_600
        bench.server.answers = [{ _ in .wait(.noSignal) }, { _ in .wait(.serverBusy) }]
        await store.refresh()
        #expect(bench.server.bodies.count == 2)
        await store.refresh()
        #expect(bench.server.bodies.count == 3 && store.rows.isEmpty)
        bench.now += 3_599
        await store.refresh()
        #expect(bench.server.bodies.count == 3 && bench.server.proofs.isEmpty)
        bench.now += 1
        await store.refresh()
        #expect(bench.server.bodies.count == 4 && bench.server.proofs.map(\.eventID) == [7])
    }

    @Test("An answer given here while the question is on its way to the server is not undone")
    func answeredHereMeanwhile() async throws {
        await bench.startLooking()
        try await bench.keepOffline(OutingBench.outing())
        let kept = try #require(try bench.saved().kept.first)
        let submission = try APIJSONCoding.decode(HealthActivitySubmission.self, from: kept.body)
        let waiting = StandInServer.receipt(submission, state: .pending)
        var notes = WatchVisitorNotes()
        _ = notes.note(kept, waiting, now: bench.now)
        let isReleased = notes.release(recordID: "health-" + kept.id)
        _ = notes.note(kept, waiting, now: bench.now.addingTimeInterval(3_600))
        #expect(isReleased && notes.facts.map(\.isPending) == [false])
    }

    @Test("Facts saved before their bytes were kept with them still open, and wait for the answer given here")
    func factsWithoutTheirBytes() async throws {
        await bench.startLooking()
        let run = OutingBench.outing()
        let folder = try #require(try FileManager.default.contentsOfDirectory(at: bench.folder, includingPropertiesForKeys: nil).first)
        try Data("""
        {"facts": [{"id": "\(run.id)", "activity": "running", "start": \(run.start.timeIntervalSinceReferenceDate),
                    "end": \(run.end.timeIntervalSinceReferenceDate), "distanceMetres": 8000,
                    "awardID": "derived-\(run.id)", "isPending": true}], "proofs": []}
        """.utf8).write(to: folder.appendingPathComponent("visitor.json"))
        bench.server.visit = .init(enabled: true, active: OutingBench.roadwarden(), completed: [])
        bench.restart()
        await store.setActive(true)
        #expect(try bench.saved().visitor.facts.map(\.id) == [run.id])
        #expect(bench.server.bodies.isEmpty && bench.server.proofs.isEmpty)
        await store.questionAnswered(recordID: "health-" + run.id)
        #expect(bench.server.proofs.map(\.eventID) == [7])
    }

    @Test("The visitor's answer is sent while the server fails on outings, and while they are held")
    func visitorWhileOutingsFail() async throws {
        await bench.startLooking()
        try await bench.hand(OutingBench.outing())
        bench.server.visit = .init(enabled: true, active: OutingBench.roadwarden(), completed: [])
        bench.server.answers = Array(repeating: { _ in .wait(.serverBusy) }, count: 3)
        bench.server.proofAnswers = [.wait(.serverBusy)]
        let found = three()
        try await bench.hand(found[0], found[1], found[2])
        #expect(bench.server.bodies.count == 4 && bench.server.proofs.count == 1)
        await store.refresh()
        #expect(bench.server.bodies.count == 4 && bench.server.proofs.count == 2)
        #expect(reasons == [.serverBusy, .serverBusy, .serverBusy] && bench.news.last?.settledVisitor == true)
    }

    @Test("The visitor's answer waits when an outing finds no signal, no key, a refusal or too many requests",
          arguments: [WatchOutingSendResult.wait(.noSignal), .wait(.needsKey), .wait(.notAllowed), .busy])
    func visitorWaitsToo(_ answer: WatchOutingSendResult) async throws {
        await bench.startLooking()
        try await bench.hand(OutingBench.outing())
        bench.server.visit = .init(enabled: true, active: OutingBench.roadwarden(), completed: [])
        bench.server.answers = [{ _ in answer }]
        try await bench.hand(OutingBench.outing())
        #expect(bench.server.bodies.count == 2 && bench.server.proofs.isEmpty)
    }

    @Test("An outing that paid no endurance is not the visitor's")
    func paidNothing() async throws {
        await bench.startLooking()
        bench.server.answers = [{ submission in
            .taken(.init(submissionID: submission.submissionID, activityID: "a", linkState: .linked, method: submission.method,
                         explanation: "", baseXP: [], duplicate: false))
        }]
        try await bench.hand(OutingBench.outing())
        #expect(try store.rows.isEmpty && bench.saved().visitor == .init())
    }
}
