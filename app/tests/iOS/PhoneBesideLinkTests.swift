import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// A Watch as Apple gives it to an iPhone.
@MainActor
private final class ScriptedWatch: WatchCalling {
    var hasWatch: Bool? = true
    var refuses = false
    private(set) var opened: [WorkoutRecordingKind?] = []
    let sessions: AsyncStream<any SharedWatchSession>
    private let voice: AsyncStream<any SharedWatchSession>.Continuation

    init() {
        let (sessions, voice) = AsyncStream.makeStream(of: (any SharedWatchSession).self)
        self.sessions = sessions
        self.voice = voice
    }

    func open(_ kind: WorkoutRecordingKind?) async throws {
        opened.append(kind)
        if refuses { throw CancellationError() }
    }

    func show(_ session: some SharedWatchSession & Sendable) { voice.yield(session) }
}

@MainActor
private final class ScriptedSharedSession: SharedWatchSession {
    let events: AsyncStream<SharedWatchEvent>
    private let voice: AsyncStream<SharedWatchEvent>.Continuation
    var fails = false
    /// Apple says neither that a message went nor that it did not.
    var isSilent = false
    private(set) var ends = 0
    private(set) var sent: [BesideState] = []

    init() {
        let (events, voice) = AsyncStream.makeStream(of: SharedWatchEvent.self)
        self.events = events
        self.voice = voice
    }

    func send(_ data: Data) async throws {
        if fails { throw CancellationError() }
        if isSilent { return try await Task.sleep(for: .seconds(86_400)) }
        if let state = BesideState(data) { sent.append(state) }
    }

    func end() { ends += 1 }

    func beat(_ beats: Int, id: String, at: Date) {
        if let data = BesidePulse(workoutID: id, beatsPerMinute: beats, at: at).data { voice.yield(.heard(data)) }
    }

    func lose() { voice.yield(.lost) }
}

/// An iPhone with a clock that the test moves.
@MainActor
private final class AskingBench {
    let watch = ScriptedWatch()
    var now = PanelBench.six + 600
    var standing = WorkoutInHand.Standing.none
    /// The mark of whoever plays on this iPhone.
    var player: String?
    let trial = TrialRecordFile(directory: FileManager.default.temporaryDirectory.appendingPathComponent("link-" + UUID().uuidString, isDirectory: true))
    private var sleeps: [UUID: (until: Date, wake: CheckedContinuation<Void, any Error>)] = [:]
    static let id = "5c0e7a52-0000-4000-8000-00000000c001"

    /// A new process has a new one.
    func open() -> PhoneBesideLink {
        PhoneBesideLink(watch: watch, services: .init(
            now: { self.now }, sleep: { try await self.sleep($0) }, standing: { self.standing }, player: { self.player }, trial: trial))
    }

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

    private(set) var heard: [Double] = []
    func listen(to source: any HeartRateSource) {
        let readings = source.readings()
        Task { for await reading in readings { heard.append(reading.beats) } }
    }

    func settle() async { for _ in 0..<60 { await Task.yield() } }

    func pass(_ seconds: TimeInterval) async {
        await settle()
        now += seconds
        let due = sleeps.filter { $0.value.until <= now }
        for id in due.keys { sleeps[id] = nil }
        for sleeper in due.values { sleeper.wake.resume() }
        await settle()
    }

    func lift(_ id: String = AskingBench.id, records: Int = 0, rest: BesideState.Rest? = nil) -> BesideState {
        BesideState(workoutID: id, kind: .lift, startedAt: PanelBench.six, rest: rest, next: "Press", records: records)
    }

    /// Asked, answered, and told how the workout stands.
    func helping(_ link: PhoneBesideLink) async -> ScriptedSharedSession {
        standing = .going(lift())
        await link.ask(lift())
        return await shown()
    }

    func shown(fails: Bool = false) async -> ScriptedSharedSession {
        let session = ScriptedSharedSession()
        session.fails = fails
        watch.show(session)
        await settle()
        return session
    }
}

@Suite("The iPhone asks the Watch to help")
@MainActor
struct PhoneBesideLinkTests {
    // MARK: - Asking

    @Test("With no Watch, one without Ironroad, or nothing known of either, it asks nobody", arguments: [false, nil] as [Bool?])
    func noWatch(hasWatch: Bool?) async {
        let bench = AskingBench(), link = bench.open()
        bench.watch.hasWatch = hasWatch
        await link.ask(bench.lift())
        await bench.pass(11)
        #expect(bench.watch.opened.isEmpty && link.state == .none)
    }

