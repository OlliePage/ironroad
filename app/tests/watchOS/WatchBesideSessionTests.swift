import Foundation
import HealthKit
import IronroadCore
import Testing
@testable import Ironroad

/// The other way to the iPhone.
@MainActor
private final class ScriptedWire: BesideWire {
    private(set) var told: [Data] = []
    private var heard: (@MainActor (Data) -> Void)?
    func listen(_ heard: @escaping @MainActor (Data) -> Void) { self.heard = heard }
    func tell(_ data: Data) async throws { told.append(data) }
    func say(_ state: BesideState) { if let data = state.data { heard?(data) } }
}

/// A Watch, its own workouts, and what the iPhone says to it.
@MainActor
private final class HelpingBench {
    let practice = WatchTrainPractice()
    /// The helper's own session. `practice.session` is the player's.
    let session = ScriptedWatchSession()
    let train: WatchTrain
    let trial: TrialRecordFile
    let wire = ScriptedWire(), pad = ScriptedWire()
    /// Whether a workout with this mark, or with none, is of this Watch's player.
    var isThisPlayers: (String?) -> Bool = { _ in true }
    private(set) var haptics: [WatchOutcomeHaptic] = []
    private var sleeps: [UUID: (until: Date, wake: CheckedContinuation<Void, any Error>)] = [:]
    private var revision = 0
    static let id = "5c0e7a52-0000-4000-8000-00000000b001"

    init(hasWire: Bool = false) {
        train = practice.make()
        trial = TrialRecordFile(directory: FileManager.default.temporaryDirectory.appendingPathComponent("beside-" + UUID().uuidString, isDirectory: true))
        train.lend(session, .init(
            now: { [weak self] in self?.practice.now ?? Date() },
            sleep: { [weak self] in try await self?.sleep($0) },
            isThisPlayers: { [weak self] in self?.isThisPlayers($0) ?? true },
            haptic: { [weak self] in self?.haptics.append($0) },
            trial: trial, wire: hasWire ? wire : nil, pad: pad))
    }

    var now: Date { practice.now }
    var helper: WatchBesideSession { train.beside! }

    /// Each sleeper has a name of its own, because the helper sets its clock again and again for one instant.
    private func sleep(_ duration: Duration) async throws {
        let id = UUID(), until = now.addingTimeInterval(duration / .seconds(1))
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (wake: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled { wake.resume(throwing: CancellationError()) } else { sleeps[id] = (until, wake) }
            }
        } onCancel: {
            Task { @MainActor in self.sleeps.removeValue(forKey: id)?.wake.resume(throwing: CancellationError()) }
        }
    }

    func settle() async { for _ in 0..<60 { await Task.yield() } }

    func pass(_ seconds: TimeInterval) async {
        await settle()
        await practice.pass(seconds)
        let due = sleeps.filter { $0.value.until <= now }
        for id in due.keys { sleeps[id] = nil }
        for sleeper in due.values { sleeper.wake.resume() }
        await settle()
    }

    /// The iPhone says how its workout stands.
    func hear(id: String = HelpingBench.id, rest: BesideState.Rest? = nil, records: Int = 0, overtakes: Int = 0, overtaken: Int? = nil, ended: Bool = false,
              player: String? = nil) {
        revision += 1
        session.hear(BesideState(workoutID: id, revision: revision, kind: .lift, startedAt: WatchTrainPractice.instant, rest: rest, next: "Bench Press",
                                 records: records, overtakes: overtakes, overtaken: overtaken, ended: ended, player: player))
    }

    func helping() async throws {
        let isHelping = await helper.asked(nil)
        try #require(isHelping)
        hear()
        await settle()
    }

    func beat(_ beats: Int) async {
        session.latest = WatchPulse(beatsPerMinute: beats, at: now)
        await settle()
    }

    var pulses: [BesidePulse] { session.told.compactMap { BesidePulse($0) } }
}

@MainActor
@Suite("The Watch helps with a workout on the iPhone")
struct WatchBesideSessionTests {
    // MARK: - It leaves nothing behind

