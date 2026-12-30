import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// A finished workout leaves this device once, whatever happens on the way:
/// no signal, a lost answer, an app that closed half-way, another player.
@Suite("Saving a workout")
@MainActor
struct SaveWorkoutTests {
    nonisolated private static let six = Date(timeIntervalSince1970: 1_798_394_400)

    /// What the server says to each workout sent, and everything it was sent.
    private final class Server: @unchecked Sendable {
        enum Answer { case scored, pending, needsWeight, noResult, status(Int), refused(String), there, lost, noSignal }
        private let lock = NSLock()
        private var _answer = Answer.scored, _sent: [(key: String, body: Data)] = [], _isHeld = false
        private var _figures: (@Sendable () async throws -> TrainFiguresPayload)?, _asked: [URL] = [], _answers: [String: Answer] = [:], _held: String?

        var answer: Answer { get { lock.withLock { _answer } } set { lock.withLock { _answer = newValue } } }
        var figures: (@Sendable () async throws -> TrainFiguresPayload)? {
            get { lock.withLock { _figures } } set { lock.withLock { _figures = newValue } }
        }
        /// What it says to one workout, whatever it says to the others.
        var answers: [String: Answer] { get { lock.withLock { _answers } } set { lock.withLock { _answers = newValue } } }
        /// An answer waits until it is let go.
        var isHeld: Bool { get { lock.withLock { _isHeld } } set { lock.withLock { _isHeld = newValue } } }
        /// The same of one workout alone.
        var held: String? { get { lock.withLock { _held } } set { lock.withLock { _held = newValue } } }
        var sent: [(key: String, body: Data)] { lock.withLock { _sent } }
        var asked: [URL] { lock.withLock { _asked } }
        func workouts() throws -> [LoggedWorkoutSubmission] { try sent.map { try APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: $0.body) } }