    @Test("Ten seconds with no answer is no Watch, and so is one that will not open")
    func noAnswer() async {
        let bench = AskingBench(), link = bench.open()
        bench.standing = .going(bench.lift())
        await link.ask(bench.lift())
        #expect(link.state == .asking)
        await bench.pass(9.9)
        #expect(link.state == .asking)
        await bench.pass(0.2)
        #expect(link.state == .none && link.latest == nil)
        // It was only slow, and is welcome still.
        let session = await bench.shown()
        #expect(link.state == .helping && session.sent.count == 1)

        let refused = AskingBench(), other = refused.open()
        refused.watch.refuses = true
        await other.ask(refused.lift())
        #expect(other.state == .none && refused.watch.opened.count == 1)
    }

    @Test("Two STARTs in a second ask once, and the Watch is told what the workout is")
    func asksOnce() async {
        let bench = AskingBench(), link = bench.open()
        let ride = BesideState(workoutID: AskingBench.id, kind: .ride, isIndoor: false, startedAt: PanelBench.six)
        bench.standing = .going(ride)
        await link.ask(ride)
        await link.ask(ride)
        #expect(bench.watch.opened == [WorkoutRecordingKind(activity: .cycling, isIndoor: false)])
        _ = await bench.shown()
        await link.ask(ride)
        #expect(bench.watch.opened.count == 1 && link.state == .helping)
    }

    @Test("Every message says whose workout it is, for a Watch that is signed in as somebody else")
    func saysWhose() async {
        let bench = AskingBench(), link = bench.open()
        bench.player = "friend"
        let session = await bench.helping(link)
        await bench.pass(1.1)
        await link.send(bench.lift(records: 1))
        await bench.settle()
        #expect(session.sent.map(\.records) == [0, 1] && session.sent.allSatisfy { $0.player == "friend" })
        #expect(link.state == .helping)
    }

    // MARK: - The heart

    @Test("A reading is shown by when it was taken, and not by when it came")
    func oldPulse() async {
        let bench = AskingBench(), link = bench.open()
        let session = await bench.helping(link)
        session.beat(118, id: AskingBench.id, at: bench.now - 11)
        await bench.settle()
        #expect(link.latest == nil && link.heart(at: bench.now) == nil)
        session.beat(119, id: AskingBench.id, at: bench.now - 4)
        await bench.settle()
        #expect(link.heart(at: bench.now)?.beats == 119)
        #expect(link.heart(at: bench.now + 6)?.beats == 119 && link.heart(at: bench.now + 6.1) == nil)
        // A Watch whose clock is ahead.
        session.beat(120, id: AskingBench.id, at: bench.now + 60)
        await bench.settle()
        #expect(link.heart(at: bench.now)?.beats == 120 && link.heart(at: bench.now + 10.1) == nil)
    }

    @Test("A reading for another workout, or another device's, is dropped")
    func anotherWorkout() async {
        let bench = AskingBench(), link = bench.open()
        let session = await bench.helping(link)
        session.beat(150, id: "another", at: bench.now)
        await bench.settle()
        #expect(link.latest == nil)
        await link.end(bench.lift())
        session.beat(151, id: AskingBench.id, at: bench.now)
        await bench.settle()
        #expect(link.latest == nil && link.state == .none)
    }

    @Test("Out of reach the last number stays until it is ten seconds old, and the Watch may come back")
    func disconnected() async {
        let bench = AskingBench(), link = bench.open()
        let session = await bench.helping(link)
        session.beat(121, id: AskingBench.id, at: bench.now)
        session.lose()
        await bench.settle()
        #expect(link.state == .lost && link.heart(at: bench.now + 10)?.beats == 121 && link.heart(at: bench.now + 10.1) == nil)
        await bench.pass(20)
        let again = await bench.shown()
        #expect(link.state == .helping && again.sent.count == 1 && bench.watch.opened.count == 1)
        again.beat(122, id: AskingBench.id, at: bench.now)
        await bench.settle()
        #expect(link.heart(at: bench.now)?.beats == 122)
    }

    @Test("Readings go to whoever listens, through the end of another workout, and into no file")
    func readings() async throws {
        let bench = AskingBench(), link = bench.open()
        let session = await bench.helping(link)
        bench.listen(to: link)
        session.beat(137, id: AskingBench.id, at: bench.now)
        await bench.settle()
        #expect(bench.heard == [137])
        await link.end(bench.lift())
        await bench.settle()
        let written = try String(contentsOf: bench.trial.url, encoding: .utf8)
        let said = written.split(separator: "\n").filter { $0.contains("link") }
        #expect(said.count == 3 && !said.contains { $0.contains("137") } && !written.contains("heart"))
        // The run that listens has begun since.
        bench.standing = .going(bench.lift("run"))
        await link.ask(bench.lift("run"))
        let next = await bench.shown()
        next.beat(138, id: "run", at: bench.now)
        await bench.settle()
        #expect(bench.heard == [137, 138])
    }

    // MARK: - An iPad's workout, through this iPhone