    @Test("Saved or discarded on the iPhone, it throws its session away once and saves nothing")
    func ended() async throws {
        let bench = HelpingBench()
        try await bench.helping()
        #expect(bench.helper.isHelping && bench.session.discarded == 0)
        bench.hear(ended: true)
        bench.hear(ended: true)
        await bench.settle()
        #expect(!bench.helper.isHelping && bench.helper.state == nil)
        #expect(bench.session.discarded == 1 && bench.session.finished == 0)
    }

    @Test("An iPhone that has no workout lets it go")
    func nothing() async throws {
        let bench = HelpingBench()
        _ = await bench.helper.asked(nil)
        bench.session.hear(.nothing(at: bench.now))
        await bench.settle()
        #expect(!bench.helper.isHelping && bench.session.discarded == 1 && bench.session.finished == 0)
    }

    @Test("Fourteen minutes and 59 seconds without a word are a long set. Fifteen minutes are the end")
    func silence() async throws {
        let bench = HelpingBench()
        try await bench.helping()
        await bench.pass(899)
        #expect(bench.helper.isHelping && bench.session.discarded == 0)
        await bench.pass(1.1)
        #expect(!bench.helper.isHelping && bench.session.discarded == 1 && bench.session.finished == 0)
        await bench.pass(3_600)
        #expect(bench.session.discarded == 1)
    }

    @Test("A session that fails, or that another app takes, is thrown away once", arguments: [WatchSessionState.failed, .takenByAnotherApp])
    func sessionLost(state: WatchSessionState) async throws {
        let bench = HelpingBench()
        try await bench.helping()
        bench.session.state = state
        await bench.settle()
        #expect(!bench.helper.isHelping && bench.session.discarded == 1 && bench.session.finished == 0)
    }

    @Test("One that cannot be shown to the iPhone is thrown away, and so is one that Health refuses")
    func neverBegan() async {
        let unheard = HelpingBench()
        unheard.session.cannotMirror = true
        let wasHeard = await unheard.helper.asked(nil)
        await unheard.settle()
        #expect(!wasHeard && !unheard.helper.isHelping && unheard.session.discarded == 1 && unheard.session.finished == 0)

        let refused = HelpingBench()
        refused.session.isRefused = true
        let wasAllowed = await refused.helper.asked(nil)
        await refused.settle()
        #expect(!wasAllowed && !refused.helper.isHelping && refused.session.mirrored == 0)
        #expect(refused.session.discarded == 1 && refused.session.finished == 0)
    }

    @Test("Health's question is open for two minutes: once it is answered the iPhone is found, and the heart has its thirty seconds from then")
    func slowQuestion() async throws {
        let bench = HelpingBench()
        bench.session.whileAsked = { await bench.pass(120) }
        try await bench.helping()
        #expect(bench.session.mirrored == 1 && bench.helper.state?.workoutID == HelpingBench.id)
        #expect(!bench.helper.heartIsMissing(at: bench.now + 29) && bench.helper.heartIsMissing(at: bench.now + 30))
    }

    @Test("Apple never says whether the iPhone has the session: the Watch looks again, and goes by itself if it hears nothing")
    func silentMirror() async throws {
        let bench = HelpingBench()
        bench.session.mirrorIsSilent = true
        let asking = Task { await bench.helper.asked(nil) }
        defer { asking.cancel() }
        for _ in 0..<400 where bench.session.mirrored == 0 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(bench.helper.isHelping && bench.session.mirrored == 1)
        await bench.pass(15.1)
        #expect(bench.session.mirrored == 2)
        await bench.pass(885)
        #expect(!bench.helper.isHelping && bench.session.discarded == 1 && bench.session.finished == 0)
    }

    @Test("Closed in the middle, the app opens again and throws away what was left. It does not touch a workout of the player's own")
    func appClosed() async throws {
        let bench = HelpingBench()
        await bench.train.becameActive()
        bench.session.hasHelper = true
        await bench.train.throwAwayHelper()
        #expect(bench.session.discarded == 1 && bench.session.finished == 0)

        await bench.train.start("push-a")
        try #require(bench.train.workout != nil)
        bench.session.hasHelper = true
        await bench.train.throwAwayHelper()
        #expect(bench.session.discarded == 1 && bench.practice.session.discarded == 0)
    }

