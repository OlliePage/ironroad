import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// A workout on a machine whose every message is written here: what counts is what
/// the player did on it since START, whatever the link and the screen do.
@Suite("A workout on a joined machine")
@MainActor
struct MachineSessionTests {
    nonisolated private static let start = Date(timeIntervalSince1970: 1_798_394_400)
    private static let rowing = WorkoutRecordingKind(activity: .rowing, isIndoor: true)
    private static let treadmill = WorkoutRecordingKind(activity: .running, isIndoor: true)
    private static let bike = WorkoutRecordingKind(activity: .cycling, isIndoor: true)
    /// Exactly as quick as everybody here goes.
    private static let ghost = Ghost(kind: .lastTime, name: "Last time", raceSeconds: 1_250, distanceMetres: 5_000, headStartMetres: 0)
    private static let machine = ScriptedMachineLink.machine

    @MainActor private final class Gym {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("row-\(UUID().uuidString)", isDirectory: true)
        let defaults = UserDefaults(suiteName: "row-\(UUID().uuidString)")!
        var now = MachineSessionTests.start
        /// What the machine is, and so what it says.
        let kind: MachineKind
        /// On its own screen.
        var metres = 0.0, seconds = 0.0, beats: Int?
        private(set) var link = ScriptedMachineLink()
        private(set) var session: MachineSession!
        private(set) var script = ScriptedRun()

        init(_ kind: MachineKind = .rowing) { self.kind = kind }

        /// The app, opened. The machine goes on without it.
        func open(heart: [ScriptedRun.Heart] = [], runID: UUID? = nil, client: SkillsAPIClient? = nil) -> LiveRun {
            let link = ScriptedMachineLink(), script = ScriptedRun(heart: heart)
            let session = MachineSession(link: link, known: KnownMachines(in: BodyFigures(folder: folder)), followsTime: false, now: { self.now })
            (self.link, self.session, self.script) = (link, session, script)
            return LiveRun(.init(
                client: {
                    client ?? SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "one", appWriteKey: "key",
                                    transport: { _ in throw URLError(.notConnectedToInternet) })
                }, scope: { "one" }, now: { self.now }, newRunID: { runID ?? UUID() }, defaults: defaults, files: LiveWorkoutFiles(directory: folder), recorder: script.recorder,
                distance: { kind, _ in session.isHeld(for: kind.machine) ? session : nil }, rejoin: { session.resume($0, for: $1) },
                heart: { script.heart },
                recorded: RecordedRuns(defaults: defaults), followsTime: false))
        }

        func look() {
            session.open(for: kind)
            link.onInput?(.ready)
            link.hear(ScriptedMachineLink.other, "PM5 430500042 Row", signal: -40)
            let isRower = kind == .rowing
            link.hear(ScriptedMachineLink.machine, isRower ? "PM5 430501610 Row" : "Machine 7", isConcept2: isRower, signal: -70)
        }

        func join() {
            look()
            session.pick(ScriptedMachineLink.machine)
            link.onInput?(.linked(ScriptedMachineLink.machine))
        }

        func say(isMoving: Bool = true) {
            let speed = isMoving ? 4.0 : 0, turns = isMoving ? 90 : 0, watts = isMoving ? 200 : 0
            switch kind {
            case .running: link.onPacket?(ScriptedMachineLink.treadmill(speed: speed, metres: metres, seconds: seconds))
            case .cycling: link.onPacket?(ScriptedMachineLink.bike(speed: speed, metres: metres, seconds: seconds, cadence: turns, watts: watts))
            case .rowing, .skiing: link.say(metres: metres, seconds: seconds, isMoving: isMoving, beats: beats)
            }
        }

        /// The readings are heard through a stream, which takes a turn or two.
        func settle() async { for _ in 0..<50 { await Task.yield() } }

        /// At 4 m a second, with a message for each. `isHeard` is false while the link is gone.
        func row(_ run: LiveRun, for count: Int, isHeard: Bool = true) async {
            for _ in 0..<count {
                (now, seconds, metres) = (now.addingTimeInterval(1), seconds + 1, metres + 4)
                if isHeard { say() }
                await settle()
                session.tick()
                run.tick()
            }
        }