    @Test("A workout this iPhone does not have is helped with all the same, until it ends")
    func anotherDevice() async {
        let bench = AskingBench(), link = bench.open()
        await link.ask(bench.lift("ipad"))
        let session = await bench.shown()
        #expect(link.state == .helping && session.sent.map(\.workoutID) == ["ipad"] && session.sent.first?.ended == false)
        await link.end(bench.lift("ipad"))
        #expect(session.sent.last?.ended == true && link.state == .none)
        let late = await bench.shown()
        #expect(late.sent == [.nothing(at: bench.now)])
    }

    @Test("This iPhone's own workout comes first: another's cannot end it, change it or take the Watch from it")
    func ownFirst() async {
        let bench = AskingBench(), link = bench.open()
        await link.ask(bench.lift("ipad"))
        _ = await bench.shown()
        let own = await bench.helping(link)
        #expect(bench.watch.opened.count == 2 && own.sent.map(\.workoutID) == [AskingBench.id])
        await link.end(bench.lift("ipad"))
        await link.send(bench.lift("ipad", records: 2))
        await link.ask(bench.lift("ipad"))
        await bench.pass(2)
        #expect(link.state == .helping && bench.watch.opened.count == 2 && own.sent.count == 1 && own.ends == 0)
    }

    // MARK: - What the Watch is told

    @Test("The newest goes once a second at most, the same never twice, and each has a higher number")
    func sends() async {
        let bench = AskingBench(), link = bench.open()
        let session = await bench.helping(link)
        #expect(session.sent.map(\.records) == [0])
        for records in 1...3 { await link.send(bench.lift(records: records)) }
        await bench.settle()
        #expect(session.sent.count == 1)
        await bench.pass(1.1)
        #expect(session.sent.map(\.records) == [0, 3])
        await link.send(bench.lift(records: 3))
        await bench.pass(5)
        #expect(session.sent.count == 2)
        let numbers = session.sent.map(\.revision)
        #expect(numbers[0] >= 6_000 && numbers[1] > numbers[0])
    }

    @Test("A message that does not go is lost, and tried again with the newest")
    func sendFails() async {
        let bench = AskingBench(), link = bench.open()
        let session = await bench.helping(link)
        await bench.pass(2)
        session.fails = true
        await link.send(bench.lift(records: 1))
        await bench.settle()
        #expect(link.state == .lost)
        await link.send(bench.lift(records: 2))
        session.fails = false
        await bench.pass(5.1)
        #expect(link.state == .helping && session.sent.map(\.records) == [0, 2])
    }

    @Test("Saved, the Watch is told at once. If it cannot be, its session is ended from here")
    func ends() async {
        let bench = AskingBench(), link = bench.open()
        let session = await bench.helping(link)
        await link.end(bench.lift())
        #expect(session.sent.last?.ended == true && session.sent.last?.workoutID == AskingBench.id && session.ends == 0)
        #expect(link.state == .none && link.latest == nil)

        let far = AskingBench(), other = far.open()
        let unheard = await far.helping(other)
        unheard.fails = true
        await other.end(far.lift())
        #expect(unheard.ends == 1 && other.state == .none)
    }

    @Test("Apple never says whether a message went: the newest goes again, and a workout that is saved still lets the Watch go")
    func neverAnswered() async {
        let bench = AskingBench(), link = bench.open()
        let session = await bench.helping(link)
        await bench.pass(2)
        session.isSilent = true
        await link.send(bench.lift(records: 1))
        await link.send(bench.lift(records: 2))
        await bench.settle()
        session.isSilent = false
        await bench.pass(5.1)
        #expect(link.state == .helping && session.sent.map(\.records) == [0, 2])
        session.isSilent = true
        let ending = Task { await link.end(bench.lift(records: 2)) }
        await bench.pass(5.1)
        await ending.value
        #expect(session.ends == 1 && link.state == .none)
    }

    // MARK: - The app closed and opened

    @Test("Opened again with its workout on the disk, it takes the Watch back and tells it everything")
    func openedAgain() async throws {
        let bench = AskingBench(), phone = try PanelBench()
        let planted = try phone.plant()
        let app = phone.open(), inHand = WorkoutInHand(store: app.store, run: nil)
        bench.standing = inHand.standing
        let link = bench.open(), session = await bench.shown()
        #expect(link.state == .helping && bench.watch.opened.isEmpty)
        #expect(session.sent.first?.workoutID == planted.id.uuidString.lowercased() && session.sent.first?.next == "Press")
        #expect(session.sent.first?.ended == false)
    }