    @Test("It keeps no workout, sends none, and writes no heart rate down")
    func keepsNothing() async throws {
        let bench = HelpingBench()
        await bench.train.becameActive()
        try await bench.helping()
        await bench.beat(137)
        await bench.pass(5)
        #expect(bench.train.store.unsent.isEmpty && bench.train.run?.live.unsent.isEmpty == true && !bench.train.isBusy)
        bench.hear(ended: true)
        await bench.settle()
        #expect(bench.train.store.unsent.isEmpty && bench.train.run?.live.unsent.isEmpty == true && bench.practice.sent.isEmpty)
        #expect(bench.practice.session.started.isEmpty && bench.practice.session.finished == 0)
        let written = try String(contentsOf: bench.trial.url, encoding: .utf8)
        let said = written.split(separator: "\n").filter { $0.contains("link") }
        #expect(said.count == 2 && !said.contains { $0.contains("137") } && !written.contains("heart"))
    }

    // MARK: - The player's own workout comes first

    @Test("With a workout of its own the Watch does not help, and begins nothing")
    func ownWorkout() async throws {
        let bench = HelpingBench()
        await bench.train.becameActive()
        await bench.train.start("push-a")
        try #require(bench.train.workout != nil)
        await bench.settle()
        let isHelping = await bench.helper.asked(nil)
        #expect(!isHelping && bench.session.helped.isEmpty && bench.session.mirrored == 0 && bench.session.discarded == 0)
        #expect(bench.practice.session.state == .running && bench.practice.session.discarded == 0)
    }

    @Test("Asked by an iPhone that somebody else plays on, it begins nothing")
    func somebodyElsesPhone() async {
        let bench = HelpingBench()
        bench.isThisPlayers = { _ in false }
        let isHelping = await bench.helper.asked(nil)
        #expect(!isHelping && bench.session.helped.isEmpty && bench.session.mirrored == 0 && bench.session.discarded == 0)
    }

    @Test("A workout that says it is somebody else's is let go, unfelt and unseen, and no heartbeat goes out for it")
    func somebodyElsesWorkout() async throws {
        let bench = HelpingBench()
        // The iPhone has changed hands since it last told the Watch who plays on it.
        bench.isThisPlayers = { $0 != "friend" }
        let isHelping = await bench.helper.asked(nil)
        try #require(isHelping)
        await bench.beat(120)
        bench.hear(records: 1, player: "friend")
        await bench.settle()
        #expect(!bench.helper.isHelping && bench.helper.state == nil && bench.session.discarded == 1 && bench.session.finished == 0)
        #expect(bench.pulses.isEmpty && bench.haptics.isEmpty)
    }

    @Test("Asked as the app opens, it finds the workout on the disk first")
    func ownWorkoutOnDisk() async throws {
        let bench = HelpingBench()
        await bench.train.becameActive()
        await bench.train.start("push-a")
        try #require(bench.train.workout != nil)
        bench.practice.session.state = .idle
        let opened = bench.practice.make(), session = ScriptedWatchSession()
        opened.lend(session, .init())
        let isHelping = await opened.beside?.asked(nil)
        #expect(isHelping == false && session.helped.isEmpty)
        #expect(opened.workout != nil)
    }

    @Test("START on the Watch lets the helper go before the player's session begins")
    func ownStart() async throws {
        let bench = HelpingBench()
        await bench.train.becameActive()
        try await bench.helping()
        await bench.train.start("push-a")
        await bench.settle()
        #expect(!bench.helper.isHelping && bench.session.discarded == 1 && bench.session.finished == 0)
        #expect(bench.practice.session.started.count == 1 && bench.practice.session.state == .running)
    }

    @Test("Asked again, it begins afresh for the workout of now")
    func askedAgain() async throws {
        let bench = HelpingBench()
        try await bench.helping()
        let isHelping = await bench.helper.asked(WorkoutRecordingKind(activity: .running, isIndoor: false))
        #expect(isHelping && bench.session.discarded == 1 && bench.helper.state == nil)
        #expect(bench.session.helped == [nil, WorkoutRecordingKind(activity: .running, isIndoor: false)])
        bench.hear(id: "another")
        #expect(bench.helper.state?.workoutID == "another")
    }

    // MARK: - The wrist