        /// Five minutes and ten seconds in which nobody presses anything or touches the machine.
        func standAlone(_ run: LiveRun) async {
            for _ in 0..<31 {
                now = now.addingTimeInterval(10)
                say(isMoving: false)
                await settle()
                session.tick()
                run.tick()
            }
        }
    }

    /// Joined, and a minute done on it.
    private func aMinute(_ gym: Gym, _ kind: WorkoutRecordingKind = Self.rowing) async -> LiveRun {
        let run = gym.open()
        gym.join()
        #expect(await run.start(kind, target: .metres(5_000), against: Self.ghost))
        await gym.row(run, for: 60)
        return run
    }

    @Test("A measured race uses its own invitation. Only a bound win carries the meeting to the track and the Watch",
          arguments: [true, false])
    func rookArrives(enabled: Bool) async throws {
        let id = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001"))
        let previous = "activity-health-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f301", meeting = UUID()
        let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "reader", appWriteKey: "writer") { request in
            var profile = RivalProfile(settings: .init(state: .active, name: "Kellan"), weekStart: Self.start,
                                       trainingDays: [1, 1, 1, 1], meetingsThisWeek: request.url?.path == "/rival/meet" ? 1 : 0)
            profile.rowReturnsEnabled = enabled ? true : nil
            switch request.url?.path {
            case "/rival":
                #expect(request.value(forHTTPHeaderField: "Authorization") == "reader")
            case "/rival/meet":
                #expect(request.value(forHTTPHeaderField: "Authorization") == "writer")
                let sent = try APIJSONCoding.decode(RivalMeetingRequest.self, from: try #require(request.httpBody))
                #expect(sent.workoutID == id && sent.rowGhostID == (enabled ? previous : nil))
                #expect(sent.rowMetres == (enabled ? 500.0 : nil))
                if enabled {
                    profile.rowMeeting = RivalRowMeeting(runID: id, ghostID: previous, line: 500, factor: 1.05, ghostSpeed: 3.2, meetingID: meeting)
                }
            default: throw URLError(.notConnectedToInternet)
            }
            return (try APIJSONCoding.encode(profile), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let gym = Gym(), run = gym.open(runID: id, client: client)
        gym.join()
        let ghost = Ghost(kind: .lastTime, name: "Last time", raceSeconds: 125, distanceMetres: 500, headStartMetres: 0, runID: previous)
        #expect(await run.start(Self.rowing, target: .metres(500), against: ghost))
        await gym.row(run, for: 1)
        for _ in 0..<100 where run.body?.race?.rivalName == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(run.body?.race?.rivalName == "Kellan" && run.wristRow?.canReceiveDrop == nil)
        await gym.row(run, for: 62)
        let rival = try #require(run.body?.race?.instant(atRaceSeconds: 63).rival)
        if enabled { #expect(abs(rival.metresPerSecond - 3.36) < 0.001) }
        await gym.row(run, for: 62)
        await run.finish()
        let body = try #require(run.body)
        #expect(body.rivalResult(at: gym.now)?.youWon == true)
        #expect(run.wristRow?.canReceiveDrop == (enabled ? true : nil))
        let track = RunSender.track(body, recordID: "health-saved")
        #expect(track.rowMeetingID == (enabled ? meeting : nil))
        await run.discard()
    }

    @Test("A disconnected row keeps the personal ghost and cannot claim a meeting")
    func noMeeting() async throws {
        let gym = Gym(), run = gym.open(runID: UUID(uuidString: "00000000-0000-4000-8000-000000000001"))
        gym.join()
        let ghost = Ghost(kind: .lastTime, name: "Last time", raceSeconds: 125, distanceMetres: 500, headStartMetres: 0, runID: "activity-health-past")
        #expect(await run.start(Self.rowing, target: .metres(500), against: ghost))
        await gym.row(run, for: 64)
        let race = try #require(run.body?.race?.instant(atRaceSeconds: 64))
        #expect(race.rival == nil && race.name == "Last time")
        await run.discard()
    }

    @Test("The figure, the track and the race go by the machine")
    func followsTheMachine() async throws {
        let gym = Gym(), run = await aMinute(gym), body = try #require(run.body)
        #expect(body.distanceSource == .machine && body.metres == 240 && body.track == [40, 80, 120, 160, 200, 240])
        #expect(run.cadence == 24 && abs(body.race?.gap(at: 60) ?? 99) < 1)
    }

    @Test("Thirty seconds with no link: the race waits, and then every metre rowed meanwhile counts, once")
    func drop() async throws {
        let gym = Gym(), run = await aMinute(gym)
        gym.link.onInput?(.dropped(Self.machine))
        await gym.row(run, for: 30, isHeard: false)
        let away = try #require(run.body?.race)
        #expect(run.signal == .lost && run.body?.metres == 240 && away.isCutOff && abs(away.instant(atRaceSeconds: 90).gap) < 1)
        gym.link.onInput?(.linked(Self.machine))
        await gym.row(run, for: 1)
        let back = try #require(run.body)
        #expect(run.signal == .good && back.metres == 364 && back.race?.isCutOff == false && back.track.count == 9)
        #expect(gym.link.asked.contains(.rejoin(Self.machine)) && !gym.link.asked.contains(.leave(Self.machine)))
    }

    @Test("The last metre before the link goes counts, however soon after the one before it")
    func lastMetre() async {
        let gym = Gym(), run = await aMinute(gym)
        (gym.now, gym.seconds, gym.metres) = (gym.now.addingTimeInterval(0.25), gym.seconds + 0.25, gym.metres + 1)
        gym.say()
        gym.link.onInput?(.dropped(Self.machine))
        await gym.settle()
        #expect(run.signal == .lost && run.body?.metres == 241)
    }

    @Test("Eight metres are the end of a stroke, and twelve end the pause")
    func rowingOnEndsAPause() async {
        let gym = Gym(), run = await aMinute(gym)
        run.pause()
        await gym.row(run, for: 2)
        #expect(run.body?.clock.isPaused == true && run.body?.metres == 240)
        await gym.row(run, for: 1)
        #expect(run.body?.clock.isPaused == false && run.body?.metres == 252)
        #expect(run.body?.clock.activeSeconds(at: gym.now) == 60)
    }

    @Test("A piece under way before START counts only when the player says it is theirs", arguments: [true, false])
    func joinedPartWay(isOurs: Bool) async throws {
        let gym = Gym(), run = gym.open()
        gym.join()
        (gym.metres, gym.seconds) = (1_000, 240)
        gym.say()
        #expect(gym.session.offer == MachineFigures(metres: 1_000, seconds: 240) && !gym.session.isOurs)
        if isOurs { gym.session.say(isOurs: true) }
        #expect(await run.start(Self.rowing, target: .none))
        await gym.settle()
        let body = try #require(run.body)
        #expect(body.metres == (isOurs ? 1_000 : 0) && body.clock.activeSeconds(at: gym.now) == (isOurs ? 240 : 0))
        #expect(body.track.count == (isOurs ? 24 : 0) && body.track.last == (isOurs ? 1_000 : nil))
        await gym.row(run, for: 10)
        #expect(run.body?.metres == (isOurs ? 1_040 : 40))
    }

    @Test("Finish stops the count, Keep going carries on, and Save lets the next person join")
    func finish() async {
        let gym = Gym(), run = await aMinute(gym)
        await run.finish()
        await gym.row(run, for: 5)
        #expect(run.body?.metres == 240 && gym.session.isHeld)
        run.keepGoing()
        await gym.row(run, for: 1)
        #expect(run.body?.metres == 264)
        await run.finish()
        await run.save()
        #expect(run.ending?.metres == 264 && run.ending?.machine == nil && !gym.session.isHeld && gym.link.asked.last == .leave(Self.machine))
        // It still stands on the machine, and it has been saved.
        gym.join()
        gym.say()
        #expect(gym.session.isJoined && gym.session.offer == nil)
    }

    @Test("Closed and opened again part way, it asks for the same machine and ends on the same total")
    func openedAgain() async {
        let gym = Gym()
        _ = await aMinute(gym)
        let again = gym.open()
        (gym.now, gym.metres, gym.seconds) = (gym.now.addingTimeInterval(20), gym.metres + 80, gym.seconds + 20)
        await again.load()
        #expect(again.body?.metres == 240 && again.signal == .lost)
        gym.link.onInput?(.ready)
        #expect(gym.link.asked == [.startRadio, .rejoin(Self.machine), .lookAgain])
        gym.link.onInput?(.linked(Self.machine))
        await gym.row(again, for: 1)
        #expect(again.body?.metres == 324 && again.body?.distanceSource == .machine)
    }

    @Test("The link goes and the app is closed before its next save, and all that was shown is there")
    func closedWithoutItsLink() async {
        let gym = Gym(), run = await aMinute(gym)
        await gym.row(run, for: 7)
        gym.link.onInput?(.dropped(Self.machine))
        await gym.settle()
        #expect(run.signal == .lost && run.body?.metres == 268)
        let again = gym.open()
        await again.load()
        #expect(again.body?.metres == 268)
    }

    // MARK: - A treadmill and a bike

    @Test("A treadmill drives the run, and a belt that runs on in a pause adds nothing and ends nothing")
    func aTreadmillDrivesTheRun() async throws {
        let gym = Gym(.running), run = await aMinute(gym, Self.treadmill), body = try #require(run.body)
        #expect(body.isIndoor && body.distanceSource == .machine && body.metres == 240 && body.track == [40, 80, 120, 160, 200, 240])
        #expect(run.cadence == nil && abs(body.race?.gap(at: 60) ?? 99) < 1)
        run.pause()
        await gym.row(run, for: 30)
        #expect(run.body?.clock.isPaused == true && run.body?.metres == 240)
        run.resume()
        await gym.row(run, for: 1)
        #expect(run.body?.metres == 244 && run.body?.clock.activeSeconds(at: gym.now) == 61)
    }

    @Test("A bike's watts and turns are the ride's, and a pause has none")
    func aBikeDrivesTheRide() async throws {
        let gym = Gym(.cycling), run = await aMinute(gym, Self.bike), body = try #require(run.body)
        #expect(body.metres == 240 && abs((body.power?.averageWatts ?? 0) - 200) < 0.01)
        // From the first that was heard, a second after START.
        #expect(abs((body.turns?.count(at: gym.now) ?? 0) - 88.5) < 0.1)
        run.pause()
        gym.now = gym.now.addingTimeInterval(1)
        gym.say()
        #expect(run.body?.power?.averageWatts == body.power?.averageWatts && run.body?.turns?.perMinute(at: gym.now) == 0)
    }

    @Test("A bike that tells only its watts is kept for them, and the player says how far")
    func aBikeWithNoDistance() async throws {
        let gym = Gym(.cycling), run = gym.open()
        gym.join()
        #expect(await run.start(Self.bike, target: .metres(5_000), against: Self.ghost))
        for _ in 0..<10 {
            gym.now = gym.now.addingTimeInterval(1)
            gym.link.onPacket?(ScriptedMachineLink.wattsOnly(cadence: 90, watts: 200))
            gym.session.tick()
            await gym.settle()
            run.tick()
        }
        let body = try #require(run.body)
        #expect(body.metres == nil && body.distanceSource == .typed && body.race?.race.ghost == nil && gym.session.isHeld)
        #expect(abs((body.power?.averageWatts ?? 0) - 200) < 0.01)
        await run.finish()
        #expect(run.asksHowFar && !run.asksWatts)
    }

    @Test("One that will not be joined says why, and the list is still open", arguments: [MachineMiss.noAnswer, .otherKind, .noFigures])
    func notJoined(why: MachineMiss) {
        let gym = Gym(.running)
        _ = gym.open()
        gym.look()
        gym.session.pick(Self.machine)
        gym.link.onInput?(.failed(Self.machine, why))
        #expect(!gym.session.isHeld && gym.session.note == why)
        #expect(gym.session.noteWords == MachineCopy.words(why))
        // Where a heart can be heard, that is what moves the player then.
        gym.session.movesByHeart = { true }
        #expect(gym.session.noteWords?.contains("your heart rate moves you") == (why == .noFigures))
        #expect(gym.session.nothingYet.contains("your heart rate moves you"))
        guard case .looking = gym.session.state else { Issue.record("\(gym.session.state)"); return }
    }

    // MARK: - Somebody else by now

    @Test("After five minutes with nobody there the workout stands still for whoever goes on, until the player has said", arguments: [true, false])
    func walkedAway(isOurs: Bool) async {
        let gym = Gym(), run = await aMinute(gym)
        await gym.standAlone(run)
        #expect(run.unclaimed == nil && run.body?.clock.isPaused == false)
        await gym.row(run, for: 5)
        #expect(run.unclaimed == 20 && run.body?.metres == 240 && run.body?.clock.isPaused == true)
        run.say(isOurs: isOurs)
        #expect(run.unclaimed == nil && run.body?.metres == (isOurs ? 260 : 240) && run.body?.clock.isPaused == !isOurs)
        await gym.row(run, for: 5)
        #expect(run.body?.metres == (isOurs ? 280 : 240) && run.unclaimed == nil)
        if !isOurs { run.resume() }
        await gym.row(run, for: 1)
        // It stood still from the first stroke that might be somebody else's.
        #expect(run.body?.metres == (isOurs ? 284 : 244) && run.body?.clock.activeSeconds(at: gym.now) == (isOurs ? 381 : 372))
    }

    @Test("Asked over the finish, and saved without an answer, somebody's metres are not in it", arguments: [true, nil])
    func askedAtTheFinish(isOurs: Bool?) async {
        let gym = Gym(), run = await aMinute(gym)
        await gym.standAlone(run)
        await gym.row(run, for: 5)
        await run.finish()
        #expect(run.unclaimed == 20 && run.body?.metres == 240)
        if let isOurs { run.say(isOurs: isOurs) }
        await run.save()
        #expect(run.ending?.metres == (isOurs == true ? 260 : 240) && run.ending?.unclaimed == nil && !gym.session.isHeld)
        #expect(run.ending?.clock.activeSeconds(at: gym.now) == (isOurs == true ? 375 : 371))
    }

    @Test("Metres that prove to be the player's stand before the distance that was only filled in")
    func theMachinesOwnBeforeTheField() async {
        let gym = Gym(), run = gym.open()
        gym.join()
        #expect(await run.start(Self.rowing, target: .metres(5_000), against: Self.ghost))
        // Two strokes, which is no distance yet.
        await gym.row(run, for: 2)
        await gym.standAlone(run)
        await gym.row(run, for: 5)
        await run.finish()
        #expect(run.unclaimed == 20 && run.body?.metres == 8 && run.asksHowFar)
        // As the page does when it opens.
        run.type(metres: 5_000)
        run.say(isOurs: true)
        #expect(run.body?.distance == 28 && run.body?.distanceSource == .machine && !run.asksHowFar)
    }

    @Test("RESUME over the question goes on, and what came before it is still asked about")
    func resumedOverTheQuestion() async {
        let gym = Gym(), run = await aMinute(gym)
        await gym.standAlone(run)
        await gym.row(run, for: 5)
        run.resume()
        await gym.row(run, for: 2)
        #expect(run.body?.metres == 248 && run.unclaimed == 20 && run.body?.clock.isPaused == false)
        run.say(isOurs: true)
        await gym.row(run, for: 1)
        #expect(run.body?.metres == 272 && run.unclaimed == nil && run.body?.clock.activeSeconds(at: gym.now) == 378)
    }

    @Test("A machine that never says how far is let go of, with nobody to race, and the player is asked at the end",
          arguments: [MachineKind.rowing, .running])
    func noDistance(on kind: MachineKind) async throws {
        let gym = Gym(kind), run = gym.open()
        gym.join()
        #expect(await run.start(kind == .rowing ? Self.rowing : Self.treadmill, target: .metres(5_000), against: Self.ghost))
        for second in 1...7 {
            gym.now = gym.now.addingTimeInterval(1)
            gym.link.onPacket?(kind == .rowing ? ScriptedMachineLink.common(speed: 4)
                : ScriptedMachineLink.treadmill(speed: 4, metres: nil, seconds: Double(second)))
            gym.session.tick()
            await gym.settle()
            run.tick()
        }
        let body = try #require(run.body)
        #expect(body.metres == nil && body.distanceSource == .typed && body.race?.race.ghost == nil && !gym.session.isHeld)
        await run.finish()
        #expect(run.asksHowFar)
    }

    /// Board `PadRun`, nothing-made-up: "the road still moves, at the set pace or else at 6:00 a kilometre".
    @Test("On a treadmill that never says how far, the road goes on at the pace that was set, with nobody on it")
    func theRoadKeepsASetPace() async throws {
        let gym = Gym(.running), run = gym.open()
        gym.join()
        #expect(await run.start(Self.treadmill, target: .metres(5_000), against: .pace(300, kit: .running)))
        for second in 1...20 {
            gym.now = gym.now.addingTimeInterval(1)
            gym.link.onPacket?(ScriptedMachineLink.treadmill(speed: 4, metres: nil, seconds: Double(second)))
            gym.session.tick()
            await gym.settle()
            run.tick()
        }
        let body = try #require(run.body), race = try #require(body.race), road = race.instant(atRaceSeconds: 20)
        // 5:00 a kilometre, and not the belt's own 4 m a second.
        #expect(abs(road.you - 20 / 0.3) < 1 && !road.isStanding)
        #expect(body.metres == nil && road.ghosts.isEmpty && road.name == nil && race.gap(at: 20) == nil)
        await run.discard()
    }

    @Test("What the player wears is believed before the machine's own heart rate")
    func heart() async {
        let gym = Gym(), run = gym.open(heart: [.init(second: 3, beats: 150)])
        gym.join()
        #expect(await run.start(Self.rowing, target: .none))
        gym.beats = 120
        await gym.row(run, for: 3)
        #expect(run.heart?.beats == 120)
        gym.script.play(through: 3, startedAt: Self.start)
        await gym.settle()
        #expect(run.heart?.beats == 150)
        await gym.row(run, for: 15)
        #expect(run.heart?.beats == 120)
    }

    // MARK: - The list

    @Test("The page looks by itself and joins nothing, and what it has found is in the list from the first")
    func thePageLooks() {
        let gym = Gym(.running)
        _ = gym.open()
        #expect(gym.link.asked.isEmpty)
        gym.session.look(for: .running)
        #expect(gym.link.asked == [.startRadio] && gym.session.nearWords == MachineCopy.lookingNear)
        gym.link.onInput?(.ready)
        gym.link.hear(Self.machine, "Machine 7", isConcept2: false, signal: -70)
        #expect(gym.session.nearWords == MachineCopy.near("Machine 7") && !gym.session.isHeld)
        gym.session.open(for: .running)
        #expect(gym.session.rows.map(\.id) == [Self.machine])
        gym.session.close()
        #expect(gym.session.nearWords == MachineCopy.near("Machine 7"))
        gym.session.stopLooking()
        #expect(gym.session.state == .idle && gym.link.asked.last == .stopLooking)
    }

    /// The page before START, with nothing behind it but a count of the starts.
    @MainActor @Observable
    final class Page: RunSource {
        let machine: MachineSession?
        private(set) var starts = 0
        let stage: RunStage? = nil, result: PhoneClaimedResult? = nil, actions = RunActions()

        init(_ machine: MachineSession) { self.machine = machine }

        func refusals(for kind: WorkoutRecordingKind) -> [String] { [] }
        func reading(at now: Date) -> RunReading? { nil }
        func start(_ aim: RunAim, against ghost: Ghost?, medals: [MedalGhost], planID: String?) async { starts += 1 }
        func answer(_ answer: ActivityAnswer) {}
        var past: RunsToRace?
        func runsToRace(_ activity: ActivityType) -> RunsToRace? { past }
    }

    @Test("From the icon the last run is chosen as Last time, an older one by its day, and a machine may be joined after")
    func raceFromTheIcon() {
        let gym = Gym(.running)
        _ = gym.open()
        let page = Page(gym.session), desk = RunDesk(), now = Date(timeIntervalSince1970: 1_798_891_200)
        let runs = [1, 5].map { days in
            RunHistoryItem(id: "run-\(days)", recordID: nil, title: "Run", startedAt: now.addingTimeInterval(-86_400 * Double(days)), activeSeconds: 2_000,
                           raceSeconds: 2_000, distanceMetres: 6_000, hasTrack: false, source: "ironroad", isIndoor: true)
        }
        page.past = RunsToRace(activity: .running, target: .none, written: runs, now: now)
        desk.source = page
        #expect(desk.canRace(Self.treadmill) == page.canMeasure(Self.treadmill))
        desk.offersMachines = true
        #expect(desk.canRace(Self.treadmill))
        desk.setUpRace(Self.treadmill, from: runs[0].startedAt)
        #expect(desk.isSettingUp && page.past?.chosen == .lastTime && page.past?.pickedID == nil)
        desk.setUpRace(Self.treadmill, from: runs[1].startedAt)
        #expect(page.past?.chosen == .history && page.past?.pickedID == "run-5" && page.starts == 0)
    }

    @Test("START asks with a machine near, and starts at once with none near, with one joined, and without it")
    func startAsks() async {
        let gym = Gym(.running), kept = RunAim.kept(in: .standard)
        defer { kept.keep(in: .standard) }
        _ = gym.open()
        let page = Page(gym.session), desk = RunDesk()
        (desk.source, desk.offersMachines) = (page, true)
        desk.setUp(Self.treadmill)
        gym.session.look(for: .running)
        gym.link.onInput?(.ready)
        desk.press()
        await gym.settle()
        #expect(page.starts == 1 && !desk.asksMachine)

        gym.link.hear(Self.machine, "Machine 7", isConcept2: false, signal: -70)
        desk.press()
        await gym.settle()
        #expect(page.starts == 1 && desk.asksMachine && !gym.session.isHeld)
        // However long the player thinks about it, it is still there to be joined.
        gym.now = gym.now.addingTimeInterval(130)
        gym.link.hear(Self.machine, "Machine 7", isConcept2: false, signal: -70)
        gym.session.tick()
        #expect(gym.session.isOneNear)
        // It says nothing: that is told, and nothing has begun.
        gym.session.pick(Self.machine)
        gym.link.onInput?(.failed(Self.machine, .noAnswer))
        #expect(gym.session.noteWords == MachineCopy.noAnswer && desk.asksMachine && page.starts == 1)

        gym.session.pick(Self.machine)
        gym.link.onInput?(.linked(Self.machine))
        gym.say()
        #expect(gym.session.isRight)
        desk.putQuestionAway()
        desk.press()
        await gym.settle()
        #expect(page.starts == 2 && !desk.asksMachine)
    }

    /// As in a real gym on 29 December 2026: a Precor, which calls out nothing, and somebody else's bike far behind it.
    @Test("START ignores distant and unsuitable machines even after a previous visit", arguments: [false, true])
    func startOnlyOffersSuitableMachines(remembered: Bool) async {
        let gym = Gym(.running), kept = RunAim.kept(in: .standard)
        defer { kept.keep(in: .standard) }
        let far = UUID(), bike = UUID()
        if remembered {
            let known = KnownMachines(in: BodyFigures(folder: gym.folder))
            known.joined(far, as: .running)
            known.joined(bike, as: .running)
        }
        _ = gym.open()
        let page = Page(gym.session), desk = RunDesk()
        (desk.source, desk.offersMachines) = (page, true)
        desk.setUp(Self.treadmill)
        gym.session.look(for: .running)
        gym.link.onInput?(.ready)
        gym.link.hear(far, "New HIIT Display b5cd0a", isConcept2: false, signal: -92)
        gym.link.hear(bike, "Bike 12", isConcept2: false, signal: -50, kinds: [.cycling])
        gym.now = gym.now.addingTimeInterval(5)
        gym.link.hear(far, nil, isConcept2: false, signal: -92)
        gym.link.hear(bike, nil, isConcept2: false, signal: -50)
        gym.session.tick()
        #expect(gym.session.rows.map(\.isKnown) == [remembered, remembered])
        #expect(gym.session.rows.map(\.doubt) == [.isFar, .isOtherSort] && !gym.session.isOneNear)
        #expect(gym.session.nearWords == MachineCopy.lookingNear && !gym.session.hasFoundNothing)
        gym.now = gym.now.addingTimeInterval(5)
        gym.link.hear(far, nil, isConcept2: false, signal: -92)
        gym.session.tick()
        #expect(gym.session.hasFoundNothing && gym.session.nearWords == nil)
        // It can still be tried, and then the words say what is likely.
        gym.session.pick(far)
        gym.link.onInput?(.failed(far, .noAnswer))
        #expect(gym.session.note == .noAnswerFromAfar)
        desk.press()
        await gym.settle()
        #expect(page.starts == 1 && !desk.asksMachine)
    }

    @Test("It stops when the player carries on without one, and after two minutes with nothing pressed", arguments: [true, false])
    func thePageStops(isLetGo: Bool) {
        let gym = Gym(.cycling)
        _ = gym.open()
        gym.session.look(for: .cycling)
        gym.link.onInput?(.ready)
        gym.now = gym.now.addingTimeInterval(119)
        gym.session.tick()
        #expect(gym.session.state != .idle)
        if isLetGo { gym.session.letGo() } else {
            gym.now = gym.now.addingTimeInterval(2)
            gym.session.tick()
        }
        #expect(gym.session.state == .idle && gym.session.nearWords == nil)
    }

    @Test("There is no radio until a page or the list opens, and a nearby machine used before comes first")
    func list() async {
        let gym = Gym(), run = gym.open()
        await run.load()
        #expect(gym.link.asked.isEmpty)
        gym.join()
        // Known once it has shown what it is.
        gym.say()
        _ = gym.open()
        gym.look()
        // Heard second, it waits at the end for two seconds, so that no row moves from under a finger.
        gym.now = gym.now.addingTimeInterval(2)
        gym.session.tick()
        #expect(gym.session.rows.map(\.digits) == ["1610", "0042"] && gym.session.rows.map(\.isKnown) == [true, false])
    }

    /// Concept2 makes none.
    @Test("A treadmill's list has no rowing monitor in it")
    func aTreadmillsList() {
        let gym = Gym(.running)
        _ = gym.open()
        gym.look()
        #expect(gym.session.rows.map(\.id) == [Self.machine])
    }

    @Test("With Bluetooth off, refused or missing, or no machine about, the row still starts and is typed",
          arguments: [MachineBlock.bluetoothOff, .notAllowed, .notSupported, nil])
    func without(_ block: MachineBlock?) async {
        let gym = Gym(), run = gym.open()
        gym.session.open(for: .rowing)
        let answer: MachineLinkInput = if let block { .blocked(block) } else { .ready }
        gym.link.onInput?(answer)
        gym.now = gym.now.addingTimeInterval(11)
        gym.session.tick()
        #expect(gym.session.blockedBy == block && gym.session.hasFoundNothing == (block == nil))
        gym.session.letGo()
        #expect(gym.session.state == .idle)
        #expect(await run.start(Self.rowing, target: .metres(5_000)))
        #expect(run.body?.distanceSource == .typed)
    }

    @Test("An old monitor, which does not say what it is, is joined and the list can close")
    func oldMonitor() {
        let gym = Gym()
        _ = gym.open()
        gym.join()
        let message = ScriptedMachineLink.status(speed: 0, cadence: 0, beats: nil, type: 0)
        gym.link.onPacket?(MachinePacket(from: message.from, bytes: Array(message.bytes.dropLast())))
        #expect(gym.session.isRight && gym.session.isJoined && gym.session.note == nil)
    }

    @Test("A ski machine is let go of, and the list says why")
    func wrongKind() {
        let gym = Gym()
        _ = gym.open()
        gym.join()
        gym.link.say(metres: 0, seconds: 0, type: 128)
        #expect(!gym.session.isHeld && gym.session.note == .otherKind && gym.link.asked.contains(.leave(Self.machine)))
        #expect(gym.link.asked.last == .startRadio)
    }
}