    @Test("A run left on the disk is told of, and is not taken up for it: iOS may have opened the app unseen")
    func runOnDisk() throws {
        let phone = try PanelBench(), script = ScriptedRun()
        let body = RunBody(runID: UUID(), activity: .walking, isIndoor: true, plannedMetres: nil, startedAt: PanelBench.six, distanceSource: .typed)
        try phone.files.write(RunDraft(deviceID: "bench", revision: 3, updatedAt: phone.now, body: body), scope: "one")
        let run = LiveRun(.init(client: { nil }, scope: { "one" }, files: phone.files, recorder: script.recorder, followsTime: false))
        let app = phone.open(), inHand = WorkoutInHand(store: app.store, run: run)
        #expect(inHand.standing == .going(BesideState(body)))
        #expect(run.body == nil && !run.hasLooked)
    }

    @Test("A row's river goes to the Watch from an iPhone, and not from an iPad, whose messages must be small")
    func tellsRace() async throws {
        let phone = try PanelBench(), script = ScriptedRun(distance: (1...60).map { .init(second: Double($0), metres: Double($0) * 4) })
        let run = LiveRun(.init(client: { nil }, scope: { "one" }, now: { phone.now }, files: phone.files, recorder: script.recorder,
                                distance: { _, _ in script.distance }, followsTime: false))
        #expect(await run.start(.init(activity: .rowing, isIndoor: true), target: .metres(5_000)))
        for second in 1...60 {
            phone.now = PanelBench.six + Double(second)
            script.play(through: Double(second), startedAt: PanelBench.six)
            for _ in 0..<40 { await Task.yield() }
            run.tick()
        }
        func race(_ inHand: WorkoutInHand) -> BesideState.Race? {
            guard case .going(let state) = inHand.standing else { return nil }
            return state.race
        }
        let app = phone.open(), told = race(WorkoutInHand(store: app.store, run: run, tellsRace: true))
        #expect(told?.plannedMetres == 5_000 && abs((told?.metresPerSecond ?? 0) - 4) < 0.1)
        #expect(race(WorkoutInHand(store: app.store, run: run)) == nil)
    }

    @Test("With no workout it lets the Watch go, and while the disk will not open it waits")
    func nothingInHand() async {
        let bench = AskingBench(), link = bench.open(), session = await bench.shown()
        #expect(link.state == .none && session.sent == [.nothing(at: bench.now)])
        let unheard = await bench.shown(fails: true)
        #expect(unheard.ends == 1)

        bench.standing = .unknown
        let early = await bench.shown()
        #expect(early.sent.isEmpty && early.ends == 0 && link.state == .none)
        await link.send(bench.lift())
        await bench.settle()
        #expect(early.sent.count == 1 && link.state == .helping)
    }

    // MARK: - The workout never waits

    @Test("A workout's own START, sets and Save do not wait for the Watch")
    func neverWaits() async throws {
        let phone = try PanelBench()
        phone.mayCall = true
        try phone.plant()
        let app = phone.open(), link = ScriptedBesideLink()
        link.hangs = true
        let host = BesideHost(WorkoutInHand(store: app.store, run: nil), link: link)
        host.follow()
        host.follow()
        await phone.until { link.asked.count == 1 }
        #expect(link.asked.count == 1 && link.sent.isEmpty && link.state == .helping)

        app.store.log(.repetitions(8))
        host.follow()
        await phone.until { link.sent.count == 1 }
        #expect(link.sent.last?.rest != nil)

        await app.store.beginFinish()
        _ = await app.store.save()
        host.follow()
        #expect(app.store.workout == nil && app.store.unsent.count == 1)
        await phone.until { link.ended.count == 1 }
        // It has been told, and has not come back.
        #expect(link.ended.first?.ended == true && link.state == .helping)
        link.hangs = false
    }

    @Test("A Watch that asks the other way is told by it, and its heart is heard, with no session of Apple's")
    func otherWay() async throws {
        let bench = AskingBench(), wire = LoopWire(), link = bench.open()
        await link.ask(bench.lift())
        await bench.settle()
        let session = WiredWatchSession(wire)
        bench.watch.show(session)
        await bench.settle()
        #expect(link.state == .helping && wire.told.compactMap(BesideState.init).last?.workoutID == AskingBench.id)
        // Apple's comes late. The Watch said that it hears nothing by that one.
        let late = ScriptedSharedSession()
        bench.watch.show(late)
        await bench.settle()
        #expect(link.state == .helping && late.sent.isEmpty)
        if let beat = BesidePulse(workoutID: AskingBench.id, beatsPerMinute: 131, at: bench.now).data { session.heard(beat) }
        await bench.settle()
        #expect(link.latest?.beats == 131)
    }
}

/// Keeps what it is told.
@MainActor
private final class LoopWire: BesideWire {
    private(set) var told: [Data] = []
    func listen(_ heard: @escaping @MainActor (Data) -> Void) {}
    func tell(_ data: Data) async throws { told.append(data) }
}