    @Test("Rest is set and the iPhone goes out of reach: the wrist is tapped once, as rest ends")
    func restWithoutLink() async throws {
        let bench = HelpingBench()
        try await bench.helping()
        bench.hear(rest: .init(startedAt: bench.now, endsAt: bench.now + 90))
        bench.session.loseLink()
        #expect(bench.helper.lostAt == bench.now && bench.helper.isHelping)
        await bench.pass(89)
        #expect(bench.haptics.isEmpty)
        await bench.pass(1.1)
        #expect(bench.haptics == [.restOver])
        bench.helper.tick(now: bench.now)
        await bench.pass(30)
        #expect(bench.haptics == [.restOver])
        let written = try String(contentsOf: bench.trial.url, encoding: .utf8)
        #expect(written.contains("rest over tap 0"))
    }

    @Test("Fifteen seconds more move the tap, and a rest that is skipped has none")
    func restChanged() async throws {
        let bench = HelpingBench()
        try await bench.helping()
        let began = bench.now
        bench.hear(rest: .init(startedAt: began, endsAt: began + 60))
        bench.hear(rest: .init(startedAt: began, endsAt: began + 75))
        await bench.pass(61)
        #expect(bench.haptics.isEmpty)
        await bench.pass(14.1)
        #expect(bench.haptics == [.restOver])
        bench.hear(rest: .init(startedAt: bench.now, endsAt: bench.now + 60))
        bench.hear()
        await bench.pass(61)
        #expect(bench.haptics == [.restOver])
    }

    @Test("A rest that was over long before the Watch heard of it taps nobody")
    func restLongOver() async throws {
        let bench = HelpingBench()
        try await bench.helping()
        bench.hear(rest: .init(startedAt: bench.now - 90, endsAt: bench.now - 10))
        await bench.settle()
        #expect(bench.haptics.isEmpty)
    }

    @Test("The iPhone's own notice of a rest is silent here only where this Watch taps for that rest")
    func iPhonesNotice() async throws {
        let bench = HelpingBench()
        await bench.train.becameActive()
        // Not helping, or helping and out of reach since before the rest: the notice is the only word of it.
        #expect(!bench.train.taps(for: RestAlert.category, at: bench.now))
        try await bench.helping()
        #expect(!bench.train.taps(for: RestAlert.category, at: bench.now))
        bench.hear(rest: .init(startedAt: bench.now, endsAt: bench.now + 60))
        await bench.pass(60.1)
        #expect(bench.haptics == [.restOver] && bench.train.taps(for: RestAlert.category, at: bench.now))
        // It never hears how long a run was to be.
        #expect(!bench.train.taps(for: TimeAlert.category, at: bench.now))
    }

    @Test("A record, going past and being passed are each felt once, and those from before it joined are not")
    func records() async throws {
        let bench = HelpingBench()
        _ = await bench.helper.asked(nil)
        bench.hear(records: 3, overtakes: 1)
        #expect(bench.haptics.isEmpty)
        bench.hear(records: 4, overtakes: 1)
        bench.hear(records: 4, overtakes: 3)
        #expect(bench.haptics == [.record, .overtake])
        bench.hear(records: 4, overtakes: 3, overtaken: 90)
        #expect(bench.haptics == [.record, .overtake, .overtaken])
    }