        func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
            let url = request.url!
            func reply(_ status: Int, _ body: Data = Data()) -> (Data, URLResponse) {
                (body, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            if url.path == "/train/figures" {
                lock.withLock { _asked.append(url) }
                guard let figures else { throw URLError(.notConnectedToInternet) }
                return try await reply(200, APIJSONCoding.encode(figures()))
            }
            guard url.path == "/train/workouts" else { return reply(200, try APIJSONCoding.encode(SaveWorkoutTests.start)) }
            let body = request.httpBody ?? Data()
            if case .noSignal = answer { throw URLError(.notConnectedToInternet) }
            lock.withLock { _sent.append((request.value(forHTTPHeaderField: "Authorization") ?? "", body)) }
            let sent = try APIJSONCoding.decode(LoggedWorkoutSubmission.self, from: body)
            while isHeld || held == sent.id { try await Task.sleep(for: .milliseconds(5)) }
            let id = LoggedWorkouts.workoutID(for: sent.id)
            func receipt(_ state: LoggedWorkoutReceipt.State, _ result: String?, needsWeight: Bool? = nil) throws -> (Data, URLResponse) {
                try reply(200, APIJSONCoding.encode(LoggedWorkoutReceipt(schemaVersion: 1, workoutID: id, state: state, duplicate: false, resultID: result,
                                                                         needsWeight: needsWeight)))
            }
            switch answers[sent.id] ?? answer {
            case .there where sent.keepBoth: return try receipt(.scored, "result")
            case .scored: return try receipt(.scored, "result")
            case .noResult: return try receipt(.scored, nil)
            case .pending: return try receipt(.pending, nil)
            case .needsWeight: return try receipt(.pending, nil, needsWeight: true)
            case .status(let status): return reply(status, Data(#"{"error":{"code":"no","message":"No."}}"#.utf8))
            case .refused(let field):
                return reply(400, Data(#"{"error":{"code":"logged_workout_invalid","message":"No.","reason":"\#(field)"}}"#.utf8))
            case .there: return try reply(409, APIJSONCoding.encode(SaveWorkoutTests.there))
            case .lost, .noSignal: throw URLError(.networkConnectionLost)
            }
        }
    }

    @MainActor private final class Device {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("save-\(UUID().uuidString)", isDirectory: true)
        let defaults = UserDefaults(suiteName: "save-\(UUID().uuidString)")!
        let server = Server()
        var scope = "one", now = six
        var files: LiveWorkoutFiles { LiveWorkoutFiles(directory: folder) }

        func store(wait: Duration = .seconds(5)) -> LiveWorkoutStore {
            let server = server
            return LiveWorkoutStore(.init(
                client: {
                    SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: self.scope, appWriteKey: "key-\(self.scope)",
                                    transport: { try await server.respond($0) })
                }, scope: { self.scope }, energy: { nil }, now: { self.now }, isReady: true, canLog: true, defaults: defaults, files: files,
                figuresWait: wait))
        }

        /// The files kept for this player, by name.
        func kept(_ prefix: String) -> [URL] {
            (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
                .filter { $0.lastPathComponent.hasPrefix(prefix) }
        }
        func unsent() throws -> [UnsentWorkout] { try files.unsent(scope: scope).workouts }
    }

    nonisolated private static let there = AlreadyInLogPayload(
        error: .init(code: "already_in_log", message: "There."), workoutID: "hevy", title: "Push", startedAt: six.addingTimeInterval(60),
        endedAt: six.addingTimeInterval(3_060))

    nonisolated private static let start = TrainStartPayload(
        schemaVersion: 1, routineID: "push-a", title: "Push A",
        exercises: ["press", "fly"].map { id in
            .init(templateID: id, title: id, notes: nil, supersetID: nil, restSeconds: 90,
                  targets: Array(repeating: LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8), count: 3))
        }, figures: figures(energy: 1), lastXP: nil)

    /// A lift with a best, and one never done before, whose sum comes at the end.
    nonisolated private static func figures(energy: Double) -> TrainFiguresPayload {
        .init(player: TrainPlayerFigures(
            schemaVersion: 1, scoringVersion: 9, instant: six, bodyMassKilograms: 80, energyMultiplier: energy, trainingMultiplier: nil,
            comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: []), exercises: [("press", 100.0), ("fly", nil)].map { id, best in
                TrainExerciseFigures(
                    templateID: id, title: id, entryKind: .weighted, activity: nil, shares: [.init(skill: "chest", share: 1)],
                    rollingBest: best.map { .init(exerciseID: id, peak: $0, referenceValue: $0, lastObservation: six.addingTimeInterval(-86_400)) })
            })
    }

    /// Two sets in, 51 minutes and 40 seconds after START.
    private func lifted(_ device: Device, wait: Duration = .seconds(5)) async throws -> LiveWorkoutStore {
        let store = device.store(wait: wait)
        try await store.start(routineID: "push-a")
        store.log(.repetitions(8))
        device.now += 3_000
        store.log(.repetitions(7))
        device.now += 100
        return store
    }

    private func finished(_ device: Device) async throws -> LiveWorkoutStore {
        let store = try await lifted(device)
        await store.beginFinish()
        return store
    }

    // MARK: - Its result

    /// An inbox whose server has the result of `store`'s workout ready.
    private func paid(_ store: LiveWorkoutStore) throws -> (inbox: PhoneOutcomeInbox, result: WorkoutOutcomePayload, workoutID: String) {
        let workoutID = LoggedWorkouts.workoutID(for: LiveWorkoutStore.sentID(try #require(store.workout)))
        let result = try phoneOutcomeFixture(finalizedAt: Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 60).rounded()), workoutID: workoutID)
        let api = PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([result], unseenCount: 1), outcomes: [result.id: result])
        return (PhoneOutcomeInbox(clientProvider: { api }), result, workoutID)
    }

    @Test("A result that is here before the server has answered goes to the finish, and never to a banner")
    func theClaimComesBeforeTheRequest() async throws {
        let device = Device(), store = try await finished(device), (inbox, result, _) = try paid(store)
        device.server.isHeld = true
        let saving = Task { await FinishResult(store: store, inbox: inbox).save() }
        while device.server.sent.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        await inbox.refresh()
        #expect(inbox.claimedResult == PhoneClaimedResult(outcome: result, pours: true))
        #expect(inbox.banner == nil && inbox.presentedDetail == nil)
        device.server.isHeld = false
        await saving.value
        #expect(store.isSaved)
    }

    @Test("Keep both claims the result again, after the question gave it back")
    func keepBothClaimsAgain() async throws {
        let device = Device(), store = try await finished(device), (inbox, result, workoutID) = try paid(store)
        device.server.answer = .there
        let finish = FinishResult(store: store, inbox: inbox)
        await finish.save()
        await SavedResult(inbox: inbox, refresh: {}, isAwaited: { true }).find(try #require(store.saved), workoutID: workoutID)
        await finish.answer(saveBoth: true)
        await inbox.refresh()
        #expect(inbox.claimedResult?.outcome == result && inbox.banner == nil)
    }

    @Test("A workout that could not be written claims nothing")
    func notWrittenClaimsNothing() async throws {
        let device = Device(), store = try await finished(device), (inbox, result, _) = try paid(store)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: device.folder.path)
        for url in FileManager.default.enumerator(at: device.folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [] where url.hasDirectoryPath {
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: url.path)
        }
        await FinishResult(store: store, inbox: inbox).save()
        #expect(!store.isSaved)
        await inbox.refresh()
        #expect(inbox.claimedResult == nil && inbox.banner?.id == result.id)
    }

    @Test("Closing hands on a result that was shown, once, and one still to come arrives as any other", arguments: [true, false])
    func closing(itHadCome: Bool) async throws {
        let device = Device(), store = try await finished(device), (inbox, result, _) = try paid(store)
        let finish = FinishResult(store: store, inbox: inbox)
        await finish.save()
        if itHadCome {
            await inbox.refresh()
            await inbox.renderCanonicalForTest(result)
            inbox.finishForge(result.id, identity: inbox.presentationIdentity)
        }
        var closed: [String] = []
        for _ in 0..<2 { finish.close { closed.append($0.workoutTitle) } }
        #expect(closed == (itHadCome ? ["Bench Day"] : []))
        #expect(!store.hasPage && inbox.claimedResult == nil && inbox.pendingForgeIDs.isEmpty)
        if !itHadCome { await inbox.refresh() }
        #expect((inbox.banner?.id == result.id) == !itHadCome)
    }

    // MARK: - The finish

    @Test("The finish shows what will be paid, a first-time lift's sum and all, by the figures of that instant")
    func theTrueTotal() async throws {
        let device = Device(), store = try await lifted(device)
        let fly = try #require(store.workout).blocks[1].id
        store.change { $0.bringForward(fly) }
        store.log(.repetitions(8))
        let shown = try #require(store.workout?.shownXP), end = device.now
        device.server.figures = { Self.figures(energy: 1.1) }
        await store.beginFinish()
        let finish = try #require(store.finish), reading = try #require(finish.reading)
        #expect(finish.workout.finishedAt == end && store.workout?.finishedAt == end)
        // The sum of a lift never done before is only in once it is over.
        let expected = try #require(LiveWorkoutScorer(Self.figures(energy: 1.1))).read(finish.workout, at: end, isFinishing: true)
        #expect(reading == expected && reading.total > shown)
        let asked = try #require(device.server.asked.last), items = URLComponents(url: asked, resolvingAgainstBaseURL: false)?.queryItems
        #expect(items?.first { $0.name == "ids" }?.value == "press,fly")
        #expect(items?.first { $0.name == "at" }?.value == "2026-12-27T18:51:40.000Z")
        // It is on the disk, and a launch asks again.
        #expect(device.store().workout?.finishedAt == end)
    }

    @Test("With no answer the figures from START stand, and a finish left for an hour still ended when it ended")
    func noFigures() async throws {
        let device = Device()
        device.server.figures = { try await Task.sleep(for: .seconds(60)); return Self.figures(energy: 2) }
        let store = try await lifted(device, wait: .milliseconds(50)), end = device.now
        await store.beginFinish()
        #expect(try store.finish?.reading == LiveWorkoutScorer(Self.figures(energy: 1))?.read(#require(store.workout), at: end, isFinishing: true))
        device.now += 3_600
        await store.beginFinish()
        #expect(store.workout?.finishedAt == end)
    }

    @Test("Keep going returns to the workout exactly as it was, rest, figures and clock")
    func keepGoing() async throws {
        let device = Device(), store = try await lifted(device)
        device.now -= 40
        let before = try #require(store.workout), reading = store.reading, strip = store.strip
        #expect(before.rest != nil)
        device.server.figures = { Self.figures(energy: 1.1) }
        await store.beginFinish()
        #expect(store.finish != nil && store.hit == nil)
        store.keepGoing()
        #expect(store.workout == before && store.reading == reading && store.strip == strip && store.finish == nil)
        #expect(device.store().workout == before)
    }

    // MARK: - Save

    @Test("Saved, sent once, and gone from this device")
    func saved() async throws {
        let device = Device(), store = try await finished(device), workout = try #require(store.workout)
        let id = LoggedWorkouts.workoutID(for: workout.id.uuidString.lowercased())
        #expect(await store.save() == .scored(workoutID: id, resultID: "result"))
        #expect(try device.server.workouts() == [try #require(workout.submission(finishedAt: device.now, keepBoth: false))])
        #expect(device.server.sent.first?.key == "key-one")
        #expect(store.workout == nil && store.unsent == [] && device.kept("draft") == [] && device.kept("unsent") == [])
        // The page goes on showing what it showed until the player leaves it.
        #expect(store.finish?.workout == workout && store.finish?.reading != nil)
        store.leaveFinish()
        #expect(store.finish == nil && store.saved == nil)
        await store.sendUnsent()
        #expect(device.server.sent.count == 1)
    }

    @Test("Kept, but with its XP still to come, by itself or once the player has said what they weigh", arguments: [false, true])
    func pending(needsWeight: Bool) async throws {
        let device = Device(), store = try await finished(device), id = try #require(store.workout).id.uuidString.lowercased()
        device.server.answer = needsWeight ? .needsWeight : .pending
        let said: WorkoutOutbox.Saved = needsWeight ? .needsWeight(workoutID: "ironroad-\(id)") : .pending(workoutID: "ironroad-\(id)")
        #expect(await store.save() == said)
        #expect(device.kept("unsent") == [])
    }

    @Test("With nothing logged there is nothing to save, and one not finished is not saved")
    func nothingToSave() async throws {
        let device = Device(), store = device.store()
        try await store.start(routineID: "push-a")
        #expect(await store.save() == nil)
        await store.beginFinish()
        #expect(await store.save() == nil)
        #expect(store.workout != nil && device.server.sent.isEmpty && device.server.asked.isEmpty)
    }

    @Test("What cannot be written is not taken away")
    func couldNotWrite() async throws {
        let device = Device(), store = try await finished(device), workout = store.workout
        let folder = try #require(device.kept("draft").first).deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }
        #expect(await store.save() == nil)
        #expect(store.workout == workout && store.problem == .couldNotWrite && device.server.sent.isEmpty)
    }

    @Test("Closed between writing and removing, it is one workout and is sent once")
    func diedBetween() async throws {
        let device = Device(), store = try await finished(device), workout = try #require(store.workout)
        // As the disk is when the app dies there: the unsent file written, and the draft still beside it.
        let submission = try #require(workout.submission(finishedAt: device.now, keepBoth: false))
        try device.files.write(UnsentWorkout(id: submission.id, body: APIJSONCoding.encode(submission), title: submission.title,
                                             startedAt: submission.startedAt, endedAt: submission.endedAt, setCount: 2, previewXP: 1), scope: "one")
        #expect(device.kept("draft").count == 1 && device.kept("unsent").count == 1)
        let next = device.store()
        #expect(next.workout == nil && next.unsent.map(\.id) == [submission.id] && device.kept("draft") == [])
        await next.sendUnsent()
        await next.sendUnsent()
        #expect(try device.server.workouts() == [submission])
        #expect(next.unsent == [] && device.kept("unsent") == [])
    }

    @Test("A damaged results archive cannot lose a saved wager on relaunch", arguments: [false, true])
    func recoverWager(bothDamaged: Bool) async throws {
        let device = Device()
        defer { try? FileManager.default.removeItem(at: device.folder) }
        let key = UUID().uuidString.lowercased(), id = LoggedWorkouts.workoutID(for: key)
        let summary = WorkoutFinishSummary(workoutID: id, title: "Push", minutes: 5, sets: 1, lastXP: nil,
                                           setsBeaten: 0, skills: [], hasDistance: false, rookWagerID: "wager")
        let sent = LoggedWorkoutSubmission(schemaVersion: 1, id: key, routineID: "push-a", title: "Push", startedAt: Self.six,
                                           endedAt: Self.six + 300, keepBoth: false, exercises: [])
        var pending = try UnsentWorkout(id: key, body: APIJSONCoding.encode(sent), title: sent.title, startedAt: sent.startedAt,
                                       endedAt: sent.endedAt, setCount: 1, previewXP: nil)
        pending.matchSummary = summary
        try device.files.write(pending, scope: device.scope)
        let folder = try #require(device.kept("unsent-").first).deletingLastPathComponent()
        let original = folder.appendingPathComponent("rook-results.json")
        let recovery = folder.appendingPathComponent("rook-recovery.json")
        let damaged = Data("unreadable".utf8)
        try damaged.write(to: original)
        if bothDamaged { try damaged.write(to: recovery) }

        await device.store().sendUnsent()
        #expect(try device.unsent() == (bothDamaged ? [pending] : []))
        #expect(device.files.rookSummary(for: id, scope: "two") == nil)
        #expect(device.files.rookSummary(for: id, scope: device.scope) == summary)
        if bothDamaged {
            #expect(try Data(contentsOf: recovery) == damaged)
            try FileManager.default.removeItem(at: recovery)
        }
        await device.store().sendUnsent()
        #expect(try device.unsent().isEmpty)
        #expect(device.server.sent.map(\.body) == Array(repeating: pending.body, count: bothDamaged ? 2 : 1))
        #expect(try Data(contentsOf: original) == damaged)
        #expect(device.files.rookSummary(for: id, scope: device.scope) == summary)

        // A receipt arrives while history is still damaged. Once restored, an
        // older POST must neither erase the transfer nor duplicate the workout.
        let wager = RookWager(id: "wager", workoutID: key, routineID: "push-a", state: .won, winChance: 40,
                              yourStake: 4, rookStake: 6, expiresAt: Self.six, sets: [.init(templateID: "press", index: 0, lift: nil)],
                              receipt: .init(you: 800, rook: 700, transfer: 6, yourBefore: 4000, rookBefore: 6000,
                                             yourAfter: 10000, rookAfter: 0))
        let settled = try #require(summary.settled(with: wager))
        try device.files.rememberRook(settled, scope: device.scope)
        try JSONEncoder().encode([summary]).write(to: original)
        try device.files.rememberRook(summary, scope: device.scope)
        #expect(try JSONDecoder().decode([WorkoutFinishSummary].self, from: Data(contentsOf: original)) == [settled])
        #expect(!FileManager.default.fileExists(atPath: recovery.path))
    }

    // MARK: - A new iPhone, filled from a backup

    @Test("One not sent yet is in the backup, and both iPhones send the same bytes")
    func newPhone() async throws {
        let old = Device(), store = try await finished(old), new = Device()
        old.server.answer = .noSignal
        _ = await store.save()
        try FileManager.default.restoreBackup(of: old.folder, to: new.folder)
        // The workout alone: nothing else of TRAIN's.
        #expect(new.kept("").filter { !$0.hasDirectoryPath }.count == 1)
        let next = new.store()
        #expect(next.workout == nil && next.unsent == store.unsent)
        new.now += 86_400
        await next.sendUnsent()
        old.server.answer = .scored
        await store.sendUnsent()
        #expect(new.server.sent.map(\.body) == old.server.sent.map(\.body) && new.server.sent.count == 1)
        // Neither has it still, so the next backup of either is without it.
        for device in [old, new] { #expect(device.kept("unsent") == [] && device.kept("copy") == [] && device.store().unsent == []) }
    }

    @Test("What the player took away, or was told could not be read, does not come back from its copy", arguments: [true, false])
    func copyGoesToo(isRead: Bool) async throws {
        let device = Device(), store = try await finished(device)
        device.server.answer = .refused("exercises")
        _ = await store.save()
        #expect(device.kept("copy").count == 1)
        if isRead {
            store.removeUnsent(try #require(store.unsent.first).id)
        } else {
            try Data("{".utf8).write(to: try #require(device.kept("unsent").first))
            let next = device.store()
            next.removeUnreadable(try #require(next.unreadable.first))
        }
        let last = device.store()
        #expect(device.kept("copy") == [] && last.unsent == [] && last.unreadable == [])
    }

    // MARK: - Sent again

    @Test("No signal, a lost answer or a server that will not answer now: kept, and the same bytes go again", arguments: [
        Server.Answer.noSignal, .lost, .status(401), .status(403), .status(429), .status(503), .status(500),
    ])
    private func again(answer: Server.Answer) async throws {
        let device = Device(), store = try await finished(device)
        device.server.answer = answer
        #expect(await store.save() == .waitingForSignal)
        #expect(store.unsent.count == 1 && device.kept("draft") == [])
        let body = try #require(try device.unsent().first?.body)
        // The app is closed and opened, hours later.
        device.now += 20_000
        let next = device.store()
        device.server.answer = .scored
        await next.sendUnsent()
        #expect(next.unsent == [] && device.kept("unsent") == [])
        #expect(device.server.sent.allSatisfy { $0.body == body } && device.server.sent.last?.body == body)
    }

    /// A refusal that may be for the sets left out, which an older server does not know, is asked once more without them.
    @Test("One the server can never take is put aside with the reason, whole, and not sent again", arguments: [
        (Server.Answer.refused("sets"), "invalid", false), (.status(400), "invalid", true), (.status(413), "tooLarge", false),
        (.status(409), "conflict", true),
    ])
    private func setAside(answer: Server.Answer, reason: String, isAskedTwice: Bool) async throws {
        let device = Device(), store = try await finished(device)
        device.server.answer = answer
        #expect(await store.save() == .setAside(reason))
        let whole = try #require(device.server.sent.first?.body), plain = try #require(LoggedWorkoutSubmission.withoutLeftOut(whole))
        #expect(device.server.sent.map(\.body) == (isAskedTwice ? [whole, plain] : [whole]))
        device.server.answer = .scored
        await store.sendUnsent()
        let next = device.store()
        await next.sendUnsent()
        #expect(next.unsent.map(\.setAsideReason) == [reason] && device.server.sent.count == (isAskedTwice ? 2 : 1))
        #expect(next.unsent.first?.body == whole)
        // Only the player's own Remove takes it away.
        next.removeUnsent(try #require(next.unsent.first).id)
        #expect(next.unsent == [] && device.kept("unsent") == [])
    }

    @Test("A phone whose clock runs fast has its workout taken once that time has come, and set aside only after a day")
    func fastClock() async throws {
        let device = Device(), store = try await finished(device)
        device.server.answer = .refused("endedAt")
        #expect(await store.save() == .waitingForSignal)
        #expect(store.unsent.first?.setAsideReason == nil)
        // An hour on it is sent again as it was, by a new launch too, and taken.
        let refused = try device.files.unsent(scope: "one").workouts
        device.now += 3_600
        let next = device.store()
        await next.sendUnsent()
        #expect(next.unsent.first?.setAsideReason == nil && device.server.sent.count == 2)
        device.server.answer = .scored
        await next.sendUnsent()
        #expect(next.unsent == [] && Set(device.server.sent.map(\.body)).count == 1)

        // One refused for a whole day will never be taken.
        try device.files.write(try #require(refused.first), scope: "one")
        device.server.answer = .refused("endedAt")
        device.now += 86_400
        let later = device.store()
        await later.sendUnsent()
        #expect(later.unsent.first?.setAsideReason == "invalid")
    }

    @Test("The day is counted from the refusal, whichever way the clock has since been put right")
    func clockPutRight() async throws {
        let device = Device(), store = try await finished(device)
        device.server.answer = .refused("endedAt")
        _ = await store.save()
        device.now -= 200_000
        await store.sendUnsent()
        device.now += 80_000
        await store.sendUnsent()
        #expect(store.unsent.first?.setAsideReason == nil)
        device.now += 10_000
        await store.sendUnsent()
        #expect(store.unsent.first?.setAsideReason == "invalid")
    }

    /// "a" and "b", finished on an earlier day.
    private func leaveTwo(on device: Device) throws {
        for id in ["a", "b"] {
            let start = Self.six.addingTimeInterval(id == "a" ? 0 : 60)
            let submission = LoggedWorkoutSubmission(schemaVersion: 1, id: id, routineID: nil, title: id, startedAt: start,
                                                     endedAt: start, keepBoth: false, exercises: [])
            try device.files.write(UnsentWorkout(id: id, body: APIJSONCoding.encode(submission), title: id, startedAt: start, endedAt: start,
                                                 setCount: 1, previewXP: nil), scope: "one")
        }
    }

    @Test("One the server falls over on every time does not hold back the next for ever", arguments: [500, 502, 503])
    func oneThatNeverGoes(status: Int) async throws {
        let device = Device()
        try leaveTwo(on: device)
        device.server.answers["a"] = .status(status)
        let store = device.store()
        await store.sendUnsent()
        #expect(store.unsent.map(\.id) == ["a"] && store.unsent.first?.isWaiting == true)
    }

    @Test("Keep both, answered while another is on its way, goes with it and not at some later time")
    func keepBothMeanwhile() async throws {
        let device = Device()
        try leaveTwo(on: device)
        device.server.answers["a"] = .there
        device.server.held = "b"
        let store = device.store()
        async let going: Void = store.sendUnsent()
        while device.server.sent.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(store.unsent.first?.question != nil)
        async let answered = store.answer("a", saveBoth: true)
        try await Task.sleep(for: .milliseconds(20))
        device.server.held = nil
        await going
        #expect(await answered == .scored(workoutID: "ironroad-a", resultID: "result"))
        #expect(store.unsent == [] && device.kept("unsent") == [])
    }

    @Test("One held back by the clock does not hold back the next")
    func theNextGoesOn() async throws {
        let device = Device()
        try leaveTwo(on: device)
        let store = device.store()
        device.server.answer = .refused("endedAt")
        await store.sendUnsent()
        #expect(try device.server.workouts().map(\.id) == ["a", "b"])
        // With no signal the second is not tried for nothing.
        device.server.answer = .lost
        await store.sendUnsent()
        #expect(try device.server.workouts().map(\.id) == ["a", "b", "a"])
    }

    @Test("Two askings at once send it once")
    func oneSendAtATime() async throws {
        let device = Device(), store = try await finished(device)
        device.server.isHeld = true
        async let saved = store.save()
        async let sent: Void = store.sendUnsent()
        async let sentAgain: Void = store.sendUnsent()
        while device.server.sent.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(50))
        device.server.isHeld = false
        _ = await (saved, sent, sentAgain)
        #expect(device.server.sent.count == 1 && store.unsent == [])
    }

    @Test("A workout saved while another is on its way follows it, and has its own answer")
    func followsTheOneGoing() async throws {
        let device = Device(), first = try await finished(device)
        device.server.answer = .noSignal
        _ = await first.save()
        first.leaveFinish()
        device.now += 100
        try await first.start(routineID: "push-a")
        first.log(.repetitions(8))
        await first.beginFinish()
        let second = try #require(first.workout).id.uuidString.lowercased()
        device.server.answer = .scored
        device.server.isHeld = true
        async let going: Void = first.sendUnsent()
        while device.server.sent.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        async let saved = first.save()
        try await Task.sleep(for: .milliseconds(20))
        device.server.isHeld = false
        await going
        #expect(await saved == .scored(workoutID: "ironroad-\(second)", resultID: "result"))
        #expect(device.server.sent.count == 2 && first.unsent == [])
    }

    @Test("The phone's clock put back during the workout does not keep it from being paid")
    func clockPutBack() async throws {
        let device = Device(), store = try await lifted(device)
        device.now = Self.six.addingTimeInterval(-3_600)
        await store.beginFinish()
        _ = await store.save()
        let sent = try #require(try device.server.workouts().first)
        _ = try LoggedWorkouts.validate(sent, now: device.now)
    }

    // MARK: - Already in the Log

    @Test("One like it is in the Log: the question is kept, and nothing is sent until it is answered")
    func alreadyInLog() async throws {
        let device = Device(), store = try await finished(device)
        device.server.answer = .there
        #expect(await store.save() == .alreadyInLog(Self.there))
        device.server.answer = .scored
        await store.sendUnsent()
        let next = device.store()
        await next.sendUnsent()
        #expect(next.unsent.map(\.question) == [Self.there] && device.server.sent.count == 1 && next.showsTrain)
    }

    @Test("Keep both sends the same workout, and says that both are wanted")
    func keepBoth() async throws {
        let device = Device(), store = try await finished(device)
        device.server.answer = .there
        _ = await store.save()
        device.server.answer = .noSignal
        let next = device.store(), id = try #require(next.unsent.first).id
        #expect(await next.answer(id, saveBoth: true) == .waitingForSignal)
        // Answered for good, though it could not be sent yet.
        #expect(try device.unsent().map(\.question) == [nil])
        device.server.answer = .scored
        await next.sendUnsent()
        let sent = try device.server.workouts()
        #expect(sent.map(\.id) == [id, id] && sent.map(\.keepBoth) == [false, true])
        #expect(sent[0].exercises == sent[1].exercises && sent[0].endedAt == sent[1].endedAt)
        #expect(next.unsent == [] && device.kept("unsent") == [])
    }

    @Test("Keep one leaves the one in the Log, and sends nothing")
    func keepOne() async throws {
        let device = Device(), store = try await finished(device)
        device.server.answer = .there
        _ = await store.save()
        #expect(await store.answer(try #require(store.unsent.first).id, saveBoth: false) == nil)
        await store.sendUnsent()
        #expect(store.unsent == [] && device.kept("unsent") == [] && device.server.sent.count == 1 && store.saved == nil)
    }

    @Test("With the question put away, Keep going is the workout again and Discard is the end of it", arguments: [true, false])
    func questionPutAway(goesOn: Bool) async throws {
        let device = Device(), store = try await finished(device), workout = try #require(store.workout)
        device.server.answer = .there
        _ = await store.save()
        if goesOn { store.keepGoing() } else { store.discard() }
        #expect(store.unsent == [] && device.kept("unsent") == [] && store.finish == nil)
        var before = workout
        before.finishedAt = nil
        #expect(store.workout == (goesOn ? before : nil) && device.store().workout == (goesOn ? before : nil))
        #expect(device.server.sent.count == 1)
    }

    @Test("Only one that was asked about or put aside can be removed")
    func removing() async throws {
        let device = Device(), store = try await finished(device)
        device.server.answer = .noSignal
        _ = await store.save()
        store.removeUnsent(try #require(store.unsent.first).id)
        #expect(store.unsent.count == 1 && device.kept("unsent").count == 1)
    }

    // MARK: - Whose it is

    @Test("Signed out with one unsent, it waits for its own player and never goes under another's key")
    func accounts() async throws {
        let device = Device(), store = try await finished(device)
        device.server.answer = .noSignal
        _ = await store.save()
        device.server.answer = .scored
        // The key changes a moment before the app hears of it.
        device.scope = "two"
        await store.sendUnsent()
        store.accountChanged()
        #expect(store.unsent == [] && store.finish == nil)
        await store.sendUnsent()
        #expect(device.server.sent.isEmpty)
        device.scope = "one"
        store.accountChanged()
        await store.sendUnsent()
        #expect(device.server.sent.map(\.key) == ["key-one"] && store.unsent == [])
    }

    @Test("An answer that comes after another player has signed in is still kept under the first")
    func answeredLate() async throws {
        let device = Device(), store = try await finished(device)
        device.server.isHeld = true
        async let saved = store.save()
        while device.server.sent.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        device.scope = "two"
        store.accountChanged()
        device.server.isHeld = false
        _ = await saved
        #expect(device.kept("unsent") == [] && store.saved == nil && store.finish == nil)
    }

    // MARK: - Files that cannot be read

    @Test("A finished workout that cannot be read is told of, kept, and never sent", arguments: [
        (#"{"schemaVersion":1,"id":"a""#, false), (#"{"schemaVersion":2,"id":"a"}"#, true),
    ])
    func unreadable(text: String, isNewer: Bool) async throws {
        let device = Device(), store = try await finished(device)
        device.server.answer = .noSignal
        _ = await store.save()
        let url = try #require(device.kept("unsent").first)
        try Data(text.utf8).write(to: url)
        let next = device.store()
        #expect(next.unsent == [] && next.unreadable.map(\.isFromANewerApp) == [isNewer] && next.showsTrain)
        device.server.answer = .scored
        await next.sendUnsent()
        #expect(device.server.sent.isEmpty && (try? Data(contentsOf: url)) == Data(text.utf8))
        // A damaged one can be put out of sight, and is still on the disk.
        next.removeUnreadable(try #require(next.unreadable.first))
        #expect(next.unreadable.isEmpty == !isNewer)
        #expect(device.store().unreadable.isEmpty == !isNewer)
        #expect(try device.kept("").filter { !$0.hasDirectoryPath }.contains { try Data(contentsOf: $0) == Data(text.utf8) })
    }

    @Test("One kept by the app before the day was counted still opens")
    func olderFile() throws {
        let text = #"{"schemaVersion":1,"id":"a","body":"e30=","title":"Push A","startedAt":820000000,"endedAt":820003000,"setCount":2}"#
        let unsent = try JSONDecoder().decode(UnsentWorkout.self, from: Data(text.utf8))
        #expect(unsent.id == "a" && unsent.question == nil && unsent.firstRefusedAt == nil)
    }
}
