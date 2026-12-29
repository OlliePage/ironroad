import Foundation
import HealthKit
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("A run from the Watch", .serialized)
struct WatchRunTests {
    private func opened(_ practice: WatchTrainPractice) async throws -> (WatchTrain, WatchRun) {
        practice.parts = .init([.lift, .run, .watch, .watchRun])
        let train = practice.make()
        await train.becameActive()
        return (train, try #require(train.run))
    }

    private func settle() async { for _ in 0..<60 { await Task.yield() } }

    /// The practice server answers in its own time, two seconds at most.
    private func eventually(_ isSo: () -> Bool) async {
        for _ in 0..<400 where !isSo() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    /// `seconds` go by, and the wrist has a figure at every fifth of them.
    private func go(_ run: WatchRun, _ practice: WatchTrainPractice, _ seconds: Int, metres: ((Double) -> Double)?) async {
        for _ in 0..<seconds {
            practice.now += 1
            let at = practice.now.timeIntervalSince(run.live.body?.clock.startedAt ?? practice.now)
            if let metres, Int(at) % 5 == 0 { practice.session.measure(metres(at), at: practice.now) }
            await settle()
            run.live.tick()
        }
    }

    private func started(_ practice: WatchTrainPractice, _ activity: ActivityType = .running, with row: GhostOffer.Row = .nobody) async throws -> (WatchTrain, WatchRun) {
        let (train, run) = try await opened(practice)
        run.open(activity)
        run.choose(row)
        await run.start()
        await settle()
        try #require(run.page == .going)
        return (train, run)
    }

    // MARK: - What is recorded

    @Test("The distance is Apple's, never goes back, and stands still through a pause")
    func distance() async throws {
        let practice = WatchTrainPractice(), (_, run) = try await started(practice)
        for metres in [10.0, 25, 24, 40] {
            practice.now += 10
            practice.session.measure(metres, at: practice.now)
            await settle()
            run.live.tick()
        }
        #expect(run.live.body?.track == [10, 25, 25, 40])
        #expect(run.live.body?.distanceSource == .watch)

        // Both side buttons, and five minutes at a crossing.
        practice.session.pauseAsked?()
        #expect(run.page == .paused && practice.session.isPaused)
        practice.now += 300
        run.live.tick()
        #expect(run.live.body?.clock.activeSeconds(at: practice.now) == 40)
        practice.session.pauseAsked?()
        #expect(run.page == .going && !practice.session.isPaused)
        #expect(run.live.body?.track == [10, 25, 25] + Array(repeating: 40, count: 31))
    }

    @Test("With Health refused, or nothing measured in 45 seconds, the clock runs and the distance is typed at the end", arguments: [true, false])
    func notMeasured(isRefused: Bool) async throws {
        let practice = WatchTrainPractice()
        practice.session.isRefused = isRefused
        let (_, run) = try await started(practice)
        if !isRefused { practice.session.measure(0, at: practice.now, signal: .refused) }
        await go(run, practice, 1_500, metres: nil)
        let reading = try #require(run.reading(at: practice.now))
        #expect(RunNumbers(reading).distance == nil && RunNumbers(reading).clock == "25:00" && run.ghostPace == nil)
        await run.finish()
        #expect(run.page == .finish && run.live.asksHowFar)
        #expect(run.live.body?.typedMetres == 5_000, "it opens at the distance that was set")
        run.turnTyped(by: -60)
        #expect(run.live.isFinishing && run.live.body?.typedMetres == nil)
        run.turnTyped(by: 50)
        practice.result = nil
        await save(run, practice)
        let sent = try #require(try practice.runs.submissions().first), track = try #require(try practice.runs.sentTracks().first)
        #expect(sent.distanceMetres == 5_000 && track.distanceMetres == 5_000 && track.metres.isEmpty && track.distanceSource == .typed)
    }

    /// The Watch begins only runs and walks itself, but the rule is one for all.
    @Test("With no distance Save waits, also with the app closed and opened, until the crown has said how far",
          arguments: [ActivityType.running, .walking, .rowing], [nil, 0] as [Double?])
    func noDistance(activity: ActivityType, measured: Double?) async throws {
        let practice = WatchTrainPractice()
        practice.session.isRefused = measured == nil
        practice.result = nil
        let (_, run) = try await opened(practice)
        #expect(await run.live.start(.init(activity: activity, isIndoor: true), target: .none))
        await go(run, practice, 60, metres: measured.map { still in { (_: Double) in still } })
        await run.finish()
        let finish = RunFinish(try #require(run.reading(at: practice.now)))
        #expect(!finish.canSave && finish.total == nil && run.live.asksHowFar && run.typedDrum.value == 0)
        await run.save()
        #expect(run.live.isFinishing && run.live.unsent.isEmpty && practice.runs.runs.isEmpty)
        // Nothing is left of what said it was refused.
        practice.session.appClosed()
        let train = practice.make()
        await train.becameActive()
        await settle()
        let again = try #require(train.run)
        #expect(again.page == .finish && again.live.asksHowFar)
        again.turnTyped(by: 1)
        #expect(RunFinish(try #require(again.reading(at: practice.now))).canSave)
        await save(again, practice)
        #expect(again.live.body == nil && again.live.unsent.isEmpty)
        let sent = try practice.runs.submissions(), track = try #require(try practice.runs.sentTracks().first), one = try #require(sent.first)
        #expect(sent.count == 1 && one.distanceMetres == 100 && abs((one.activeSeconds ?? 0) - 60) < 1)
        #expect(throws: Never.self) { try HealthActivities.validate(one, now: practice.now) }
        #expect(track.distanceMetres == 100 && track.metres.isEmpty && track.validate() == nil)
    }

    @Test("Left going all night the crown puts the time right, and a ride's distance too where nothing measured it")
    func leftGoing() async throws {
        let practice = WatchTrainPractice(), (_, run) = try await started(practice)
        await go(run, practice, 60) { $0 * 3 }
        practice.now += 9 * 3_600
        await run.finish()
        #expect(run.turnsTime && !run.live.asksHowFar && run.minutesDrum.value == 31 && run.minutesDrum.range == 1...541)
        run.turnTyped(by: -30)
        #expect(run.live.body?.clock.activeSeconds(at: practice.now) == 60 && run.live.body?.typedMetres == nil)
        run.keepGoing()
        #expect(!run.turnsTime && run.live.body?.clock.activeSeconds(at: practice.now) == 32_460)
        await run.discard()

        practice.session.isRefused = true
        #expect(await run.live.start(.init(activity: .cycling, isIndoor: true), target: .none))
        practice.now += 9 * 3_600
        await run.finish()
        #expect(run.turnsTime && run.live.asksHowFar && run.minutesDrum.value == 540)
        run.turnTyped(by: -500)
        run.choose(time: false)
        run.turnTyped(by: 3)
        #expect(run.live.body?.clock.activeSeconds(at: practice.now) == 2_400 && run.live.body?.typedMetres == 300)
        await run.discard()
    }

    @Test("A finish pressed at once has no time to pay by, and is not saved")
    func noTime() async throws {
        let practice = WatchTrainPractice()
        practice.session.isRefused = true
        let (_, run) = try await started(practice)
        await run.finish()
        await run.save()
        #expect(run.live.isFinishing && run.live.unsent.isEmpty)
    }

    /// A result that never comes does not hold the test up.
    private func save(_ run: WatchRun, _ practice: WatchTrainPractice) async {
        let saving = Task { await run.save() }
        await eventually { run.hasWaited || run.result != nil || run.question != nil || run.live.saved == .waitingForSignal || isAside(run) }
        for _ in 0..<12 { await practice.pass(20) }
        await saving.value
    }
    private func isAside(_ run: WatchRun) -> Bool { if case .setAside? = run.live.saved { true } else { false } }

    @Test("What stopped measuring says so, and is heard again")
    func lost() async {
        let session = ScriptedWatchSession(), start = WatchTrainPractice.instant
        var now = start
        let source = WatchDistanceSource(session: session, now: { now })
        var heard: [DistanceReading] = []
        let listening = Task { for await reading in source.readings() { heard.append(reading) } }
        await source.start(from: 0, at: start)
        await settle()
        session.measure(100, at: start + 30)
        await settle()
        now = start + 44
        source.look()
        now = start + 46
        source.look()
        source.look()
        // Half a minute at a kerb is no silence.
        session.measure(140, at: start + 50)
        await settle()
        source.pause(at: start + 52)
        now = start + 90
        source.look()
        source.resume(at: now)
        source.look()
        await settle()
        #expect(heard.map(\.signal) == [.good, .lost, .good] && heard.map(\.metres) == [100, 100, 140])
        source.stop()
        await listening.value
    }

    @Test("With nothing from the start, it gives up after 45 seconds")
    func givesUp() async {
        let start = WatchTrainPractice.instant
        var now = start
        let source = WatchDistanceSource(session: ScriptedWatchSession(), now: { now }), readings = source.readings()
        await source.start(from: 0, at: start)
        now = start + 44
        source.look()
        now = start + 45
        source.look()
        source.stop()
        var heard: [DistanceReading.Signal] = []
        for await reading in readings { heard.append(reading.signal) }
        #expect(heard == [.refused])
    }

    @Test("Closed and opened, the run goes on, and one that Apple no longer has asks how far at the end", arguments: [true, false])
    func closedAndOpened(canRecover: Bool) async throws {
        let practice = WatchTrainPractice(), (_, first) = try await started(practice)
        await go(first, practice, 100, metres: { $0 * 3 })
        let id = first.live.body?.runID
        practice.session.canRecover = canRecover
        practice.session.appClosed()
        practice.now += 60
        let train = practice.make()
        await train.becameActive()
        await settle()
        let run = try #require(train.run)
        #expect(run.page == .going && run.live.body?.runID == id && run.live.body?.clock.activeSeconds(at: practice.now) == 160)
        if canRecover { await go(run, practice, 20, metres: { $0 * 3 }) }
        await run.finish()
        #expect(run.live.asksHowFar == !canRecover)
        // It is kept every ten seconds. The last time was at 100, and the wrist's reading of that
        // same second is either in it already or was the one at 90.
        let kept = try #require(run.live.body?.distance)
        #expect(canRecover ? kept == 540 : kept == 270 || kept == 300)
    }

    // MARK: - Saving

    @Test("Saved once: one record in Health, one for the server, its track, and its result here and nowhere else")
    func saved() async throws {
        let practice = WatchTrainPractice(), (train, run) = try await started(practice)
        await go(run, practice, 600, metres: { $0 * 3 })
        await run.finish()
        practice.result = try WatchRunBoards.result(try #require(run.live.body), workoutID: "run", at: practice.now)
        await save(run, practice)
        let sent = try practice.runs.submissions(), track = try #require(try practice.runs.sentTracks().first)
        #expect(sent.count == 1 && sent[0].workoutUUID == ScriptedWatchSession.healthID && sent[0].distanceMetres == 1_800 && sent[0].activeSeconds == 600)
        #expect(track.metres.count == 60 && track.distanceSource == .watch && track.recordID == sent[0].submissionID)
        #expect(practice.runs.outings.count == 1 && practice.session.finished == 1)
        #expect(practice.claims == [WatchRunServer.activityID(sent[0])] && practice.seen == [WatchTrainPractice.resultID])
        #expect(run.result != nil && !train.hasWaiting && run.live.unsent.isEmpty)
        run.leave()
        #expect(practice.claims.isEmpty && run.page == nil)
    }

    @Test("Its trial record goes to the iPhone once it is saved and never during it, with what became of it")
    func trialRecord() async throws {
        let practice = WatchTrainPractice(), (train, run) = try await started(practice)
        await go(run, practice, 60, metres: { $0 * 3 })
        train.wentAway()
        await train.becameActive()
        await run.finish()
        #expect(practice.records.isEmpty)
        practice.hasSignal = false
        await save(run, practice)
        let first = try #require(practice.records.last)
        #expect(first.contains("60.0, session finished") && first.contains("save submission noSignal"))
        practice.hasSignal = true
        await train.becameActive()
        await eventually { practice.records.last?.contains("save track ok") == true }
        #expect(practice.records.last?.contains("save submission ok") == true)
    }

    @Test("With no answer from Health no outing is sent, because its own copy may still come")
    func noAnswer() async throws {
        let practice = WatchTrainPractice(), (_, run) = try await started(practice)
        practice.session.answer = .noAnswer
        await go(run, practice, 300, metres: { $0 * 3 })
        await run.finish()
        await save(run, practice)
        #expect(practice.runs.runs.count == 1 && practice.runs.tracks.count == 1 && practice.runs.outings.isEmpty)
    }

    @Test("Health that never answers START holds up neither this run nor the next, which is paused as the player paused it", .timeLimit(.minutes(1)))
    func startIsSilent() async throws {
        let practice = WatchTrainPractice()
        practice.healthWait = .milliseconds(20)
        practice.session.hangsAtStart = true
        defer { practice.session.hangsAtStart = false }
        let (_, run) = try await started(practice)
        #expect(!run.isStarting && practice.session.state == .idle)
        #expect(practice.session.workoutID == run.live.body?.runID.uuidString.lowercased())
        await run.discard()
        #expect(practice.session.workoutID == nil && practice.session.discarded == 1)
        run.open(.running)
        run.choose(.nobody)
        await run.start()
        let next = try #require(run.live.body?.runID.uuidString.lowercased())
        run.live.pause()
        practice.session.hangsAtStart = false
        await eventually { practice.session.isPaused }
        #expect(practice.session.state == .running && practice.session.isPaused && practice.session.workoutID == next)
        #expect(practice.session.started.count == 2 && practice.session.discarded == 1)
    }

    enum Late: CaseIterable, Sendable { case savesItNow, hadIt, cannotSay }

    @Test("Health that answers once the next run has begun leaves that one alone, and never has the first twice", arguments: Late.allCases)
    func lateAnswer(_ late: Late) async {
        let session = ScriptedWatchSession(), recorder = WatchRunRecorder(session: session), start = WatchTrainPractice.instant
        let kind = WorkoutRecordingKind(activity: .running, isIndoor: false)
        let first = RecordedFigures(workoutID: "one", kind: kind, clock: ActiveClock(startedAt: start), metres: 180, track: [], routeFile: nil)
        await recorder.start(kind: kind, workoutID: "one", at: start)
        session.hangs = true
        let saving = Task { await recorder.finish(first, at: start + 60) }
        await settle()
        #expect(session.state == .idle)
        await recorder.start(kind: kind, workoutID: "two", at: start + 90)
        recorder.pause(at: start + 100)
        let there = SavedWorkout(id: "health", start: start, end: start + 60)
        if late == .hadIt { session.held = there }
        session.cannotSay = late == .cannotSay
        session.hangs = false
        let answer = await saving.value
        let expected: WorkoutRecorderSave = switch late {
        case .savesItNow: .saved(SavedWorkout(id: ScriptedWatchSession.healthID, start: start, end: start + 60))
        case .hadIt: .saved(there)
        case .cannotSay: .noAnswer
        }
        #expect(answer == expected)
        let isSaved = late == .savesItNow
        #expect(session.finished == (isSaved ? 1 : 0) && session.discarded == (isSaved ? 0 : 1))
        #expect(session.workoutID == "two" && recorder.state == .paused && session.isPaused)
    }

    @Test("From every step it goes on to the same bytes")
    func everyStep() async throws {
        let practice = WatchTrainPractice(), (_, run) = try await started(practice)
        await go(run, practice, 300, metres: { $0 * 3 })
        await run.finish()
        practice.hasSignal = false
        await save(run, practice)
        #expect(run.live.unsent.count == 1 && run.waitingWords == WorkoutLogCopy.sendsWithSignal)
        // Closed here, and opened twice more: once with a server that falls over at the track.
        practice.hasSignal = true
        practice.runs.track = 503
        let second = practice.make()
        await second.becameActive()
        await eventually { practice.runs.tracks.count == 1 }
        practice.runs.track = 201
        let third = practice.make()
        await third.becameActive()
        await eventually { practice.runs.outings.count == 1 }
        #expect(practice.runs.runs.count == 1 && Set(practice.runs.tracks).count == 1 && practice.session.finished == 1)
        #expect(third.run?.live.unsent.isEmpty == true)
    }

    @Test("Another copy of the run came first: the result under its name still shows")
    func duplicate() async throws {
        let practice = WatchTrainPractice(), (_, run) = try await started(practice)
        practice.runs.answer = .another
        await go(run, practice, 300, metres: { $0 * 3 })
        await run.finish()
        practice.result = try WatchRunBoards.result(try #require(run.live.body), workoutID: "other", at: practice.now)
        await save(run, practice)
        #expect(run.result != nil && practice.claims.contains(ActivityAwards.activityID(foundingRecordID: "health-other")))
    }

    @Test("Same activity? is asked here, pours nothing, and the answer goes its usual way", arguments: [WatchRunServer.Answer.pending, .pendingInWorkout])
    func asked(beside: WatchRunServer.Answer) async throws {
        let practice = WatchTrainPractice(), (_, run) = try await started(practice)
        practice.runs.answer = beside
        await go(run, practice, 300, metres: { $0 * 3 })
        await run.finish()
        await save(run, practice)
        #expect(run.question == WatchRunServer.question && run.result == nil)
        run.answer(.separate)
        #expect(practice.runs.answers == [.separate] && run.page == nil)
    }

    @Test("A track the server will never take is let go, and one it cannot take now waits", arguments: [(404, 0), (429, 1)])
    func trackAnswers(status: Int, kept: Int) async throws {
        let practice = WatchTrainPractice(), (_, run) = try await started(practice)
        practice.runs.track = status
        await go(run, practice, 60, metres: { $0 * 3 })
        await run.finish()
        await save(run, practice)
        #expect(try practice.files.unsentRuns(scope: practice.scope).count == kept)
        // Paid already, so it is nobody's concern.
        #expect(run.live.unsent.isEmpty)
    }

    @Test("Its outing waits for a server that is away, with the track sent once, and not for one with no diaries", arguments: [(503, 1), (nil, 0)] as [(Int?, Int)])
    func outingAnswers(status: Int?, kept: Int) async throws {
        let practice = WatchTrainPractice(), (_, run) = try await started(practice)
        practice.runs.outing = status
        await go(run, practice, 60, metres: { $0 * 3 })
        await run.finish()
        await save(run, practice)
        #expect(try practice.files.unsentRuns(scope: practice.scope).count == kept)
        #expect(practice.runs.tracks.count == 1 && run.live.unsent.isEmpty)
    }

    @Test("With changes switched off the run is kept, and says why")
    func changesOff() async throws {
        let practice = WatchTrainPractice(), (train, run) = try await started(practice)
        practice.obstacle = .changesOff
        practice.runs.answer = .keyMayNot
        await go(run, practice, 60, metres: { $0 * 3 })
        await run.finish()
        await save(run, practice)
        #expect(train.hasWaiting && run.waitingWords == WatchActionCopy.message(for: .changesOff, isRetry: false))
    }

    @Test("A run and then a lift, both saved with no signal, each arrive once")
    func runThenLift() async throws {
        let practice = WatchTrainPractice(), (train, run) = try await started(practice)
        await go(run, practice, 300, metres: { $0 * 3 })
        await run.finish()
        practice.hasSignal = false
        await save(run, practice)
        run.leave()
        practice.hasSignal = true
        await train.start("push-a")
        practice.hasSignal = false
        train.open(try #require(train.workout?.blocks.first))
        train.tick()
        await practice.pass(3)
        await train.beginFinish()
        let saving = Task { await train.save() }
        await eventually { train.store.saved == .waitingForSignal }
        practice.hasSignal = true
        for _ in 0..<12 { await practice.pass(20) }
        await saving.value
        await train.becameActive()
        await eventually { practice.runs.outings.count == 1 && practice.sent.count == 1 }
        #expect(practice.runs.runs.count == 1 && practice.sent.count == 1 && practice.session.finished == 2)
    }

    @Test("Another player sees nothing of it, and it is there when its owner is back")
    func anotherPlayer() async throws {
        let practice = WatchTrainPractice(), (train, run) = try await started(practice)
        await go(run, practice, 60, metres: { $0 * 3 })
        practice.scope = "another"
        await train.connectionChanged()
        #expect(run.page == nil && practice.session.discarded == 1)
        practice.scope = "practice"
        await train.connectionChanged()
        await settle()
        #expect(run.page == .going && run.live.body?.metres == 180)
    }

    // MARK: - Medals

    @Test("The medals switched on on the iPhone run along, and one that is raced already is one runner", arguments: [true, false])
    func medals(isOn: Bool) async throws {
        let practice = WatchTrainPractice()
        practice.runs.history = WatchRunServer.medals
        practice.medals = isOn ? [.gold, .silver] : []
        let (_, run) = try await opened(practice)
        await run.readRuns()
        run.open(.running)
        run.choose(.lastTime)
        await run.start()
        await go(run, practice, 300, metres: { $0 * 3 })
        let instant = try #require(run.live.body?.race?.instant(atRaceSeconds: 300))
        #expect(instant.medals.map(\.medal) == (isOn ? [.gold] : []))
        // Whoever you run with wears the medal they hold, switched on or not.
        #expect(instant.ghosts.first { $0.isMain }?.medal == .silver)
        let reading = try #require(run.reading(at: practice.now))
        #expect(reading.strip?.medals.count == (isOn ? 2 : 1))
    }

    @Test("The switches are the iPhone's, kept for this player, and an iPhone that says nothing of them changes none")
    func switchesFromTheIPhone() {
        let watch = ActionFixture()
        func hear(_ medals: WatchMedalSwitches?) {
            var context = ConnectionSettings.watchApplicationContext(serverURL: "https://a.invalid/api", readKey: "a-read", notificationWriteKey: "alerts",
                                                                     connectivityGeneration: 1, recoveryEnergySnapshot: .initial(now: Date(timeIntervalSince1970: 0)))
            context[WatchMedalSwitches.contextKey] = medals?.data
            if let heard = WatchConnectionTransfer.parse(context) { _ = watch.settings.applyTransferredContext(heard) }
        }
        #expect(watch.settings.medalSwitches == nil)
        let first = WatchMedalSwitches([.running: [.gold]]), second = WatchMedalSwitches([.running: []])
        hear(first)
        hear(nil)
        #expect(watch.settings.medalSwitches == first)
        hear(second)
        #expect(watch.settings.medalSwitches == second)
        watch.connect("b")
        #expect(watch.settings.medalSwitches == nil)
    }

    @Test("A message that the iPhone sent before its last one, and that arrives after it, changes nothing")
    func lateMessage() {
        let watch = ActionFixture()
        func hear(medals: WatchMedalSwitches?, heart: WatchHeartReference?) {
            var context = ConnectionSettings.watchApplicationContext(serverURL: "https://a.invalid/api", readKey: "a-read", notificationWriteKey: "alerts",
                                                                     connectivityGeneration: 1, recoveryEnergySnapshot: .initial(now: Date(timeIntervalSince1970: 0)))
            context[WatchMedalSwitches.contextKey] = medals?.data
            context[WatchHeartReference.contextKey] = heart?.data
            if let heard = WatchConnectionTransfer.parse(context) { _ = watch.settings.applyTransferredContext(heard) }
        }
        let on = WatchMedalSwitches([.running: [.gold]], revision: 1), off = WatchMedalSwitches([.running: []], revision: 2)
        let tired = WatchHeartReference(maximum: 190, resting: 60, revision: 1), rested = WatchHeartReference(maximum: 190, resting: 50, revision: 2)
        hear(medals: on, heart: tired)
        #expect(watch.settings.medalSwitches == on && watch.settings.heartReference == tired)
        hear(medals: off, heart: rested)
        hear(medals: on, heart: tired)
        hear(medals: WatchMedalSwitches([.running: [.gold]]), heart: WatchHeartReference(maximum: 190, resting: 60))
        #expect(watch.settings.medalSwitches == off && watch.settings.heartReference == rested)
    }

    @Test("On its own sign-in the Watch keeps nothing that the iPhone still sends for somebody else")
    func switchesForSomebodyElse() async throws {
        let watch = ActionFixture(connected: false, holdsKey: false), settings = watch.settings
        let switches = WatchMedalSwitches([.running: [.gold]]), heart = try #require(WatchHeartReference(maximum: 190, resting: 50))
        func hear(revision: Int64) throws -> Bool {
            let figures = RecoveryEnergyDeviceSnapshot(storeInstanceID: "a", revision: revision, balance: 65, band: RecoveryEnergyCalculator.band(for: 65),
                                                       entries: [], sleepState: .notEnabled, refreshedAt: Date(timeIntervalSince1970: 0))
            let context = ConnectionSettings.watchApplicationContext(serverURL: "https://a.invalid/api", readKey: "irk1_a", notificationWriteKey: "irk1_a-alerts",
                                                                     connectivityGeneration: 1, recoveryEnergySnapshot: figures,
                                                                     accountTag: String(repeating: "a1", count: 32))
            var heard = try #require(WatchConnectionTransfer.parse(context))
            (heard.medals, heard.heart, heard.inventory) = (switches, heart, InventoryArrangementTransfer(revision: 90))
            return settings.applyTransferredContext(heard)
        }
        #expect(try hear(revision: 1))
        #expect(settings.medalSwitches == switches && settings.heartReference == heart && settings.inventoryTransfer.revision == 90)

        // B has signed in on the Watch, and the server ends A's sign-in. The iPhone has not heard yet.
        #expect(settings.watchSignInHolder.keep(.init(serverURL: "https://a.invalid/api", accountTag: String(repeating: "b2", count: 32),
                                                      readKey: "irk1_b", notificationWriteKey: "irk1_b-alerts", watchKey: "irw1_b", appleUser: "b")))
        NotificationCenter.default.post(name: .serverRefusedKey, object: "irk1_a")
        await watch.finishAsking()
        #expect(settings.configuration?.key == "irk1_b")
        // It is noted, for when the iPhone's keys are good again, and nothing of A's becomes B's.
        #expect(try hear(revision: 2))
        #expect(settings.configuration?.key == "irk1_b")
        #expect(settings.medalSwitches == nil && settings.heartReference == nil && settings.inventoryTransfer.revision == 0)
    }

    private func finished(_ practice: WatchTrainPractice, hasResult: Bool) async throws -> WatchRun {
        let (_, run) = try await started(practice)
        practice.runs.medal = WatchRunBoards.win(1_950, after: WatchRunServer.beforeSilver)
        await go(run, practice, 300, metres: { $0 * 3 })
        await run.finish()
        if hasResult { practice.result = try WatchRunBoards.result(try #require(run.live.body), workoutID: "run", at: practice.now) }
        await save(run, practice)
        return run
    }

    @Test("A medal won is shown once, after the XP and before the Kinetics")
    func medalWon() async throws {
        let practice = WatchTrainPractice(), run = try await finished(practice, hasResult: true)
        #expect(run.result != nil && run.wonMedal == nil)
        let hasMedal = run.poured()
        #expect(hasMedal && run.wonMedal?.medal == .silver)
        run.medalIsUp()
        #expect(practice.haptics.last == .record)
        let hasKinetics = run.medalIsDone()
        #expect(hasKinetics && run.wonMedal == nil && run.kinetics != nil)
        #expect(practice.runs.runs.count == 1 && practice.session.finished == 1)
        run.leave()
        #expect(run.page == nil)
    }

    @Test("The ghost that wins has its page before the XP, and the same race again opens when the finish is left")
    func ghostWins() async throws {
        let practice = WatchTrainPractice()
        practice.runs.history = WatchRunServer.past
        let (_, run) = try await opened(practice)
        await run.readRuns()
        run.open(.running)
        run.choose(.lastTime)
        while run.aim?.metres != 1_000 { run.turnAim(by: Int((1_000 - (run.aim?.metres ?? 0)) / 1_000)) }
        await run.start()
        // A kilometre in 6:00, and it did one in 5:38.
        await go(run, practice, 360, metres: { $0 * 1_000 / 360 })
        await run.finish()
        #expect(run.racePage == nil, "It is not over before it is saved")
        await save(run, practice)
        let page = try #require(run.racePage)
        #expect(page.words.title == "Your ghost made it look easy" && page.words.by == "by 0:22" && page.end.score.ghost == 1)
        run.partyIsAt(.arrive, of: page.end)
        #expect(practice.haptics.last == .ghostWins)
        run.raceAgain(page.end.result)
        #expect(run.racePage == nil && run.page != .setUp)
        run.leave()
        #expect(run.page == .setUp && run.aim?.metres == 1_000 && run.chosenOffer(.running)?.item?.id == "run-5")
        await run.start()
        #expect(run.runsToRace(.running).rematch == nil)
    }

    @Test("Done with the XP still on its way shows the medal first, and a run that is asked about has none", arguments: [WatchRunServer.Answer.ok, .pending])
    func medalWithoutItsXP(answer: WatchRunServer.Answer) async throws {
        let practice = WatchTrainPractice()
        practice.runs.answer = answer
        let run = try await finished(practice, hasResult: false)
        #expect(run.wonMedal == nil)
        let hasMedal = run.pressedDone()
        #expect(hasMedal == (answer == .ok) && (run.wonMedal != nil) == hasMedal)
        guard hasMedal else { return }
        let hasMore = run.medalIsDone()
        #expect(!hasMore && run.wonMedal == nil)
    }

    // MARK: - Before START

    @Test("Everything is as it was last time, and a set pace is what the crown then turns")
    func setUp() async throws {
        let practice = WatchTrainPractice(), (train, run) = try await opened(practice)
        run.open(.running)
        #expect(run.page == .setUp && run.aim?.kind == .init(activity: .running, isIndoor: false))
        #expect(run.offers(.running).map(\.row) == [.setPace, .nobody])
        let before = run.aim?.metres ?? 0
        run.turnAim(by: 1)
        #expect(run.aim?.metres == before + 1_000)
        run.setIndoors(true)
        run.choose(.setPace)
        let pace = run.runsToRace(.running).pace
        run.turnAim(by: 1)
        #expect(run.runsToRace(.running).pace < pace && run.aim?.metres == before)
        run.close()
        #expect(run.page == nil && train.page == .routines)
        let again = try #require(practice.make().run)
        again.open(.running)
        #expect(again.aim?.kind.isIndoor == true && again.runsToRace(.running).chosen == .setPace)
        again.setIndoors(false)
        #expect(again.aim?.metres == before + 1_000)
        // A walk has its own.
        again.open(.walking)
        #expect(again.aim?.kind == .init(activity: .walking, isIndoor: false))
    }

    @Test("A run planned for today opens as it was planned, and the usual run is kept for the next one")
    func planned() async throws {
        let practice = WatchTrainPractice(), run = PlannedExercisePayload(kind: .init(activity: .running, isIndoor: true), target: .seconds(900))
        practice.planned = [.init(planID: "r", routineID: nil, title: run.title, xp: 3_070, plannedAt: practice.now.addingTimeInterval(3_600), exercise: run)]
        let (train, watch) = try await opened(practice)
        train.openRun(.running)
        #expect(watch.aim?.kind == run.kind && watch.aim?.target == .seconds(900) && watch.runsToRace(.running).target == .seconds(900))
        watch.close()
        train.openRun(.walking)
        #expect(watch.aim?.kind == .init(activity: .walking, isIndoor: false) && watch.aim?.words == "3 km", "a walk is not planned")
        watch.close()
        // Tomorrow the same list says nothing of the day.
        practice.now += 86_400
        train.openRun(.running)
        #expect(watch.aim?.kind.isIndoor == false && watch.aim?.words == "5 km")
        watch.close()
        // It says which plan it is, which ticks off that one also after midnight.
        practice.now -= 86_400
        train.openRun(.running)
        await watch.start()
        #expect(watch.live.body?.planID == "r")
        await watch.discard()
    }

    @Test("On a treadmill you race your last treadmill run, and outdoors your last run outdoors")
    func likeWithLike() async throws {
        let practice = WatchTrainPractice(), (_, run) = try await opened(practice), outdoors = WatchRunServer.past[0]
        let belt = RunHistoryItem(id: "belt", recordID: nil, title: "Treadmill run", startedAt: outdoors.startedAt.addingTimeInterval(86_400), activeSeconds: 1_900,
                                  raceSeconds: 1_900, distanceMetres: 5_000, hasTrack: false, source: "ironroad", isIndoor: true)
        practice.runs.history = [belt] + WatchRunServer.past
        await run.readRuns()
        run.open(.running)
        run.choose(.lastTime)
        #expect(run.runsToRace(.running).ghost?.secondsPerKilometre == outdoors.secondsPerKilometre)
        run.setIndoors(true)
        #expect(run.runsToRace(.running).ghost?.secondsPerKilometre == 380)
        await run.start()
        await settle()
        // The finish sets it beside the same one.
        #expect(run.reading(at: practice.now)?.before?.id == "belt")
    }

    @Test("Over the drum it goes from a distance to a time to no target, and the crown turns whichever it is")
    func target() async throws {
        let practice = WatchTrainPractice(), (_, run) = try await opened(practice)
        run.open(.running)
        run.choose(.nobody)
        #expect(run.aim?.words == "5 km")
        run.changeTarget()
        run.turnAim(by: 1)
        #expect(run.aim?.words == "20 min" && run.runsToRace(.running).target == .seconds(1_200) && run.lit == .target)
        run.changeTarget()
        #expect(run.aim?.drum == nil && run.runsToRace(.running).target == .none)
        // With a pace set, that is all there is left to turn.
        run.choose(.setPace)
        let pace = run.runsToRace(.running).pace
        run.turnAim(by: 1)
        #expect(run.runsToRace(.running).pace < pace && run.aim?.words == "No target")
        run.changeTarget()
        #expect(run.aim?.words == "5 km" && run.lit == .target)
        run.changeTarget()
        run.close()
        run.open(.running)
        #expect(run.aim?.words == "20 min")
    }

    @Test("The end of the time is felt once, and the run goes on")
    func timeIsUp() async throws {
        let practice = WatchTrainPractice(), (_, run) = try await opened(practice)
        run.open(.running)
        run.choose(.nobody)
        run.changeTarget()
        run.turnAim(by: -2)
        await run.start()
        await settle()
        #expect(run.live.body?.target == .seconds(300))
        await go(run, practice, 299, metres: { $0 * 3 })
        #expect(practice.haptics.isEmpty)
        await go(run, practice, 20, metres: { $0 * 3 })
        #expect(practice.haptics == [.restOver] && run.page == .going)
        let numbers = RunNumbers(try #require(run.reading(at: practice.now)))
        #expect(numbers.clock == "5:19" && numbers.ofTime == "of 5 min" && numbers.isTimed)
    }

    @Test("Who there is to race, and that a run in the hand is raced with no signal")
    func ghosts() async throws {
        let practice = WatchTrainPractice()
        practice.runs.history = Array(WatchRunServer.past.prefix(1))
        let (_, run) = try await opened(practice)
        await run.readRuns()
        #expect(run.offers(.running).map(\.row) == [.lastTime, .setPace, .nobody])
        practice.runs.history = WatchRunServer.past
        await run.readRuns()
        #expect(run.offers(.running).map(\.row) == [.lastTime, .usual, .best, .setPace, .nobody])

        practice.hasSignal = false
        let offline = try #require(practice.make().run)
        offline.open(.running)
        offline.choose(.lastTime)
        await offline.start()
        practice.session.measure(0, at: practice.now)
        await go(offline, practice, 100, metres: { $0 * 1_000 / 338 + 7 })
        let numbers = RunNumbers(try #require(offline.reading(at: practice.now)))
        #expect(numbers.gap == .init(words: "+7 m", name: "Last time", isInFront: true) && numbers.xp == RunCopy.xpWaiting)
    }

    @Test("Pressed twice START is one run, and with a workout going it is none")
    func oneAtATime() async throws {
        let practice = WatchTrainPractice(), (train, run) = try await opened(practice)
        run.open(.running)
        async let first: Void = run.start()
        async let second: Void = run.start()
        _ = await (first, second)
        #expect(practice.session.started.count == 1 && train.isBusy)
        await train.start("push-a")
        #expect(train.workout == nil)
        await run.finish()
        await run.discard()
        #expect(run.page == nil && practice.session.discarded == 1 && practice.runs.runs.isEmpty)
        await train.start("push-a")
        run.open(.running)
        await run.start()
        #expect(run.live.body == nil && practice.session.started.count == 2)
    }

    // MARK: - On the way

    @Test("Going past is felt once, and so is being passed, which is heavier")
    func overtaking() async throws {
        let practice = WatchTrainPractice()
        practice.runs.history = WatchRunServer.past
        let (_, run) = try await opened(practice)
        await run.readRuns()
        run.open(.running)
        run.choose(.lastTime)
        await run.start()
        let ghost = 1_000.0 / 338
        // Ten behind, just behind, past, beside them for a while, and behind again.
        await go(run, practice, 60, metres: { $0 * ghost - 10 })
        await go(run, practice, 30, metres: { $0 * ghost - 1 })
        #expect(practice.haptics.isEmpty)
        await go(run, practice, 10, metres: { $0 * ghost + 2 })
        #expect(practice.haptics == [.overtake])
        await go(run, practice, 50, metres: { $0 * ghost + ($0.truncatingRemainder(dividingBy: 10) == 0 ? 2 : -2) })
        #expect(practice.haptics == [.overtake])
        await go(run, practice, 60, metres: { [last = 2 + 150 * ghost] in max(last, $0 * ghost - 20) })
        #expect(practice.haptics == [.overtake, .overtaken])
    }

    @Test("Paused, the crown moves the ghost by round fives, and back to his own pace leaves him where he was")
    func crown() async throws {
        let practice = WatchTrainPractice()
        practice.runs.history = WatchRunServer.past
        let (_, run) = try await opened(practice)
        await run.readRuns()
        run.open(.running)
        run.choose(.lastTime)
        await run.start()
        await go(run, practice, 600, metres: { $0 * 3 })
        run.turnGhost(by: 1)
        #expect(run.ghostPace == 338, "nothing turns while you run")
        run.live.pause()
        let gap = run.live.body?.race?.gap(at: 600)
        var paces: [Double?] = [run.ghostPace]
        for _ in 0..<3 {
            run.turnGhost(by: 1)
            paces.append(run.ghostPace)
        }
        #expect(paces == [338, 335, 330, 325])
        #expect(run.isSliding(at: practice.now) && !run.isSliding(at: practice.now + 1))
        #expect(run.live.body?.race?.gap(at: 600).map { $0.rounded() } == -9)
        run.turnGhost(by: -3)
        #expect(run.ghostPace == 338 && run.live.body?.race?.race.ghost?.kind == .lastTime && run.live.body?.race?.gap(at: 600) == gap)
        run.turnGhost(by: 2)
        practice.now += 30
        run.resume()
        #expect(run.live.body?.race?.race.ghost?.secondsPerKilometre == 330)
        #expect(run.live.body?.race?.gap(at: 630).map { $0.rounded() } == -9)
    }

    @Test("Three minutes reading the finish and Keep going are three minutes' pause")
    func keepGoing() async throws {
        let practice = WatchTrainPractice(), (_, run) = try await started(practice)
        await go(run, practice, 100, metres: { $0 * 3 })
        await run.finish()
        run.isAskingToDiscard = true
        practice.now += 180
        run.keepGoing()
        #expect(run.page == .going && !run.isAskingToDiscard && !practice.session.isPaused)
        #expect(run.live.body?.clock.activeSeconds(at: practice.now) == 100 && run.live.body?.clock.raceSeconds(at: practice.now) == 280)
    }

    @Test("The boards' run is paid to the boards' own player, not to the one who lifts")
    func boardsFigures() async throws {
        let practice = WatchTrainPractice(), (train, run) = try await opened(practice)
        await WatchRunBoards.arrange(train, practice, .done)
        await eventually { run.live.body?.figures != nil }
        #expect(RunFinish(try #require(run.reading(at: practice.now))).total == "69,931")
    }

    @Test("A distance nobody runs in that time has no XP until it is put right")
    func tooFast() async throws {
        let practice = WatchTrainPractice()
        practice.session.isRefused = true
        let (_, run) = try await started(practice)
        await go(run, practice, 100, metres: nil)
        await run.finish()
        run.turnTyped(by: 50 - Int((run.live.body?.typedMetres ?? 0) / 100))
        let finish = RunFinish(try #require(run.reading(at: practice.now)))
        #expect(finish.caption == RunCopy.checkDistance && finish.total == nil && finish.canSave)
    }

    // MARK: - Nothing twice

    @Test("The Watch's own workouts are not sent a second time when Health hands them over")
    func ownWorkouts() {
        let named = [HKMetadataKeyExternalUUID: UUID().uuidString]
        #expect(HealthKitOutingReader.isSentByItself(named, source: "uk.co.ollie.ironroad.watchkitapp"))
        #expect(!HealthKitOutingReader.isSentByItself(named, source: "com.strava.run"))
        #expect(!HealthKitOutingReader.isSentByItself(nil, source: "com.apple.health.8A1"))
    }
}