    @Test("The black boat joins once, a pass of both boats taps once, and the finish outlasts the pause")
    func rival() async throws {
        let bench = HelpingBench()
        _ = await bench.helper.asked(WorkoutRecordingKind(activity: .rowing, isIndoor: true))
        let start = bench.now - 625
        func say(_ revision: Int, _ rival: RowRivalInstant?, overtakes: Int = 0) {
            let ghost = bench.now.timeIntervalSince(start) * 4
            let metres = rival.map { $0.metres + $0.gap } ?? ghost
            let race = BesideState.Race(plannedMetres: 5_000, metresPerSecond: 4, ghostName: RaceWords.lastTime, ghostMetres: ghost, rival: rival)
            bench.session.hear(BesideState(workoutID: HelpingBench.id, revision: revision, kind: .row, startedAt: start,
                                           metres: metres, overtakes: overtakes, race: race))
        }
        say(1, nil)
        let joined = RowRivalInstant(metres: 2_500, gap: 0, metresPerSecond: 4.2, joinedFor: 0)
        say(2, joined)
        say(3, joined)
        #expect(bench.haptics == [.rivalJoined])
        await bench.pass(10)
        let passed = RowRivalInstant(metres: 2_542, gap: 2, metresPerSecond: 4.2, joinedFor: 10, passedFor: 0)
        say(4, passed, overtakes: 1)
        say(5, passed, overtakes: 1)
        say(2, joined)
        #expect(bench.haptics == [.rivalJoined, .overtake])
        guard case .rival(let rival) = WatchBesideRiver.Moment.now(bench.helper, at: bench.now) else {
            Issue.record("The ghost's pass hid the rival's pass")
            return
        }
        #expect(rival.gap == 2)
        await bench.pass(581)
        let result = RowRivalResult(yourSeconds: 1_216, rivalSeconds: 1_220)
        let finish = BesideState(workoutID: HelpingBench.id, revision: 6, kind: .row, startedAt: start, pausedAt: bench.now, metres: 5_000, rivalResult: result)
        bench.session.hear(finish)
        #expect(WatchBesideRiver.Moment.now(bench.helper, at: bench.now) == .finish(result))
        bench.session.hear(finish.numbered(7).over)
        #expect(!bench.helper.isHelping && bench.session.finished == 0)
    }

    @Test("Only a linked win whose receipt has settled returns the exact item once", arguments: [false, true])
    func rowReturn(onPad: Bool) async throws {
        let suite = "row-return." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let id = try #require(UUID(uuidString: HelpingBench.id))
        let bench = HelpingBench(hasWire: true)
        let owner = ReadRequestIdentity(scope: "wrist", configurationVersion: 1)
        var reads = 0
        let returns = WatchRowReturns(defaults: defaults, sleep: { _ in }, identity: { owner }, read: { requested in
            #expect(requested == id)
            reads += 1
            if reads == 1 { throw SkillsAPIError.transport }
            if reads == 2 { return RivalRowReceipt(runID: id, settled: false) }
            return RivalRowReceipt(runID: id, settled: true, itemID: "stoker_gauntlets")
        })
        bench.helper.rowReturns = returns
        let active = await bench.helper.asked(.init(activity: .rowing, isIndoor: true), byPad: onPad)
        try #require(active)
        let result = RowRivalResult(yourSeconds: 1324, rivalSeconds: 1328)
        let finish = BesideState(workoutID: HelpingBench.id, revision: 1, kind: .row, startedAt: bench.now - 1324,
                                 pausedAt: bench.now, metres: 5000, rivalResult: result, row: .init(phase: .finish, canReceiveDrop: true))
        func hear(_ state: BesideState) {
            if onPad { bench.pad.say(state) } else { bench.session.hear(state) }
        }
        hear(finish)
        await bench.settle()
        #expect(returns.drop == nil && reads == 0)
        hear(finish.numbered(2).over)
        await bench.settle()
        let drop = try #require(returns.drop)
        #expect(reads == 3 && drop.runID == id && drop.item.assetName == "Item_stoker_gauntlets")
        returns.dismiss(drop)
        returns.observe(finish)
        await returns.check()?.value
        #expect(returns.drop == nil && reads == 3)
    }

    @Test("A late receipt cannot cross players and the original player can retry after relaunch")
    func rowReturnIsolation() async throws {
        let suite = "row-return." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let id = UUID()
        let one = ReadRequestIdentity(scope: "one", configurationVersion: 1)
        let two = ReadRequestIdentity(scope: "two", configurationVersion: 2)
        var owner = one
        let finish = BesideState(workoutID: id.uuidString, kind: .row, startedAt: .now,
                                 rivalResult: .init(yourSeconds: 100, rivalSeconds: 104), row: .init(phase: .finish, canReceiveDrop: true))
        let late = WatchRowReturns(defaults: defaults, identity: { owner }, read: { requested in
            owner = two
            return RivalRowReceipt(runID: requested, settled: true, itemID: "stoker_gauntlets")
        })
        late.observe(finish)
        await late.check()?.value
        #expect(late.drop == nil && late.check() == nil)
        let fresh = WatchRowReturns(defaults: defaults, identity: { one }, read: { requested in
            RivalRowReceipt(runID: requested, settled: true, itemID: "stoker_gauntlets")
        })
        await fresh.check()?.value
        #expect(fresh.drop?.runID == id)
    }

    @Test("An ordinary race is silent and a settled no-drop stops further reads")
    func rowReturnSilent() async throws {
        let suite = "row-return." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var reads = 0
        let store = WatchRowReturns(defaults: defaults, sleep: { _ in }, identity: { .init(scope: "one", configurationVersion: 1) },
                                    read: { id in reads += 1; return RivalRowReceipt(runID: id, settled: true) })
        func row(_ won: Bool, enabled: Bool?) -> BesideState {
            BesideState(workoutID: UUID().uuidString, kind: .row, startedAt: .now,
                        rivalResult: .init(yourSeconds: 1200, rivalSeconds: won ? 1204 : 1196),
                        row: .init(phase: .finish, canReceiveDrop: enabled))
        }
        store.observe(row(true, enabled: nil))
        store.observe(row(false, enabled: true))
        await store.check()?.value
        #expect(reads == 0)
        store.observe(row(true, enabled: true))
        await store.check()?.value
        await store.check()?.value
        #expect(reads == 1 && store.drop == nil)
    }

    @Test("A row is controlled on the recording device. A stale confirmation cannot discard a later finish", arguments: [false, true])
    func rowingControls(onPad: Bool) async throws {
        let bench = HelpingBench(hasWire: true)
        let active = await bench.helper.asked(.init(activity: .rowing, isIndoor: true), byPad: onPad)
        try #require(active)
        let start = bench.now - 1_324
        func hear(_ state: BesideState) {
            if onPad { bench.pad.say(state) } else { bench.session.hear(state) }
        }
        let live = BesideState(workoutID: HelpingBench.id, revision: 1, kind: .row, startedAt: start, metres: 5_000,
                               row: .init(phase: .live, rowerConnected: true))
        hear(live)
        bench.helper.requestRow(.finish, for: live)
        await bench.settle()
        #expect(bench.helper.state?.row?.phase == .live)

        let first = BesideState(workoutID: HelpingBench.id, revision: 2, kind: .row, startedAt: start, pausedAt: bench.now, metres: 5_000,
                                row: .init(phase: .finish, xpWaiting: 24_208))
        hear(first)
        await bench.pass(1)
        let next = BesideState(workoutID: HelpingBench.id, revision: 3, kind: .row, startedAt: start, pausedAt: bench.now, metres: 5_003,
                               row: .init(phase: .finish, xpWaiting: 24_221))
        hear(next)
        bench.helper.requestRow(.discard, for: first)
        bench.helper.requestRow(.save, for: next)
        await bench.settle()
        let messages = onPad ? bench.pad.told : bench.session.told
        #expect(messages.compactMap { BesideRowCommand($0)?.action } == [.finish, .save])
        #expect(bench.wire.told.isEmpty && bench.session.finished == 0)
        #expect(bench.helper.isHelping)
        hear(next.numbered(4).over)
        await bench.settle()
        #expect(!bench.helper.isHelping && bench.session.discarded == 1)
    }

    // MARK: - The heart

    @Test("The heart is told once a second at most, and not before there is a workout to tell it for")
    func pulses() async throws {
        let bench = HelpingBench()
        _ = await bench.helper.asked(nil)
        await bench.beat(118)
        #expect(bench.session.told.isEmpty)
        bench.hear()
        await bench.settle()
        #expect(bench.pulses.map(\.beatsPerMinute) == [118] && bench.pulses.first?.workoutID == HelpingBench.id)
        await bench.beat(119)
        #expect(bench.session.told.count == 1)
        await bench.pass(1)
        await bench.beat(120)
        #expect(bench.pulses.map(\.beatsPerMinute) == [118, 120] && bench.helper.pulse(at: bench.now) == 120)
        await bench.pass(11)
        #expect(bench.helper.pulse(at: bench.now) == nil)
    }

    @Test("The five zones add up to the clock, and a Watch that came late counts from when it came", arguments: [0.0, 600.0])
    func zones(late: Double) async throws {
        let bench = HelpingBench()
        bench.practice.heartReference = WatchHeartReference(maximum: 180, resting: 55)
        _ = await bench.helper.asked(WorkoutRecordingKind(activity: .rowing, isIndoor: true))
        bench.session.hear(BesideState(workoutID: HelpingBench.id, kind: .row, startedAt: bench.now - late, metres: 400, race: .init(metresPerSecond: 4)))
        await bench.settle()
        for beats in [106, 134, 147, 158] {
            await bench.beat(beats)
            await bench.pass(20)
        }
        let seconds = bench.helper.zoneSeconds(at: bench.now), clock = try #require(bench.helper.state).activeSeconds(at: bench.now)
        #expect(clock == late + 80 && abs(seconds.reduce(0, +) - 80) < 0.01)
        // Each heart rate's time is in its own zone, not in the one before it.
        #expect(seconds.map { $0.rounded() } == [20, 20, 20, 20, 0])
        #expect(bench.helper.road.instant(at: bench.now)?.you == 412)
        bench.hear(ended: true)
        #expect(bench.helper.road.instant(at: bench.now) == nil)
    }

    @Test("A direct iPad row keeps the shorter current zone lit and the controls one swipe away")
    func rowZonePage() async throws {
        let bench = HelpingBench()
        bench.practice.heartReference = WatchHeartReference(maximum: 180, resting: 55)
        let began = await bench.helper.asked(.init(activity: .rowing, isIndoor: true), byPad: true)
        try #require(began)
        let state = BesideState(workoutID: HelpingBench.id, revision: 1, kind: .row, startedAt: bench.now, metres: 400,
                                race: .init(metresPerSecond: 4), row: .init(phase: .live, rowerConnected: true))
        bench.pad.say(state)
        let face = bench.train.besideFace
        face.follow(bench.helper.state, pulse: nil, now: bench.now)
        await bench.beat(147)
        await bench.pass(20)
        face.swipeRow(CGSize(width: 2, height: -50))
        await bench.beat(158)
        await bench.pass(4)
        let beats = try #require(bench.helper.pulse(at: bench.now))
        let current = bench.train.run?.live.zone(of: Double(beats))
        let page = try #require(RunNumbers(state, now: bench.now, beats: beats, zone: current, zoneSeconds: bench.helper.zoneSeconds(at: bench.now)))
        #expect(face.rowPage == .zones)
        #expect(page.zones.map(\.time) == ["0:00", "0:00", "0:20", "0:04", "0:00"])
        #expect(page.zones.first(where: \.isNow)?.number == 4)
        face.swipeRow(CGSize(width: 60, height: 2))
        #expect(face.rowPage == .controls)
        face.swipeRow(CGSize(width: -60, height: 2))
        face.swipeRow(CGSize(width: -60, height: 2))
        #expect(face.rowPage == .numbers)
        face.turnRowPage(forward: true)
        #expect(face.rowPage == .zones)
        face.swipeRow(CGSize(width: 0, height: 45))
        #expect(face.rowPage == .river)
        bench.pad.say(state.over.numbered(2))
        await bench.settle()
    }

    @Test("A beat that is handed over late begins its zone at its own second")
    func lateBeat() async throws {
        let bench = HelpingBench()
        try await bench.helping()
        await bench.beat(110)
        await bench.pass(20)
        bench.session.latest = WatchPulse(beatsPerMinute: 170, at: bench.now)
        bench.practice.now += 40
        await bench.settle()
        #expect(bench.helper.zoneSeconds(at: bench.now) == [20, 0, 0, 40, 0])
    }

    @Test("With no leave to read the heart it helps all the same: clock, rest, and the word that there is none")
    func noHeart() async throws {
        let bench = HelpingBench()
        try await bench.helping()
        bench.hear(rest: .init(startedAt: bench.now, endsAt: bench.now + 90))
        #expect(!bench.helper.heartIsMissing(at: bench.now + 29))
        #expect(bench.helper.heartIsMissing(at: bench.now + 30))
        #expect(bench.helper.state?.rest != nil && bench.helper.state?.activeSeconds(at: bench.now + 30) == 30)
        await bench.beat(118)
        #expect(!bench.helper.heartIsMissing(at: bench.now + 60))
    }

    // MARK: - The link

    @Test("Out of reach it looks for the iPhone every fifteen seconds, and is back once it is heard")
    func comesBack() async throws {
        let bench = HelpingBench()
        try await bench.helping()
        #expect(bench.session.mirrored == 1)
        bench.session.loseLink()
        await bench.pass(15.1)
        #expect(bench.session.mirrored == 2 && bench.helper.lostAt != nil)
        await bench.pass(15.1)
        #expect(bench.session.mirrored == 3)
        bench.hear()
        #expect(bench.helper.lostAt == nil)
        await bench.pass(60)
        #expect(bench.session.mirrored == 3 && bench.helper.isHelping && bench.session.discarded == 0)
    }

    @Test("What Apple's configuration says of a workout comes back as it was sent")
    func configurations() {
        let kinds: [WorkoutRecordingKind?] = [
            nil, WorkoutRecordingKind(activity: .running, isIndoor: false), WorkoutRecordingKind(activity: .walking, isIndoor: true), WorkoutRecordingKind(activity: .rowing, isIndoor: true),
            WorkoutRecordingKind(activity: .cycling, isIndoor: false), WorkoutRecordingKind(activity: .cycling, isIndoor: true),
        ]
        for kind in kinds { #expect(WorkoutConfiguration.kind(WorkoutConfiguration.make(kind)) == kind) }
        let row = HKWorkoutConfiguration()
        (row.activityType, row.locationType) = (.rowing, .outdoor)
        #expect(WorkoutConfiguration.kind(row) == WorkoutRecordingKind(activity: .rowing, isIndoor: true))
    }

    // MARK: - The other way to the iPhone

    @Test("A Watch that hears nothing asks the other way after three seconds, and then the heart goes back by it")
    func otherWay() async throws {
        let bench = HelpingBench(hasWire: true)
        let isHelping = await bench.helper.asked(.init(activity: .rowing, isIndoor: true))
        #expect(isHelping && bench.helper.activity == .rowing)
        await bench.pass(2)
        #expect(bench.wire.told.isEmpty)
        await bench.pass(1.5)
        #expect(bench.wire.told == [BesideState.hello])
        bench.wire.say(BesideState(workoutID: HelpingBench.id, revision: 1, kind: .row, startedAt: bench.now, metres: 12, race: .init(plannedMetres: 5_000, metresPerSecond: 4)))
        await bench.settle()
        #expect(bench.helper.state?.metres == 12 && bench.helper.road.share(at: bench.now) != nil)
        await bench.beat(131)
        await bench.settle()
        #expect(bench.wire.told.compactMap(BesidePulse.init).map(\.beatsPerMinute) == [131])
    }

    @Test("While Apple's session is heard, the other way is left alone")
    func otherWayUnused() async throws {
        let bench = HelpingBench(hasWire: true)
        try await bench.helping()
        for _ in 0..<5 { await bench.pass(2) }
        #expect(bench.wire.told.isEmpty)
    }

    @Test("For an iPad it needs nothing of the iPhone, which can neither take it away nor end it. The heart goes to the iPad")
    func helpsAnIPad() async throws {
        let bench = HelpingBench(hasWire: true)
        // This Watch's iPhone may be somebody else's.
        bench.isThisPlayers = { _ in false }
        let helps = await bench.helper.asked(.init(activity: .rowing, isIndoor: true), byPad: true)
        #expect(helps && bench.helper.helpsPad)
        bench.pad.say(BesideState(workoutID: "a-row", revision: 1, kind: .row, startedAt: bench.now, metres: 40))
        #expect(bench.helper.state?.metres == 40)
        await bench.beat(141)
        #expect(bench.pad.told.compactMap { BesidePulse($0)?.beatsPerMinute } == [141] && bench.pulses.isEmpty)
        let taken = await bench.helper.asked(nil)
        bench.wire.say(.nothing(at: bench.now))
        #expect(!taken && bench.helper.isHelping)
        bench.pad.say(BesideState(workoutID: "a-row", revision: 2, kind: .row, startedAt: bench.now, ended: true))
        await bench.settle()
        #expect(!bench.helper.isHelping && bench.session.discarded == 1)
    }
}
