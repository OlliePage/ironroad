import Foundation
import IronroadCore
import SwiftUI
import Testing

@testable import Ironroad

/// A run is on the disk before anybody is asked for anything, is saved once and
/// paid once, and never waits for Apple, the server or a signal.
@Suite("Recording a run")
@MainActor
struct LiveRunTests {
    nonisolated private static let start = Date(timeIntervalSince1970: 1_798_394_400)

    /// What the server says, and everything it was sent.
    private final class Server: @unchecked Sendable {
        enum Answer { case ok, pending, another, conflict, invalid, noSignal, lost }
        private let lock = NSLock()
        private var _answer = Answer.ok, _medal: MedalWin?, _track = 201, _outing: Int?, _figures = true, _runs: [Data] = [], _tracks: [Data] = [], _outings: [Data] = [], _keys: [String] = [], _plans: [String?] = [], _targets: [String?] = [], _winners: [String?] = []

        private func with<Value>(_ body: () -> Value) -> Value { lock.withLock(body) }
        var answer: Answer { get { with { _answer } } set { with { _answer = newValue } } }
        /// What the run wins.
        var medal: MedalWin? { get { with { _medal } } set { with { _medal = newValue } } }
        /// The status a track is answered with.
        var track: Int { get { with { _track } } set { with { _track = newValue } } }
        /// The status an outing is answered with. Nil while the server has no diaries.
        var outing: Int? { get { with { _outing } } set { with { _outing = newValue } } }
        var hasFigures: Bool { get { with { _figures } } set { with { _figures = newValue } } }
        var runs: [Data] { with { _runs } }
        var tracks: [Data] { with { _tracks } }
        var outings: [Data] { with { _outings } }
        var keys: [String] { with { _keys } }
        /// The plan each run said it was.
        var plans: [String?] { with { _plans } }
        /// What each run said was set for it, which it is paid by.
        var targets: [String?] { with { _targets } }
        /// Who each track was said to have been won by.
        var winners: [String?] { with { _winners } }
        func submissions() throws -> [HealthActivitySubmission] { try runs.map { try APIJSONCoding.decode(HealthActivitySubmission.self, from: $0) } }

        func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
            func reply(_ status: Int, _ body: Data = Data()) -> (Data, URLResponse) {
                (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            if answer == .noSignal { throw URLError(.notConnectedToInternet) }
            let body = request.httpBody ?? Data()
            switch request.url?.path {
            case "/train/figures":
                guard hasFigures else { return reply(500) }
                return try reply(200, APIJSONCoding.encode(TrainFiguresPayload(player: LiveRunTests.player, exercises: [])))
            case "/activities/health":
                // Or deleting Apple Health's workouts could take it with them.
                #expect(request.value(forHTTPHeaderField: HealthActivitySubmission.recordedHereHeader) == "1")
                with {
                    _runs.append(body)
                    _keys.append(request.value(forHTTPHeaderField: "Authorization") ?? "")
                    _plans.append(request.value(forHTTPHeaderField: HealthActivities.planHeader))
                    _targets.append(request.value(forHTTPHeaderField: ActivityTrackSubmission.targetHeader))
                }
                let sent = try APIJSONCoding.decode(HealthActivitySubmission.self, from: body)
                switch answer {
                case .lost: throw URLError(.networkConnectionLost)
                case .conflict: return reply(409, Data(#"{"error":{"code":"health_activity_conflict","message":"No."}}"#.utf8))
                case .invalid: return reply(400, Data(#"{"error":{"code":"health_activity_invalid","message":"No."}}"#.utf8))
                default: break
                }
                let founder = answer == .another ? "health-other" : sent.submissionID
                var receipt = HealthActivityReceiptPayload(
                    submissionID: sent.submissionID, activityID: ActivityAwards.activityID(foundingRecordID: founder),
                    linkState: answer == .pending ? .pending : .founding, method: .performanceDistance, explanation: "", baseXP: [],
                    duplicate: answer == .another)
                receipt.medal = medal
                return try reply(200, APIJSONCoding.encode(receipt))
            case "/activities/track":
                with {
                    _tracks.append(body)
                    _winners.append(request.value(forHTTPHeaderField: ActivityTrackSubmission.raceHeader))
                }
                return reply(track)
            case "/diaries/outings":
                with { _outings.append(body) }
                if let outing { return reply(outing, Data(#"{"recorded":1,"duplicates":0,"conflicts":[],"newlyCompleted":[]}"#.utf8)) }
                return reply(503, Data(#"{"error":{"code":"diaries_unavailable","message":"No."}}"#.utf8))
            default: return reply(404)
            }
        }
    }

    nonisolated private static let player = TrainPlayerFigures(
        schemaVersion: 1, scoringVersion: 9, instant: start, bodyMassKilograms: 80, energyMultiplier: 1, trainingMultiplier: nil,
        comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: [])

    /// The notice as this device would hold it.
    @MainActor private final class Notice: RestAlerting {
        private(set) var said: [String] = [], endsAt: Date?
        func set(endsAt: Date, title: String, body: String) {
            self.endsAt = endsAt
            said.append("\(title): \(body)")
        }
        func cancel() { endsAt = nil }
    }

    @MainActor private final class Device {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("run-\(UUID().uuidString)", isDirectory: true)
        let defaults = UserDefaults(suiteName: "run-\(UUID().uuidString)")!
        let server = Server()
        var scope = "one", now = start
        var whilePreparing: (() -> Void)?
        /// Another sign-in of the same player.
        var newKey = ""
        var isMeasured = true, reference: CardioXP.HeartRateReference?
        private(set) var claims: [String] = []
        let notice = Notice()
        /// How often the app has said by itself that the time is up.
        private(set) var rings = 0
        /// As the app has them since it was last opened.
        private(set) var script = ScriptedRun()
        var recorder: ScriptedRecorder { script.recorder }
        var files: LiveWorkoutFiles { LiveWorkoutFiles(directory: folder) }
        lazy var recorded = RecordedRuns(defaults: defaults)
        lazy var trial = TrialRecordFile(directory: folder)
        var hearts: HeartTraceFiles { HeartTraceFiles(folder: folder) }

        /// The app, opened.
        func open(_ lines: [ScriptedRun.Distance] = [], heart: [ScriptedRun.Heart] = [], healthWait: Duration = .seconds(10), machine: MachineSession? = nil) -> LiveRun {
            let server = server, script = ScriptedRun(distance: lines, heart: heart), isMeasured = isMeasured
            self.script = script
            return LiveRun(.init(
                client: {
                    SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: self.scope, appWriteKey: "key-\(self.scope)\(self.newKey)",
                                    transport: { try await server.respond($0) })
                }, scope: { self.scope }, now: { self.now }, defaults: defaults, files: files, hearts: hearts, recorder: script.recorder,
                distance: { kind, _ in
                    if let machine, machine.isHeld(for: kind.machine) { return machine }
                    return isMeasured ? script.distance : nil
                }, heart: { script.heart }, heartReference: { self.reference },
                prepare: { _ in self.whilePreparing?() }, timeAlert: notice, timeIsUp: { self.rings += 1 },
                claim: { self.claims.append($0) }, release: { self.claims.append("-" + $0) }, recorded: recorded, trial: trial,
                healthWait: healthWait,
                followsTime: false))
        }

        func lift(_ client: SkillsAPIClient? = nil) -> LiveWorkoutStore {
            LiveWorkoutStore(.init(client: { client }, scope: { self.scope }, energy: { nil }, now: { self.now }, isReady: true, canLog: true,
                                   defaults: defaults, files: files))
        }

        /// The script is heard through its streams, which take a turn or two.
        func settle() async { for _ in 0..<50 { await Task.yield() } }

        /// Time goes by a second at a time, with what is written for each.
        func pass(_ run: LiveRun, through second: Int) async {
            let from = Int(now.timeIntervalSince(LiveRunTests.start))
            guard second > from else { return }
            for step in (from + 1)...second {
                now = LiveRunTests.start + Double(step)
                script.play(through: Double(step), startedAt: LiveRunTests.start)
                await settle()
                run.tick()
            }
        }

        func kept(_ prefix: String) -> [String] {
            (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
                .map(\.lastPathComponent).filter { $0.hasPrefix(prefix) }
        }
    }

    private static let outdoors = WorkoutRecordingKind(activity: .running, isIndoor: false)

    /// Three metres a second, told every five seconds.
    private static func steady(_ seconds: Int) -> [ScriptedRun.Distance] {
        stride(from: 5, through: seconds, by: 5).map { .init(second: Double($0), metres: Double($0) * 3) }
    }

    /// A hundred seconds and three hundred metres, with Finish pressed.
    private func finished(_ device: Device, healthWait: Duration = .seconds(10)) async -> LiveRun {
        let run = device.open(Self.steady(100), healthWait: healthWait)
        #expect(await run.start(Self.outdoors, target: .none))
        await device.pass(run, through: 100)
        await run.finish()
        return run
    }

    // MARK: - The heart of a ride

    private static func beating(_ seconds: ClosedRange<Int>) -> [ScriptedRun.Heart] { seconds.map { .init(second: Double($0), beats: 150) } }

    @Test("Every reading of a gym bike's ride is kept here through a closed app, and none of it is sent")
    func heartIsKept() async throws {
        let device = Device()
        device.isMeasured = false
        let run = device.open(heart: Self.beating(1...200))
        #expect(await run.start(Self.bike, target: .none))
        await device.pass(run, through: 200)
        let again = device.open(heart: Self.beating(201...400))
        await again.load()
        await device.pass(again, through: 400)
        await again.finish()
        #expect(device.hearts.rides(scope: "one").isEmpty)
        await again.save()
        let ride = try #require(device.hearts.rides(scope: "one").first)
        #expect(device.hearts.trace(of: ride, scope: "one")?.readings.map(\.raceSeconds) == (1...400).map(Double.init))
        #expect(ride.raceSeconds == 400 && ride.averageBeats == 150)
        #expect(ride.activityID == ActivityAwards.activityID(foundingRecordID: "health-" + ScriptedRecorder.healthID))
        for sent in device.server.runs + device.server.tracks + device.server.outings {
            #expect(!String(decoding: sent, as: UTF8.self).lowercased().contains("beats"))
        }
    }

    @Test("Discarded, its heart rate goes, and a run outdoors never kept any")
    func heartIsNotKept() async throws {
        let device = Device(), ride = device.open(heart: Self.beating(1...20))
        #expect(await ride.start(Self.bike, target: .none))
        await device.pass(ride, through: 20)
        let id = try #require(ride.body).runID.uuidString.lowercased()
        #expect(device.kept(id).count == 1)
        await ride.discard()
        #expect(device.kept(id).isEmpty)
        device.now = Self.start
        let run = device.open(heart: Self.beating(1...20))
        #expect(await run.start(Self.outdoors, target: .none))
        await device.pass(run, through: 20)
        let runID = try #require(run.body).runID.uuidString.lowercased()
        #expect(device.kept(runID).isEmpty)
    }

    /// Resting 55 and maximum 190 are made-up figures. Half an hour at 150, the day before.
    private static let rival = HeartRival(
        rider: .init(place: .kept(UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!), kind: .lastTime, name: RaceWords.lastTime, startedAt: start - 86_400),
        trace: HeartTrace(readings: stride(from: 0, through: 1_800, by: 5).map { .init(raceSeconds: Double($0), beats: 150) }, pauses: [], raceSeconds: 1_800))

    private static func heart(_ seconds: ClosedRange<Int>, _ beats: Double) -> [ScriptedRun.Heart] { seconds.map { .init(second: Double($0), beats: beats) } }

    private func racer(measured: Bool = false) -> Device {
        let device = Device()
        (device.isMeasured, device.reference) = (measured, .init(maximumHeartRate: 190, restingHeartRate: 55))
        return device
    }

    @Test("A ride raced by heart is won by it, and nothing that is kept or sent of the ride has a distance or a heart rate in it")
    func noMetresLeave() async throws {
        let device = racer(), run = device.open(heart: Self.heart(1...400, 165))
        #expect(await run.start(Self.bike, target: .seconds(400), heart: Self.rival))
        await device.pass(run, through: 400)
        #expect(run.racingHeart.map { $0.gapSeconds > 30 } == true)
        let body = try #require(run.body)
        #expect(body.metres == nil && body.track.isEmpty && body.race?.isMeasured == false && body.heartRider == Self.rival.rider)
        #expect(BesideState.Race(body, at: device.now) == nil)
        let reading = try #require(run.reading(at: device.now)), page = RunNumbers(reading)
        #expect(page.gap == nil && page.distance == nil && !page.clock.isEmpty)
        #expect(!String(decoding: try RunDraft(deviceID: "a", revision: 1, updatedAt: device.now, body: body).data(), as: UTF8.self).contains("beats"))
        await run.finish()
        #expect(run.heartResult?.wonBy == .you)
        await run.save()
        #expect(run.heartResult?.wonBy == .you && run.ending?.raceWinner(at: device.now) == .nobody)
        #expect(try device.server.submissions().map(\.distanceMetres) == [nil])
        // Every ride sends this one, to say that it was indoors.
        let track = try APIJSONCoding.decode(ActivityTrackSubmission.self, from: #require(device.server.tracks.first))
        #expect(track.distanceMetres == 0 && track.metres.isEmpty && device.server.winners == ["nobody"])
        for sent in device.server.runs + device.server.tracks + device.server.outings {
            #expect(!String(decoding: sent, as: UTF8.self).lowercased().contains("beats"))
        }
        #expect(device.hearts.rides(scope: "one").first?.wonBy == .you)
        #expect(device.hearts.score(Self.bike, before: device.now, scope: "one") == GhostScore(you: 1))
        run.leaveFinish()
        #expect(run.heartResult == nil && run.racingHeart == nil)
    }

    /// The page before START and the finish, as `TrainRunHost` has them.
    private func desk(_ device: Device, _ run: LiveRun) -> (RunDesk, LiveRunSource) {
        let desk = RunDesk(), source = LiveRunSource(run, client: { nil }, inbox: PhoneOutcomeInbox(clientProvider: { nil }), refresh: {}, lifts: nil)
        desk.source = source
        return (desk, source)
    }

    /// One ride on a gym bike, or its like on another machine, from START to Save.
    private func ride(_ device: Device, _ beats: Double, until second: Int, on kind: WorkoutRecordingKind = Self.bike) async {
        let from = Int(device.now.timeIntervalSince(Self.start))
        let run = device.open(heart: Self.heart((from + 1)...second, beats))
        _ = await run.start(kind, target: .none)
        await device.pass(run, through: second)
        await run.finish()
        // All but a gym bike's wait for it.
        if run.body?.needsDistance == true { run.type(metres: 1_000) }
        await run.save()
        run.leaveFinish()
    }

    private static let treadmill = WorkoutRecordingKind(activity: .running, isIndoor: true), belt = WorkoutRecordingKind(activity: .walking, isIndoor: true)
    private static let rower = WorkoutRecordingKind(activity: .rowing, isIndoor: true)

    @Test("On every gym machine that says nothing your heart moves you with nobody to race, and nothing that is kept or sent has it or its metres",
          arguments: [ActivityType.cycling, .rowing, .running, .walking])
    func movedAlone(activity: ActivityType) async throws {
        let kind = WorkoutRecordingKind(activity: activity, isIndoor: true)
        let device = racer(), run = device.open(heart: Self.heart(1...400, 165))
        #expect(await run.start(kind, target: .none))
        await device.pass(run, through: 100)
        let early = try #require(run.racingHeart).state.instant(atRaceSeconds: 100).you
        await device.pass(run, through: 400)
        let alone = try #require(run.racingHeart), instant = alone.state.instant(atRaceSeconds: 400)
        #expect(alone.rider == nil && instant.ghosts.isEmpty && instant.gapWords == nil && !instant.isStanding && instant.you > early + 300)
        let body = try #require(run.body), page = RunNumbers(try #require(run.reading(at: device.now)))
        #expect(body.metres == nil && body.track.isEmpty && body.race?.isMeasured == false && body.heartRider == nil)
        #expect(page.distance == nil && page.gap == nil)
        #expect(!String(decoding: try RunDraft(deviceID: "a", revision: 1, updatedAt: device.now, body: body).data(), as: UTF8.self).contains("beats"))
        await run.finish()
        let finished = try #require(run.body)
        #expect(run.heartResult == nil && RaceFinish(unjudged: finished, at: device.now) == nil)
        run.type(metres: 2_000)
        await run.save()
        #expect(run.heartResult == nil && run.ending?.raceWinner(at: device.now) == .nobody)
        // What the player typed and nothing else. A ride indoors is paid without one.
        #expect(try device.server.submissions().map(\.distanceMetres) == [activity == .cycling ? nil : 2_000])
        for sent in device.server.runs + device.server.tracks + device.server.outings {
            #expect(!String(decoding: sent, as: UTF8.self).lowercased().contains("beats"))
        }
        // It is there to race next time.
        #expect(device.hearts.rides(scope: "one").map(\.kind) == [kind])
    }

    @Test("Closed and opened again with nobody to race, you stand where you stood")
    func aloneIsTakenUp() async throws {
        let device = racer(), run = device.open(heart: Self.heart(1...200, 160))
        #expect(await run.start(Self.rower, target: .none))
        await device.pass(run, through: 200)
        let you = try #require(run.racingHeart).state.instant(atRaceSeconds: 200).you
        let again = device.open(heart: Self.heart(201...210, 160))
        await again.load()
        #expect(again.racingHeart.map { $0.rider == nil && abs($0.state.instant(atRaceSeconds: 200).you - you) < 5 } == true)
    }

    @Test("An iPhone on the shelf: at 45 seconds the race is by heart and stands as it has from START, and after five minutes no step takes it back")
    func onTheShelf() async throws {
        let device = racer(measured: true)
        // The run it races is kept on this iPhone, for when the app is opened again.
        let before = RunBody(runID: UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!, activity: .running, isIndoor: true, plannedMetres: nil,
                             startedAt: Self.start - 86_400, distanceSource: .typed)
        for reading in Self.rival.trace.readings { device.hearts.add(reading, to: before.runID, scope: "one") }
        device.hearts.keep(before, until: before.clock.startedAt + 1_800, scope: "one")
        let run = device.open([.init(second: 45, metres: 0, signal: .refused), .init(second: 350, metres: 6)], heart: Self.heart(1...400, 150))
        let ghost = Ghost(kind: .lastTime, name: "Last time", raceSeconds: 100, distanceMetres: 300, headStartMetres: 0)
        #expect(await run.start(Self.treadmill, target: .none, against: ghost, heart: Self.rival))
        await device.pass(run, through: 44)
        #expect(run.racingHeart == nil)
        await device.pass(run, through: 46)
        #expect(run.racingHeart.map { abs($0.gapSeconds) < 2 && $0.state.instant(atRaceSeconds: 46).you > 100 } == true)
        await device.pass(run, through: 400)
        let body = try #require(run.body)
        #expect(run.racingHeart != nil && body.metres == nil && body.heartRider == Self.rival.rider)
        #expect(body.distanceSource == .typed && body.race?.race.ghost == nil)
        // Nor does one after the app was closed.
        let again = device.open([.init(second: 405, metres: 9)], heart: Self.heart(401...420, 150))
        await again.load()
        await device.pass(again, through: 420)
        #expect(again.racingHeart?.rider == Self.rival.rider && again.body?.metres == nil)
        await again.finish()
        #expect(again.asksHowFar && again.heartResult?.ghostWon == true)
    }

    @Test("One step that is counted, and the run is measured by its steps to the end", arguments: [30.0, 120])
    func stepsWin(second: Double) async throws {
        let device = racer(measured: true)
        // Within five minutes they also win after 45 seconds of nothing.
        let silent = second > 45 ? [ScriptedRun.Distance(second: 45, metres: 0, signal: .refused)] : []
        let run = device.open(silent + [.init(second: second, metres: 20), .init(second: 395, metres: 900)], heart: Self.heart(1...400, 150))
        #expect(await run.start(Self.treadmill, target: .none, heart: Self.rival))
        await device.pass(run, through: 400)
        #expect(run.racingHeart == nil && run.body?.heartRider == nil && run.body?.metres == 900)
    }

    @Test("A run, a walk, a row and a ride each race their own kind")
    func ownKind() async throws {
        let device = racer()
        await ride(device, 150, until: 400, on: Self.treadmill)
        device.now += 600
        await ride(device, 160, until: 1_400, on: Self.belt)
        let run = device.open()
        func beats(_ kind: WorkoutRecordingKind) -> [Double]? { HeartsToRace(run, kind)?.items.map { $0.beats.rounded() } }
        #expect(beats(Self.treadmill) == [150] && beats(Self.belt) == [160] && beats(Self.rower) == [] && beats(Self.bike) == [] && beats(Self.outdoors) == nil)
        #expect(HeartsToRace(run, Self.treadmill)?.rival != nil && HeartsToRace(run, Self.rower)?.rival == nil)
        // The page of a rowing machine offers it before there is a row to race.
        let kept = RunAim.kept(in: .standard)
        defer { kept.keep(in: .standard) }
        let (desk, _) = desk(device, run)
        desk.setUp(Self.rower)
        #expect(desk.hearts?.activity == .rowing && desk.hearts?.offers.isEmpty == true)
    }

    @Test("From the page of a gym bike: the last ride is raced, its end is told with the score, and RACE IT AGAIN is against the same one")
    func theWholeRace() async throws {
        let kept = RunAim.kept(in: .standard)
        defer { kept.keep(in: .standard) }
        let device = racer()
        await ride(device, 150, until: 400)
        device.now += 600
        let run = device.open(heart: Self.heart(1_001...1_420, 165)), (desk, source) = desk(device, run)
        desk.setUp(Self.bike)
        desk.aim.target = .seconds(420)
        let hearts = try #require(desk.hearts), first = try #require(hearts.items.first)
        #expect(hearts.offers.map(\.row) == [.lastTime, .nobody] && abs(first.beats - 150) < 0.5)
        desk.start()
        for _ in 0..<50 where run.body == nil { await device.settle() }
        #expect(run.body?.heartRider?.startedAt == first.startedAt && run.racingHeart != nil && !desk.isSettingUp)

        await device.pass(run, through: 1_420)
        #expect(source.reading(at: device.now)?.heartRace != nil && source.heartEnd == nil)
        await run.finish()
        await run.save()
        let end = try #require(source.heartEnd), body = try #require(run.ending)
        #expect(end.result.wonBy == .you && end.score == GhostScore(you: 1))
        desk.raceAgain(body, against: end.result)
        run.leaveFinish()
        desk.openAgain()
        // By now there is a later ride, and that one is the hardest too.
        let again = try #require(desk.hearts)
        #expect(desk.aim.kind == Self.bike && desk.aim.target == .seconds(420) && again.items.count == 2)
        #expect(again.chosen == .picked && again.rival?.rider.startedAt == first.startedAt)
    }

    @Test("With nobody chosen your heart moves you alone, and with no highest heart rate known nobody is offered")
    func nobodyIsRaced() async throws {
        let kept = RunAim.kept(in: .standard)
        defer { kept.keep(in: .standard) }
        let device = racer()
        await ride(device, 150, until: 400)
        let run = device.open(), (desk, _) = desk(device, run)
        desk.setUp(Self.bike)
        try #require(desk.hearts).choose(.nobody)
        desk.start()
        for _ in 0..<50 where run.body == nil { await device.settle() }
        #expect(run.body != nil && run.racingHeart != nil && run.racingHeart?.rider == nil && run.body?.heartRider == nil)
        await run.discard()
        device.reference = nil
        desk.setUp(Self.bike)
        #expect(desk.hearts == nil)
        device.reference = .init(maximumHeartRate: 190, restingHeartRate: 55)
        desk.setUp(Self.outdoors)
        #expect(desk.hearts == nil)
    }

    @Test("A race that nobody can judge says so, and an ordinary ride says nothing")
    func noJudge() async throws {
        let device = racer(), run = device.open(heart: Self.heart(1...100, 150))
        #expect(await run.start(Self.bike, target: .none, heart: Self.rival))
        await device.pass(run, through: 120)
        await run.finish()
        await run.save()
        let short = try #require(run.ending)
        #expect(run.heartResult == nil && RaceFinish(unjudged: short, at: device.now)?.place == [HeartWords.tooShort])
        run.leaveFinish()
        device.now += 60
        let next = device.open(heart: Self.heart(181...260, 150))
        #expect(await next.start(Self.bike, target: .none, heart: Self.rival))
        await device.pass(next, through: 580)
        await next.finish()
        await next.save()
        #expect(next.heartResult == nil)
        #expect(RaceFinish(unjudged: try #require(next.ending), at: device.now)?.place == [HeartWords.tooLittle])
        // Two minutes that were set and ridden to the end are too short as well.
        var whole = RunBody(runID: UUID(), activity: .cycling, isIndoor: true, plannedMetres: nil, plannedSeconds: 120, startedAt: Self.start, distanceSource: .typed)
        whole.heartRider = Self.rival.rider
        whole.clock.pause(at: Self.start + 120)
        #expect(RaceFinish(unjudged: whole, at: Self.start + 120)?.place == [HeartWords.tooShort])
        var ordinary = short
        ordinary.heartRider = nil
        #expect(RaceFinish(unjudged: ordinary, at: device.now) == nil)
    }

    @Test("Older rides come from Apple Health: one that this iPhone kept as well is there once, and the one to race again is found when they come")
    func olderRides() async {
        func item(_ day: Double, _ beats: Double, isKept: Bool) -> HeartsToRace.Item {
            .init(place: isKept ? .kept(UUID()) : .health(UUID()), startedAt: Self.start - day * 86_400, seconds: 1_800, beats: beats, trace: isKept ? nil : Self.rival.trace)
        }
        let kept = [item(1, 150, isKept: true), item(3, 155, isKept: true)]
        var twin = item(1, 149, isKept: false)
        twin = .init(place: twin.place, startedAt: twin.startedAt + 20, seconds: 1_790, beats: 149, trace: twin.trace)
        let older = [twin, item(9, 140, isKept: false), item(20, 160, isKept: false)]
        let hearts = HeartsToRace(.init(kept: { kept }, trace: { _ in Self.rival.trace }, older: { older }))
        hearts.raceAgain(.init(place: older[1].place, kind: .lastTime, name: "", startedAt: older[1].startedAt))
        #expect(hearts.items.count == 2 && hearts.chosen == .lastTime)
        await hearts.refresh()
        #expect(hearts.items.map(\.beats) == [150, 155, 140, 160])
        #expect(hearts.chosen == .picked && hearts.rival?.rider.place == older[1].place)
        #expect(hearts.offers.first { $0.row == .hardest }?.item == older[2])

        // The hardest that was chosen can be the last, once every ride is there.
        let last = [item(1, 165, isKept: false)], other = HeartsToRace(.init(kept: { kept.map { .init(place: $0.place, startedAt: $0.startedAt - 86_400, seconds: 1_800, beats: $0.beats) } },
                                                                          trace: { _ in Self.rival.trace }, older: { last }))
        other.choose(.hardest)
        await other.refresh()
        #expect(other.chosen == .lastTime && other.rival?.rider.startedAt == last[0].startedAt)
    }

    @Test("A distance typed at the finish is kept as it is today, and changes nothing about who won")
    func typedDistanceIsNoRace() async throws {
        let device = racer(), run = device.open(heart: Self.heart(1...400, 150))
        #expect(await run.start(Self.bike, target: .none, heart: Self.rival))
        await device.pass(run, through: 400)
        await run.finish()
        let before = run.heartResult
        run.type(metres: 14_000)
        #expect(before?.ghostWon == true && before?.isTie == true && run.heartResult == before)
        #expect(run.body?.raceResults(at: device.now).isEmpty == true)
    }

    @Test("With no heart in the first minute nobody is raced and a late one moves you alone, and with no maximum known it is an ordinary ride")
    func noHeartIsToday() async throws {
        let late = racer(), run = late.open(heart: Self.heart(62...100, 150))
        #expect(await run.start(Self.bike, target: .none, heart: Self.rival))
        #expect(run.racingHeart != nil)
        await late.pass(run, through: 61)
        #expect(run.racingHeart == nil && run.body?.heartRider == nil)
        await late.pass(run, through: 100)
        #expect(run.racingHeart?.isHeard == true && run.racingHeart?.rider == nil && run.body?.heartRider == nil)
        await run.finish()
        #expect(run.heartResult == nil)
        let unknown = racer()
        unknown.reference = nil
        let other = unknown.open(heart: Self.heart(1...20, 150))
        #expect(await other.start(Self.bike, target: .none, heart: Self.rival))
        #expect(other.racingHeart == nil && other.body?.heartRider == nil)
        #expect(await racer().open().start(Self.outdoors, target: .none, heart: Self.rival))
    }

    @Test("A bike that says how far is raced by that, and never by heart")
    func oneMeasure() async throws {
        let device = racer(measured: true), run = device.open(Self.steady(60), heart: Self.heart(1...60, 165))
        #expect(await run.start(Self.bike, target: .none, heart: Self.rival))
        #expect(run.racingHeart == nil)
        await device.pass(run, through: 60)
        #expect(run.racingHeart == nil && run.body?.heartRider == nil && run.body?.metres == 180)
    }

    @Test("Closed and opened again, the race stands where it stood, and once its ghost has been deleted your heart moves you alone")
    func heartRaceIsTakenUp() async throws {
        let device = racer(), first = device.open(heart: Self.heart(1...400, 150))
        #expect(await first.start(Self.bike, target: .none))
        await device.pass(first, through: 400)
        await first.finish()
        await first.save()
        first.leaveFinish()
        let ride = try #require(device.hearts.rides(scope: "one").first), trace = try #require(device.hearts.trace(of: ride, scope: "one"))
        let rival = HeartRival(rider: .init(place: .kept(ride.runID), kind: .lastTime, name: RaceWords.lastTime, startedAt: ride.startedAt), trace: trace)
        device.now = Self.start
        let run = device.open(heart: Self.heart(1...200, 170))
        #expect(await run.start(Self.bike, target: .none, heart: rival))
        await device.pass(run, through: 200)
        let gap = try #require(run.racingHeart).gapSeconds
        let again = device.open(heart: Self.heart(201...210, 170))
        await again.load()
        #expect(gap > 10 && again.racingHeart.map { abs($0.gapSeconds - gap) < 0.5 } == true)
        device.hearts.remove(ride.runID, scope: "one")
        let gone = device.open()
        await gone.load()
        #expect(gone.racingHeart?.isHeard == true && gone.racingHeart?.rider == nil && gone.body != nil && gone.body?.heartRider == nil)
    }

    @Test("Paused, you earn nothing and the ghost goes on")
    func heartRacePauses() async throws {
        let device = racer(), run = device.open(heart: Self.heart(1...200, 150))
        #expect(await run.start(Self.bike, target: .none, heart: Self.rival))
        await device.pass(run, through: 100)
        run.pause()
        #expect(run.racingHeart?.state.isPaused == true)
        await device.pass(run, through: 130)
        run.resume()
        #expect(run.racingHeart?.state.isPaused == false)
        await device.pass(run, through: 200)
        #expect(run.racingHeart.map { abs($0.gapSeconds + 30) < 2 } == true)
    }

    // MARK: - Running

    @Test("Six kilometres are two hundred points, and what is sent is taken")
    func track() async throws {
        let device = Device(), run = device.open(stride(from: 10, through: 2_000, by: 10).map { .init(second: Double($0), metres: Double($0) * 3) })
        #expect(await run.start(Self.outdoors, target: .metres(6_000)))
        for second in stride(from: 10, through: 2_000, by: 10) {
            device.now = Self.start + Double(second)
            device.script.play(through: Double(second), startedAt: Self.start)
            await device.settle()
        }
        await run.finish()
        await run.save()
        let sent = try APIJSONCoding.decode(ActivityTrackSubmission.self, from: try #require(device.server.tracks.first))
        #expect(sent.metres.count == 200 && sent.metres.last == 6_000 && sent.validate() == nil)
        #expect(try device.server.submissions().map(\.distanceMetres) == [6_000])
        #expect(run.saved == .accepted(activityID: ActivityAwards.activityID(foundingRecordID: "health-" + ScriptedRecorder.healthID)))
        #expect(device.kept("run-").isEmpty && device.kept("draft").isEmpty)
    }

    @Test("A pause stops the time that is paid, and never the race")
    func pause() async throws {
        let device = Device(), run = device.open(Self.steady(60) + [.init(second: 95, metres: 195)])
        _ = await run.start(Self.outdoors, target: .none)
        await device.pass(run, through: 60)
        run.pause()
        await device.pass(run, through: 90)
        run.resume()
        await device.pass(run, through: 95)
        let body = try #require(run.body)
        #expect(body.clock.activeSeconds(at: device.now) == 65 && body.clock.raceSeconds(at: device.now) == 95)
        #expect(body.track == [30, 60, 90, 120, 150, 180, 180, 180, 180] && body.metres == 195)
        #expect(device.recorder.asked == ["start", "pause", "resume"])
        await run.finish()
        await run.save()
        let sent = try #require(try device.server.submissions().first)
        #expect(sent.activeSeconds == 65 && sent.endedAt.timeIntervalSince(sent.startedAt) == 95)
    }

    @Test("The ghost runs through a pause, and is where it was when the app opens again")
    func raced() async throws {
        let device = Device(), run = device.open(Self.steady(60))
        // As quick as you are, until you stop.
        let ghost = Ghost(kind: .lastTime, name: "Last time", raceSeconds: 100, distanceMetres: 300, headStartMetres: 0)
        #expect(await run.start(Self.outdoors, target: .none, against: ghost))
        await device.pass(run, through: 60)
        #expect(run.body?.race?.gap(at: 60) == 0)
        run.pause()
        await device.pass(run, through: 70)
        #expect(run.body?.race?.gap(at: 70) == -30)

        let again = device.open()
        await again.load()
        #expect(again.body?.race?.gap(at: 70) == -30 && again.body?.race?.isPaused == true)
        // Another one waits just ahead, and sets off with you.
        again.race(.pace(300, kit: .running))
        again.resume()
        // Worked out from the time of day, so the last decimals differ from one minute to the next.
        #expect(abs((again.body?.race?.gap(at: 70) ?? 0) + 9) < 0.001)
        await again.discard()
    }

    /// The server here is one from before it: it reads the track, and takes no notice of who won.
    @Test("Who won goes beside the run's track, and a server that knows nothing of it saves the run all the same")
    func whoWon() async throws {
        let device = Device(), run = device.open(Self.steady(100))
        let quicker = Ghost(kind: .lastTime, name: "Last time", raceSeconds: 100, distanceMetres: 350, headStartMetres: 0)
        #expect(await run.start(Self.outdoors, target: .none, against: quicker))
        await device.pass(run, through: 100)
        await run.finish()
        #expect(run.stillToSend == [Self.start])
        await run.save()
        #expect(device.server.winners == ["ghost"])
        let sent = try JSONSerialization.jsonObject(with: try #require(device.server.tracks.first)) as? [String: Any]
        #expect(sent.map { Set($0.keys) } == ActivityTrackSubmission.keys)
        #expect(run.saved == .accepted(activityID: ActivityAwards.activityID(foundingRecordID: "health-" + ScriptedRecorder.healthID)))
        run.leaveFinish()
        #expect(device.kept("run-").isEmpty && run.stillToSend == [])

        let alone = Device()
        await finished(alone).save()
        #expect(alone.server.winners == ["nobody"])
    }

    @Test("Medals run from START, and one switched on while paused is where its own run was by then")
    func medalsAlong() async throws {
        let device = Device(), run = device.open(Self.steady(60))
        func medal(_ medal: Medal, _ metres: Double) -> MedalGhost {
            MedalGhost(medal: medal, ghost: Ghost(kind: .past(id: medal.rawValue), name: "", raceSeconds: 100, distanceMetres: metres, headStartMetres: 0,
                                                  runID: medal.rawValue))
        }
        #expect(await run.start(Self.outdoors, target: .none, against: nil, medals: [medal(.gold, 310)]))
        await device.pass(run, through: 60)
        #expect(run.body?.race?.instant(atRaceSeconds: 60).medals.map(\.metres) == [186])
        run.pause()
        run.race(medals: [medal(.gold, 310), medal(.bronze, 290)])

        let again = device.open()
        await again.load()
        #expect(again.body?.race?.instant(atRaceSeconds: 60).medals.map(\.metres) == [186, 174])
        await again.discard()
    }

    @Test("Its panel is told of every second, of each turn, and once of going past the ghost")
    func moments() async {
        // Thirty metres behind at half a minute, and quicker from then on.
        let device = Device()
        let run = device.open((1...60).map { second in
            let metres: Double = second <= 30 ? Double(second) * 2 : 60 + Double(second - 30) * 5
            return .init(second: Double(second), metres: metres)
        })
        var told: [RunPanelPacing.Moment] = []
        run.moved = { told.append($0) }
        #expect(!run.hasLooked)
        await run.load()
        #expect(run.hasLooked && told == [.turned])
        let ghost = Ghost(kind: .lastTime, name: "Last time", raceSeconds: 100, distanceMetres: 300, headStartMetres: 0)
        #expect(await run.start(Self.outdoors, target: .none, against: ghost))
        #expect(told.count == 2 && told.last == .turned)
        await device.pass(run, through: 60)
        #expect(told.filter { $0 == .tookTheLead }.count == 1 && !told.contains(.lostTheLead) && told.filter { $0 == .tick }.count >= 55)
        told = []
        run.pause()
        run.resume()
        // It takes one last reading as it pauses.
        #expect(told == [.tick, .turned, .turned])
        await run.discard()
        #expect(told.last == .turned && run.reading(at: device.now) == nil)
    }

    @Test("With no distance there is nobody to race")
    func notRaced() async throws {
        let device = Device()
        device.isMeasured = false
        let run = device.open()
        _ = await run.start(Self.outdoors, target: .none, against: Ghost.justAhead(kit: .running),
                            medals: [MedalGhost(medal: .gold, ghost: .pace(300, kit: .running))])
        await device.pass(run, through: 20)
        let race = try #require(run.body?.race)
        #expect(race.race.ghost == nil && race.gap(at: 20) == nil && race.medals.isEmpty)
        // The road goes by all the same, at an ordinary pace, and is no distance.
        #expect(race.instant(atRaceSeconds: 20).you > 40 && run.body?.metres == nil)
        await run.discard()
    }

    @Test("The five zones add up to the clock, with a gap in the readings")
    func zones() async throws {
        let device = Device()
        device.reference = .init(maximumHeartRate: 190, restingHeartRate: 60)
        let run = device.open(heart: [.init(second: 10, beats: 150), .init(second: 15, beats: 150)])
        _ = await run.start(Self.outdoors, target: .none)
        await device.pass(run, through: 60)
        #expect(run.body?.zones.seconds == [10, 50, 0, 0, 0])
    }

    @Test("With nothing to measure it there is a clock, and the distance is typed")
    func typed() async throws {
        let device = Device()
        device.isMeasured = false
        let run = device.open()
        _ = await run.start(.init(activity: .running, isIndoor: true), target: .metres(3_000))
        await device.pass(run, through: 90)
        #expect(run.signal == nil && run.body?.metres == nil && run.preview == .noDistance)
        device.now = Self.start + 1_080
        await run.finish()
        run.type(metres: 30_000)
        #expect(run.preview == .checkDistance)
        run.type(metres: 3_000)
        guard case .figures = run.preview else { Issue.record("No figures for a typed distance"); return }
        await run.save()
        let sent = try APIJSONCoding.decode(ActivityTrackSubmission.self, from: try #require(device.server.tracks.first))
        #expect(sent.metres.isEmpty && sent.distanceSource == .typed && sent.distanceMetres == 3_000 && sent.isIndoor)
    }

    /// The first fix stood still, so it is 0 and not nothing.
    @Test("With no distance it is not saved, and waits for one with the app closed and opened too", arguments: [nil, 0] as [Double?])
    func waitsForADistance(measured: Double?) async throws {
        let device = Device()
        device.isMeasured = measured != nil
        let run = device.open(measured.map { [ScriptedRun.Distance(second: 5, metres: $0)] } ?? [])
        _ = await run.start(Self.outdoors, target: .seconds(1_200))
        await device.pass(run, through: 90)
        await run.finish()
        #expect(run.asksHowFar && run.preview == .noDistance)
        await run.save()
        #expect(run.isFinishing && run.saved == nil && run.unsent.isEmpty && device.server.runs.isEmpty)

        let again = device.open()
        await again.load()
        #expect(again.isFinishing && again.asksHowFar && again.body?.runID == run.body?.runID && again.body?.clock.activeSeconds(at: device.now) == 90)
        again.type(metres: 300)
        await again.save()
        #expect(try device.server.submissions().map(\.distanceMetres) == [300])
    }

    @Test("Keep going takes back what was typed, and whatever was measuring it has the word again")
    func keepsWhatMeasuresIt() async throws {
        let device = Device(), run = device.open([.init(second: 5, metres: 0), .init(second: 30, metres: 60)])
        #expect(await run.start(Self.outdoors, target: .metres(5_000)))
        let source = run.body?.distanceSource
        await device.pass(run, through: 10)
        await run.finish()
        run.type(metres: 5_000)
        #expect(run.body?.distance == 5_000 && run.body?.distanceSource == .typed)
        run.keepGoing()
        await device.pass(run, through: 30)
        #expect(run.body?.distance == 60 && run.body?.distanceSource == source && source != .typed)
        await run.finish()
        #expect(!run.asksHowFar)
    }

    @Test("Only the current Watch controls a joined row and a repeated Save leaves one measured row in the outbox")
    func wristRowCommands() async throws {
        let device = Device(), link = ScriptedMachineLink()
        let machine = MachineSession(link: link, known: KnownMachines(in: BodyFigures(folder: device.folder)), followsTime: false, now: { device.now })
        let run = device.open(machine: machine)
        machine.open(for: .rowing)
        link.onInput?(.ready)
        link.hear(ScriptedMachineLink.machine, "PM5 430501610 Row", isConcept2: true, signal: -70)
        machine.pick(ScriptedMachineLink.machine)
        link.onInput?(.linked(ScriptedMachineLink.machine))
        func invite() throws -> BesideState {
            run.offerRow(metres: 5_000, ghost: nil, recorder: .pad) { id in
                _ = await run.start(.init(activity: .rowing, isIndoor: true), target: .metres(5_000), watchOffer: id)
            }
            return try #require(run.offeredRow)
        }
        let cancelled = try invite()
        run.cancelRowOffer()
        let pending = try invite()
        await run.takeRowCommand(.init(cancelled, action: .start, at: run.now))
        #expect(run.body == nil && run.offeredRow == pending)
        var withdrew = false
        run.moved = { _ in withdrew = run.offeredRow == nil && run.body == nil }
        device.whilePreparing = { run.cancelRowOffer() }
        await run.takeRowCommand(.init(pending, action: .start, at: run.now))
        #expect(withdrew && run.body == nil && run.offeredRow == nil)
        run.moved = nil
        device.whilePreparing = nil
        let ready = try invite()
        #expect(ready.row?.phase == .setup && ready.row?.rowerConnected == true)
        let invitation = try #require(ready.data)
        #expect(BesideState(invitation)?.row?.recorder == .pad)
        device.now += 25
        let start = BesideRowCommand(ready, action: .start, at: run.now)
        await run.takeRowCommand(start)
        await run.takeRowCommand(start)
        #expect(run.offeredRow == nil && run.body?.clock.startedAt == device.now)
        #expect(run.body?.runID.uuidString.lowercased() == ready.workoutID)
        run.pause()

        func state() throws -> BesideState {
            let body = try #require(run.body)
            return BesideState(body, row: run.wristRow)
        }
        func row(_ seconds: ClosedRange<Int>) async {
            for second in seconds {
                device.now += 1
                link.say(metres: Double(second * 4), seconds: Double(second))
                await device.settle()
                machine.tick()
                run.tick()
            }
        }

        let pausedAtZero = try state()
        #expect(pausedAtZero.row?.phase == .live && pausedAtZero.pausedAt != nil)
        device.now += 1
        await run.takeRowCommand(.init(pausedAtZero, action: .resume, at: run.now))
        #expect(run.body?.clock.isPaused == false)
        await row(1...30)
        let live = try state()
        #expect(live.row?.phase == .live && live.metres == 120)
        let other = BesideState(workoutID: "another-row", kind: .row, startedAt: live.startedAt, countsFrom: live.countsFrom, row: live.row)
        await run.takeRowCommand(.init(other, action: .finish, at: run.now))
        await run.takeRowCommand(.init(live, action: .finish, at: run.now - 9))
        #expect(!run.isFinishing && run.body?.clock.isPaused == false)

        await run.takeRowCommand(.init(live, action: .pause, at: run.now))
        let paused = try state()
        #expect(paused.pausedAt == run.now)
        device.now += 2
        await run.takeRowCommand(.init(paused, action: .resume, at: run.now))
        #expect(run.body?.clock.isPaused == false)
        await row(31...31)
        // A fresh press on the old clock must also be ignored.
        await run.takeRowCommand(.init(live, action: .finish, at: run.now))
        #expect(!run.isFinishing)
        await row(32...60)
        let current = try state()
        await run.takeRowCommand(.init(current, action: .finish, at: run.now))
        let finish = try state()
        #expect(finish.row?.phase == .finish && finish.metres == 240)

        device.server.answer = .noSignal
        device.now += 1
        let save = BesideRowCommand(finish, action: .save, at: run.now)
        await run.takeRowCommand(save)
        await run.takeRowCommand(save)
        #expect(run.saved == .waitingForSignal && run.unsent.count == 1 && run.body == nil)
        #expect(try device.files.readDraft(scope: device.scope) == nil)
        device.server.answer = .ok
        await run.sendUnsent()
        let sent = try device.server.submissions()
        #expect(run.unsent.isEmpty && sent.count == 1)
        #expect(sent.first?.distanceMetres == 240 && sent.first?.activeSeconds == 60)
    }

    private static let bike = WorkoutRecordingKind(activity: .cycling, isIndoor: true)

    @Test("A gym bike's ride is saved without its distance, and outdoors one is not", arguments: [true, false])
    func rideWithNoDistance(isIndoor: Bool) async throws {
        let device = Device()
        device.isMeasured = false
        let run = device.open()
        _ = await run.start(.init(activity: .cycling, isIndoor: isIndoor), target: .seconds(1_800))
        device.now = Self.start + 1_800
        await run.finish()
        #expect(run.asksHowFar)
        await run.save()
        guard isIndoor else { #expect(run.isFinishing && device.server.runs.isEmpty); return }
        let paid = try #require(try device.server.submissions().first)
        #expect(run.body == nil && paid.distanceMetres == nil && paid.averageWatts == nil && paid.method == .durationEstimate)
    }

    @Test("A gym's bike is paid by its watts, and how far it went goes in its track alone")
    func indoorRide() async throws {
        let device = Device(), run = device.open(stride(from: 5, through: 100, by: 5).map { .init(second: Double($0), metres: Double($0) * 8) })
        #expect(await run.start(Self.bike, target: .none))
        for second in 1...100 {
            await device.pass(run, through: second)
            run.hear(MachineReading(cadence: 90, watts: 201), at: device.now)
        }
        #expect(run.body?.turns?.perMinute(at: device.now) == 90)
        await run.finish()
        #expect(!run.asksWatts)
        await run.save()
        let paid = try #require(try device.server.submissions().first)
        #expect(paid.distanceMetres == nil && paid.method == .performancePower && abs((paid.averageWatts ?? 0) - 201) < 0.001)
        let track = try APIJSONCoding.decode(ActivityTrackSubmission.self, from: try #require(device.server.tracks.first))
        #expect(track.metres.last == 800 && track.isIndoor && track.validate() == nil)
        #expect(device.recorder.finished?.power.isEmpty == false)
        // In the diary too, so that it is never metres on the road.
        #expect(String(decoding: try #require(device.server.outings.first), as: UTF8.self).contains(DiaryOutingKind.indoorCycling.rawValue))
    }

    @Test("A bike that says nothing is paid by the watts that are typed, and by its time without them", arguments: [150, nil] as [Double?])
    func typedRide(watts: Double?) async throws {
        let device = Device()
        device.isMeasured = false
        let run = device.open()
        _ = await run.start(Self.bike, target: .metres(20_000))
        device.now = Self.start + 1_800
        await run.finish()
        guard case .figures(let byItsTime) = run.preview else { Issue.record("No figures for its time"); return }
        run.type(metres: 20_000)
        #expect(run.preview == .figures(byItsTime))
        run.type(watts: 5_000)
        #expect(run.asksHowFar && run.asksWatts && run.body?.typedWatts == nil)
        run.type(watts: watts)
        guard case .figures(let shown) = run.preview else { Issue.record("No figures for a typed ride"); return }
        #expect(watts == nil ? shown == byItsTime : shown.total > byItsTime.total)
        let track = RunSender.track(try #require(run.body), recordID: "a")
        #expect(track.isIndoor && track.distanceMetres == 20_000 && track.metres.isEmpty)
        await run.save()
        let paid = try #require(try device.server.submissions().first)
        #expect(paid.distanceMetres == nil && paid.averageWatts == watts && paid.activeSeconds == 1_800)
        #expect(paid.method == (watts == nil ? .durationEstimate : .performancePower))
        // A figure somebody typed is not a measurement, so Health is not given it as one.
        #expect(device.recorder.finished?.power.isEmpty == true)
    }

    @Test("Outdoors a ride is paid by how far it went")
    func outdoorRide() async throws {
        let device = Device(), run = device.open(stride(from: 5, through: 100, by: 5).map { .init(second: Double($0), metres: Double($0) * 8) })
        #expect(await run.start(.init(activity: .cycling, isIndoor: false), target: .none))
        await device.pass(run, through: 100)
        await run.finish()
        #expect(!run.asksWatts)
        await run.save()
        let paid = try #require(try device.server.submissions().first)
        #expect(paid.distanceMetres == 800 && paid.averageWatts == nil && paid.method == .performanceDistance && paid.activity == .cycling)
    }

    @Test("Closed at any moment, it is there again and goes on without a tap")
    func takenUpAgain() async throws {
        let device = Device(), run = device.open(Self.steady(60))
        _ = await run.start(Self.outdoors, target: .metres(5_000))
        await device.pass(run, through: 60)
        let id = run.body?.runID
        // Closed for a minute, with ten seconds at most not on the disk.
        device.now = Self.start + 120
        let again = device.open([.init(second: 125, metres: 375)])
        await again.load()
        #expect(again.body?.runID == id && device.script.distance.startedFrom == again.body?.metres)
        #expect(device.recorder.asked == ["recover"])
        await device.pass(again, through: 125)
        let body = try #require(again.body)
        #expect(body.metres == 375 && body.clock.activeSeconds(at: device.now) == 125 && body.track.count == 12)
        #expect(zip(body.track, body.track.dropFirst()).allSatisfy { $0 < $1 })
        #expect(body.zones.seconds.reduce(0, +) == 125)
    }

    @Test("Discard leaves nothing here and nothing in Health")
    func discard() async {
        let device = Device(), run = await finished(device)
        await run.discard()
        #expect(device.kept("run-").isEmpty && device.kept("draft").isEmpty && device.kept("route").isEmpty)
        #expect(device.recorder.asked.last == "discard" && device.server.runs.isEmpty && !run.hasPage)
    }

    @Test("Health that never answers START holds up neither this run nor the next, whose session a late answer leaves alone",
          .timeLimit(.minutes(1)), arguments: [ActivityType.running, .cycling, .rowing, .swimming])
    func startIsSilent(_ activity: ActivityType) async throws {
        let device = Device(), run = device.open(healthWait: .milliseconds(20)), kind = WorkoutRecordingKind(activity: activity, isIndoor: false)
        let recorder = device.recorder
        recorder.hangsAtStart = true
        defer { recorder.hangsAtStart = false }
        #expect(await run.start(kind, target: .none))
        await run.discard()
        #expect(run.body == nil && recorder.state == .idle)
        #expect(await run.start(kind, target: .none))
        let next = try #require(run.body?.runID)
        recorder.hangsAtStart = false
        let limit = ContinuousClock.now + .seconds(10)
        while run.health != .running, ContinuousClock.now < limit { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(run.body?.runID == next && run.health == .running && recorder.asked == ["start", "discard", "start"])
        device.now += 60
        await run.finish()
        run.type(metres: 200)
        await run.save()
        #expect(device.server.runs.count == 1 && run.unsent.isEmpty)
    }

    @Test("A run thrown away while Health is silent makes room for the next at once", .timeLimit(.minutes(1)))
    func thrownAwayAtOnce() async throws {
        let device = Device(), run = device.open(healthWait: .seconds(30)), recorder = device.recorder
        recorder.hangsAtStart = true
        defer { recorder.hangsAtStart = false }
        let first = Task { await run.start(Self.outdoors, target: .none) }
        while recorder.asked.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        let pressed = ContinuousClock.now
        await run.discard()
        _ = await first.value
        recorder.hangsAtStart = false
        #expect(await run.start(Self.outdoors, target: .none))
        #expect(ContinuousClock.now - pressed < .seconds(10))
        #expect(run.body != nil && recorder.asked == ["start", "discard", "start"])
    }

    @Test("Opened again, it goes on though Health never says whether it still has the session", .timeLimit(.minutes(1)))
    func recoveryIsSilent() async throws {
        let device = Device(), run = device.open(Self.steady(60))
        _ = await run.start(Self.outdoors, target: .none)
        await device.pass(run, through: 60)
        let id = run.body?.runID, again = device.open(healthWait: .milliseconds(20)), recorder = device.recorder
        recorder.hangsAtStart = true
        defer { recorder.hangsAtStart = false }
        await again.load()
        #expect(again.hasLooked && again.body?.runID == id)
        #expect(recorder.asked == ["recover"] && recorder.state == .idle)
    }

    @Test("One live workout on a device: a lift does not begin over a run, nor a run over a lift")
    func oneAtATime() async throws {
        let device = Device(), run = device.open()
        // They come when they come, and are written into the draft.
        device.server.hasFigures = false
        _ = await run.start(Self.outdoors, target: .none)
        let before = try device.files.readDraft(scope: "one")
        await #expect(throws: LiveWorkoutStore.RunIsGoing.self) { try await device.lift().start(routineID: "push-a") }
        #expect(try device.files.readDraft(scope: "one") == before)
        #expect(await run.start(Self.outdoors, target: .none) == false)
    }

    // MARK: - A time

    @Test("A run of fifteen minutes has its notice at the end of them, and a run with a distance has none")
    func itIsSetAtTheEndOfTheTime() async {
        let device = Device(), run = device.open()
        #expect(await run.start(Self.outdoors, target: .seconds(900)))
        #expect(device.notice.endsAt == Self.start + 900 && device.notice.said == ["15 min done: Keep going, or press FINISH."])
        #expect(run.body?.target == .seconds(900))
        await run.discard()
        #expect(device.notice.endsAt == nil)
        #expect(await run.start(Self.outdoors, target: .metres(5_000)))
        #expect(device.notice.endsAt == nil && device.notice.said.count == 1)
        await run.discard()
    }

    @Test("A pause takes the notice back, and it comes later by as much")
    func aPauseTakesItBack() async {
        let device = Device(), run = device.open()
        _ = await run.start(Self.outdoors, target: .seconds(900))
        device.now = Self.start + 600
        run.pause()
        #expect(device.notice.endsAt == nil)
        device.now = Self.start + 900
        run.resume()
        #expect(device.notice.endsAt == Self.start + 1_200)
        await run.finish()
        #expect(device.notice.endsAt == nil)
        run.keepGoing()
        #expect(device.notice.endsAt == Self.start + 1_200)
        await run.discard()
    }

    @Test("It is told once, however often the app is closed after it")
    func itIsToldOnce() async {
        let device = Device(), run = device.open()
        _ = await run.start(Self.outdoors, target: .seconds(900))
        // Closed until two minutes past the time: the notice has said it, and the app does not say it again.
        device.now = Self.start + 1_020
        let again = device.open()
        await again.load()
        #expect(again.body?.toldTimeIsUp == true && device.rings == 0 && device.notice.said.count == 1 && device.notice.endsAt == nil)
        again.pause()
        again.resume()
        let third = device.open()
        await third.load()
        #expect(third.body?.toldTimeIsUp == true && device.rings == 0 && device.notice.said.count == 1)
        await third.discard()
    }

    @Test("With the app open it says so itself at the moment, and the run goes on")
    func theRunGoesOn() async {
        let device = Device(), run = device.open()
        _ = await run.start(Self.outdoors, target: .seconds(900))
        device.now = Self.start + 899
        run.tick()
        #expect(device.rings == 0)
        for second in [900.0, 901, 960, 1_020] {
            device.now = Self.start + second
            run.tick()
        }
        #expect(device.rings == 1 && run.body?.clock.isPaused == false && run.body?.finishPressedAt == nil)
        #expect(run.reading(at: device.now).map(RunNumbers.init)?.clock == "17:00")
        await run.discard()
    }

    // MARK: - The finish

    @Test("Nothing beside the clock moves as 9:59 becomes 10:00, nor the heart as 99 becomes 100")
    func nothingMovesWithALongerFigure() {
        func page(_ seconds: Double, beats: Double) -> RunNumbers {
            let now = Self.start.addingTimeInterval(seconds)
            return RunNumbers(RunReading(body: RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: nil, plannedSeconds: 900,
                                                       startedAt: Self.start, distanceSource: .gps),
                                         now: now, signal: .good, heart: HeartRateReading(beats: beats, at: now)))
        }
        func size(_ view: some View) -> CGSize { UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 370, height: 1_000)) }
        let before = page(599, beats: 99), after = page(600, beats: 100)
        #expect(before.clock == "9:59" && after.clock == "10:00" && before.beats == "99" && after.beats == "100")
        #expect(size(RunLead(page: before).frame(width: 200)).height == size(RunLead(page: after).frame(width: 200)).height)
        #expect(size(TrainRunPaused.heart(before)) == size(TrainRunPaused.heart(after)))
    }

    @Test("Two minutes reading the finish, and Keep going, are a pause")
    func keepGoing() async {
        let device = Device(), run = await finished(device)
        device.now += 120
        run.keepGoing()
        device.now += 10
        run.tick()
        #expect(run.body?.clock.activeSeconds(at: device.now) == 110 && run.body?.clock.raceSeconds(at: device.now) == 230)
        #expect(run.body?.save == .running && run.body?.finishPressedAt == nil)
    }

    @Test("Left going all night it ended half an hour after the last metre, and the player can say better, or go on", arguments: [false, true])
    func leftGoing(isPaused: Bool) async throws {
        let device = Device(), run = device.open(Self.steady(100))
        #expect(await run.start(Self.outdoors, target: .none))
        await device.pass(run, through: 100)
        device.now += 9 * 3_600
        // The app was away all night, or the first thing pressed in the morning is PAUSE.
        run.tick()
        if isPaused { run.pause() }
        await run.finish()
        #expect(run.asksHowLong && run.body?.clock.activeSeconds(at: device.now) == 1_900)
        run.keepGoing()
        #expect(!run.asksHowLong && run.body?.clock.activeSeconds(at: device.now) == 32_500)

        await run.finish()
        #expect(!run.asksHowLong)
        run.type(seconds: 60)
        #expect(run.body?.clock.activeSeconds(at: device.now) == 32_500, "they said they were at it all along")
        await run.discard()
    }

    @Test("What is sent of one left going is as long as the player said, and so are its track and its place in Health")
    func leftGoingIsSent() async throws {
        let device = Device(), run = device.open(Self.steady(100))
        #expect(await run.start(Self.outdoors, target: .none))
        await device.pass(run, through: 100)
        device.now += 9 * 3_600
        await run.finish()

        // The app is closed on the page, and opened.
        let again = device.open()
        await again.load()
        #expect(again.asksHowLong)
        again.type(seconds: 120)
        await again.save()
        let sent = try #require(try device.server.submissions().first)
        let track = try APIJSONCoding.decode(ActivityTrackSubmission.self, from: try #require(device.server.tracks.first))
        #expect(sent.activeSeconds == 120 && track.activeSeconds == 120 && track.metres.count == 12 && track.validate() == nil)
        #expect(track.endedAt == Self.start + 120 && sent.distanceMetres == 300)
    }

    @Test("A run says which plan it was started from and the time that was set, with the app closed on the way and an answer lost, and any other says nothing")
    func plan() async throws {
        let device = Device(), run = device.open(Self.steady(60))
        #expect(await run.start(Self.outdoors, target: .seconds(600), planID: "last-night"))
        await device.pass(run, through: 60)
        let again = device.open()
        await again.load()
        await again.finish()
        device.server.answer = .lost
        await again.save()
        device.server.answer = .ok
        await again.sendUnsent()
        #expect(device.server.plans == ["last-night", "last-night"])
        #expect(await again.start(Self.outdoors, target: .none))
        device.now += 60
        await again.finish()
        again.type(metres: 300)
        await again.save()
        #expect(device.server.plans == ["last-night", "last-night", nil] && device.server.targets == ["600.0 s", "600.0 s", nil])
    }

    @Test("A heart at work is a sign that it goes on, and one at rest is none")
    func heartAtWork() async {
        let device = Device()
        device.isMeasured = false
        device.reference = .init(maximumHeartRate: 190, restingHeartRate: 60)
        let run = device.open(heart: [.init(second: 10, beats: 150), .init(second: 60, beats: 62)])
        _ = await run.start(.init(activity: .cycling, isIndoor: true), target: .none)
        await device.pass(run, through: 70)
        #expect((run.body?.signs?.last).map { $0 >= Self.start + 10 && $0 < Self.start + 60 } == true)
        await run.discard()
    }

    @Test("Finish pressed and never saved is offered again, and never sent by itself")
    func leftOnTheFinish() async {
        let device = Device()
        _ = await finished(device)
        device.now += 12 * 3_600
        let again = device.open()
        await again.load()
        await again.sendUnsent()
        #expect(again.isFinishing && again.unsent.isEmpty && device.server.runs.isEmpty)
        #expect(again.body?.clock.activeSeconds(at: device.now) == 100)
    }

    @Test("From every step it goes on to one run, with the same bytes")
    func resumesFromEveryStep() async throws {
        let device = Device(), run = await finished(device)
        device.server.answer = .noSignal
        await run.save()
        guard case .submissionWritten(let bytes)? = try device.files.unsentRuns(scope: "one").first?.body.save else {
            Issue.record("The bytes were not on the disk before they were sent")
            return
        }
        let kept = try #require(try device.files.unsentRuns(scope: "one").first), id = "health-" + ScriptedRecorder.healthID
        device.server.answer = .ok
        let answer = try #require(kept.body.healthAnswer)
        let steps: [(RunSaveStep, sends: Int, tracks: Int)] = [
            (.saving, 1, 1), (.healthAnswered(answer), 1, 1), (.submissionWritten(bytes), 1, 1), (.accepted(recordID: id), 0, 1), (.trackSent, 0, 0), (.done, 0, 0),
        ]
        for (step, sends, tracks) in steps {
            var body = kept.body
            body.save = step
            try device.files.writeUnsent(RunDraft(deviceID: "d", revision: 9, updatedAt: device.now, body: body), scope: "one")
            let runs = device.server.runs.count, sent = device.server.tracks.count, again = device.open()
            await again.load()
            await again.sendUnsent()
            #expect(device.server.runs.count - runs == sends && device.server.tracks.count - sent == tracks, "\(step)")
            #expect(device.kept("run-").isEmpty, "\(step)")
        }
        #expect(Set(device.server.runs) == [bytes])
    }

    @Test("On a new iPhone, filled from a backup, it is sent as it would have been, and Health is given no second one", arguments: [true, false])
    func newPhone(hasFigures: Bool) async throws {
        let old = Device(), new = Device()
        old.server.hasFigures = hasFigures
        old.reference = .init(maximumHeartRate: 190, restingHeartRate: 60)
        let run = old.open(Self.steady(100), heart: [.init(second: 10, beats: 150), .init(second: 15, beats: 150)])
        #expect(await run.start(Self.outdoors, target: .none))
        await old.pass(run, through: 100)
        await run.finish()
        old.server.answer = .noSignal
        await run.save()
        try FileManager.default.restoreBackup(of: old.folder, to: new.folder)
        let kept = try #require(try new.files.unsentRuns(scope: "one").first?.body)
        #expect(kept.figures == nil && kept.zones == HeartZoneClock() && kept.distance == 300)
        #expect(run.unsent.first.map { $0.zones == HeartZoneClock() } == false)
        (old.now, new.now) = (old.now + 86_400, old.now + 86_400)
        let next = new.open()
        await next.load()
        #expect(next.unsent.count == 1 && next.body == nil)
        await next.sendUnsent()
        #expect(!new.recorder.asked.contains("finish"))
        (old.server.answer, old.server.hasFigures) = (.ok, true)
        await run.sendUnsent()
        #expect(try new.server.submissions() == old.server.submissions() && new.server.runs.count == 1)
        #expect(try new.server.tracks.map { try APIJSONCoding.decode(ActivityTrackSubmission.self, from: $0) }
            == old.server.tracks.map { try APIJSONCoding.decode(ActivityTrackSubmission.self, from: $0) })
        for device in [old, new] { #expect(device.kept("run-").isEmpty && device.kept("copy").isEmpty) }
    }

    @Test("Paid, with its track still to go: a new iPhone sends the track and is paid nothing twice")
    func copyStaysForTheTrack() async throws {
        let old = Device(), new = Device(), run = await finished(old)
        old.server.track = 503
        await run.save()
        #expect(old.server.runs.count == 1 && old.kept("run-").count == 1 && old.kept("copy").count == 1)
        try FileManager.default.restoreBackup(of: old.folder, to: new.folder)
        new.now = old.now + 86_400
        let next = new.open()
        await next.load()
        await next.sendUnsent()
        #expect(new.server.runs.isEmpty && new.server.tracks.count == 1 && new.server.outings.count == 1)
        #expect(new.kept("run-").isEmpty && new.kept("copy").isEmpty)
    }

    @Test("Once its track is sent no backup has it, though its place in the diary still waits")
    func copyGoesWithTheTrack() throws {
        let device = Device()
        var body = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: nil, startedAt: device.now, distanceSource: .gps)
        body.save = .accepted(recordID: "health-1")
        try device.files.writeUnsent(RunDraft(deviceID: "d", revision: 1, updatedAt: device.now, body: body), scope: "one")
        #expect(device.kept("copy").count == 1)
        body.save = .trackSent
        try device.files.writeUnsent(RunDraft(deviceID: "d", revision: 2, updatedAt: device.now, body: body), scope: "one")
        #expect(device.kept("run-").count == 1 && device.kept("copy").isEmpty)
    }

    @Test("Refused by Health it is sent under Ironroad's own ID")
    func refused() async throws {
        let device = Device(), run = await finished(device)
        let id = try #require(run.body?.runID.uuidString.lowercased())
        device.recorder.answer = .refused
        await run.save()
        #expect(try device.server.submissions().map(\.submissionID) == ["health-" + id])
        #expect(device.server.outings.count == 1)
    }

    @Test("Health that never answers holds nothing up, and brings no second outing")
    func noAnswer() async throws {
        let device = Device(), run = await finished(device, healthWait: .milliseconds(20))
        let id = try #require(run.body?.runID.uuidString.lowercased())
        device.recorder.hangs = true
        await run.save()
        #expect(try device.server.submissions().map(\.submissionID) == ["health-" + id])
        #expect(device.server.outings.isEmpty)
    }

    @Test("Health that answers once the next run has begun: nothing is sent a second time, and that run goes on")
    func lateAnswer() async throws {
        let device = Device(), run = await finished(device, healthWait: .milliseconds(20))
        device.recorder.hangs = true
        await run.save()
        run.leaveFinish()
        #expect(await run.start(Self.outdoors, target: .none))
        let next = run.body?.runID
        device.recorder.hangs = false
        try await Task.sleep(for: .milliseconds(100))
        await run.sendUnsent()
        #expect(run.health == .running && run.body?.runID == next)
        #expect(device.server.runs.count == 1 && device.server.outings.isEmpty && run.unsent.isEmpty)
    }

    @Test("With no signal it waits, nothing waits for it, and it goes by itself")
    func anUnsentRunHoldsNothingUp() async throws {
        let device = Device(), first = await finished(device)
        device.server.answer = .noSignal
        await first.save()
        #expect(first.saved == .waitingForSignal && first.unsent.count == 1 && first.body == nil)
        #expect(try device.files.readDraft(scope: "one") == nil)
        first.leaveFinish()
        #expect(await first.start(Self.outdoors, target: .none))
        device.now += 60
        await first.finish()
        first.type(metres: 200)
        await first.save()
        #expect(first.unsent.count == 2)
        device.server.answer = .ok
        await first.sendUnsent()
        #expect(first.unsent.isEmpty && device.server.runs.count == 2 && device.kept("run-").isEmpty)
        // Each says for itself what became of it, the first one too.
        let told = device.trial.text.components(separatedBy: "{").dropFirst()
        #expect(told.count == 2 && told.allSatisfy { $0.contains("save submission ok") })
    }

    @Test("A lost answer sends the same bytes again")
    func lostAnswer() async {
        let device = Device(), run = await finished(device)
        device.server.answer = .lost
        await run.save()
        #expect(run.saved == .waitingForSignal)
        device.server.answer = .ok
        await run.sendUnsent()
        #expect(device.server.runs.count == 2 && Set(device.server.runs).count == 1)
        guard case .accepted? = run.saved else { Issue.record("\(String(describing: run.saved))"); return }
    }

    @Test("Closed between writing it down as saved and taking the draft away, it is one run")
    func bothOnTheDisk() async throws {
        let device = Device()
        device.server.answer = .noSignal
        let run = await finished(device), body = try #require(run.body)
        await run.save()
        try device.files.write(RunDraft(deviceID: "d", revision: 1, updatedAt: device.now, body: body), scope: "one")
        device.server.answer = .ok
        let again = device.open()
        await again.load()
        await again.sendUnsent()
        #expect(again.body == nil && device.server.runs.count == 1 && device.kept("draft").isEmpty)
    }

    // MARK: - Its result

    @Test("The result is claimed before the server is asked, and under the name it has")
    func claims() async {
        let device = Device(), run = await finished(device)
        device.server.answer = .another
        await run.save()
        let own = ActivityAwards.activityID(foundingRecordID: "health-" + ScriptedRecorder.healthID)
        let other = ActivityAwards.activityID(foundingRecordID: "health-other")
        #expect(device.claims == [own, other] && run.saved == .accepted(activityID: other))
        #expect(device.recorded.ids == [own, other])
        run.leaveFinish()
        #expect(device.claims.last == "-" + other)
    }

    @Test("A medal's climb is owed once, on the finish of the run that won it, whichever answer brings it")
    func climb() async throws {
        let win = Medals([1_900.0, 1_800].enumerated().map {
            MedalEffort(id: "\($0)", workoutID: "\($0)", startedAt: Self.start, raceSeconds: $1, metres: 5_000)
        }, kind: .running).win(ofWorkout: "1")
        let device = Device()
        device.server.medal = win
        device.server.answer = .lost
        let run = await finished(device)
        await run.save()
        #expect(run.win == nil && !run.owesClimb && run.owesRace)
        // Who won needs no server, and is shown once.
        run.raceSeen()
        // The server had it, and says so when it is asked again.
        device.server.answer = .another
        await run.sendUnsent()
        #expect(run.win == win && run.owesClimb && !run.owesRace)
        run.climbStarted()
        await run.sendUnsent()
        #expect(run.win == win && !run.owesClimb)
        run.leaveFinish()
        #expect(run.win == nil)

        // Closed before the answer: it has its medal in the Log, and no finish to climb on.
        let second = Device()
        second.server.medal = win
        second.server.answer = .noSignal
        await finished(second).save()
        second.server.answer = .ok
        let again = second.open()
        await again.load()
        await again.sendUnsent()
        #expect(try second.server.submissions().count == 1 && again.win == nil && !again.owesClimb)
    }

    @Test("A run that must be asked about pours nothing")
    func asksInsteadOfPouring() async {
        let device = Device(), run = await finished(device)
        device.server.answer = .pending
        await run.save()
        guard case .asked(let receipt)? = run.saved else { Issue.record("\(String(describing: run.saved))"); return }
        #expect(receipt.linkState == .pending && device.claims.last?.hasPrefix("-") == true && device.kept("run-").isEmpty)
    }

    @Test("A track the server cannot take now is sent again; one it will never take is let go", arguments: [
        (503, 1), (429, 1), (401, 1), (404, 0), (422, 0),
    ])
    func trackAnswers(status: Int, kept: Int) async {
        let device = Device(), run = await finished(device)
        device.server.track = status
        await run.save()
        #expect(device.kept("run-").count == kept && run.unsent.isEmpty)
        device.server.track = 201
        device.now += 86_400
        await run.sendUnsent()
        #expect(device.kept("run-").isEmpty && device.server.tracks.count == 1 + kept && device.server.runs.count == 1)
    }

    @Test("So is its outing for the diary, and neither the run nor its track goes a second time", arguments: [(503, 1), (401, 1), (400, 0)])
    func outingAnswers(status: Int, kept: Int) async {
        let device = Device(), run = await finished(device)
        device.server.outing = status
        await run.save()
        #expect(device.kept("run-").count == kept && run.unsent.isEmpty)
        device.server.outing = 200
        device.now += 86_400
        await run.sendUnsent()
        #expect(device.kept("run-").isEmpty && device.server.outings.count == 1 + kept && Set(device.server.outings).count == 1)
        #expect(device.server.runs.count == 1 && device.server.tracks.count == 1)
    }

    @Test("A refused key loses neither, however long: it is tried once a day, and another key at once", arguments: [401, 403], [true, false])
    func keyRefused(status: Int, isTrack: Bool) async {
        let device = Device(), run = await finished(device)
        if isTrack { device.server.track = status } else { device.server.outing = status }
        func asked() -> Int { isTrack ? device.server.tracks.count : device.server.outings.count }
        await run.save()
        await run.sendUnsent()
        // Also by the app opened again.
        await device.open().sendUnsent()
        #expect(asked() == 1)
        for day in 1...35 {
            device.now += 86_400
            await run.sendUnsent()
            await run.sendUnsent()
            #expect(asked() == 1 + day && device.kept("run-").count == 1)
        }
        // Signed in again, on a day that was tried already.
        (device.server.track, device.server.outing, device.newKey) = (201, 200, "-again")
        await run.sendUnsent()
        #expect(asked() == 37 && device.kept("run-").isEmpty && device.server.runs.count == 1)
    }

    @Test("A server that is away loses them after a month, and never before ten days of asking", arguments: [true, false], [true, false])
    func serverAway(isTrack: Bool, inADrawer: Bool) async {
        let device = Device(), run = await finished(device)
        if isTrack { device.server.track = 503 } else { device.server.outing = 503 }
        await run.save()
        // The first day it was away was the run's own.
        for day in inADrawer ? Array(40...48) : Array(1...30) {
            #expect(device.kept("run-").count == 1, "before day \(day)")
            device.now = Self.start + 100 + Double(day) * 86_400
            for _ in 0..<3 { await run.sendUnsent() }
        }
        #expect(device.kept("run-").isEmpty && device.server.runs.count == 1)
    }

    @Test("One the server will never take is kept, said, and not sent for ever")
    func setAside() async throws {
        let device = Device(), run = await finished(device)
        device.server.answer = .conflict
        await run.save()
        #expect(run.saved == .setAside(RunSender.conflict))
        await run.sendUnsent()
        #expect(device.server.runs.count == 1 && run.unsent.count == 1)
        // It does not stand in the Log for ever: the player may take it away.
        run.removeUnsent(try #require(run.unsent.first?.runID))
        #expect(run.unsent.isEmpty && device.kept("run-").isEmpty)
    }

    @Test("One that only waits cannot be taken away")
    func waitingStays() async throws {
        let device = Device(), run = await finished(device)
        device.server.answer = .noSignal
        await run.save()
        run.removeUnsent(try #require(run.unsent.first?.runID))
        #expect(run.unsent.count == 1 && device.kept("run-").count == 1)
    }

    @Test("A finished run that cannot be read is told of, as a lift is, and stays on the disk", arguments: [
        (#"{"schemaVersion":1,"kind":"run""#, false), (#"{"schemaVersion":2,"kind":"run"}"#, true),
    ])
    func unreadableRun(text: String, isNewer: Bool) async throws {
        let device = Device(), run = await finished(device)
        device.server.answer = .noSignal
        await run.save()
        let files = FileManager.default.enumerator(at: device.folder, includingPropertiesForKeys: nil)?.allObjects as? [URL]
        let file = try #require(files?.first { $0.lastPathComponent.hasPrefix("run-") })
        try Data(text.utf8).write(to: file)
        let lift = device.lift()
        lift.load()
        #expect(lift.unreadable == [.init(file: file.lastPathComponent, isFromANewerApp: isNewer)])
        lift.removeUnreadable(try #require(lift.unreadable.first))
        #expect(lift.unreadable.isEmpty == !isNewer && device.kept(isNewer ? "run-" : "damaged-run-").count == 1)
    }

    @Test("A phone's fast clock is waited for, for a day")
    func fastClock() async {
        let device = Device(), run = await finished(device)
        device.server.answer = .invalid
        await run.save()
        #expect(run.saved == .waitingForSignal)
        device.now += 90_000
        await run.sendUnsent()
        #expect(run.saved == .setAside(RunSender.invalid))
    }

    @Test("Figures that would not come at Finish leave START's, and with none it waits for them")
    func figures() async throws {
        let device = Device(), run = await finished(device)
        #expect(run.body?.figures == Self.player)
        run.keepGoing()
        device.server.hasFigures = false
        await run.finish()
        #expect(run.body?.figures == Self.player)

        let other = Device()
        other.server.hasFigures = false
        let without = await finished(other)
        #expect(without.preview == .waiting)
        await without.save()
        #expect(other.server.runs.isEmpty && without.saved == .waitingForSignal)
        other.server.hasFigures = true
        await without.sendUnsent()
        #expect(try other.server.submissions().map(\.formulaVersion) == [9])
    }

    @Test("Another player's run waits for them")
    func anotherPlayer() async throws {
        let device = Device(), run = await finished(device)
        device.server.answer = .noSignal
        await run.save()
        device.server.answer = .ok
        device.scope = "two"
        await run.accountChanged()
        await run.sendUnsent()
        #expect(device.server.runs.isEmpty && run.unsent.isEmpty)
        device.scope = "one"
        await run.accountChanged()
        await run.sendUnsent()
        #expect(device.server.keys == ["key-one"])
    }

    // MARK: - A guided stretch

    /// The five stretches, begun.
    private func stretching(_ device: Device) async -> LiveRun {
        device.isMeasured = false
        let run = device.open()
        #expect(await run.start(.stretching, target: .none, stretches: StretchSession()))
        return run
    }

    private func pass(_ device: Device, _ run: LiveRun, to second: Double) {
        device.now = Self.start + second
        run.tick()
    }

    @Test("Each hold follows the last by itself, says so, and the finish comes up as the last one ends")
    func stretchesFollow() async throws {
        let device = Device(), run = await stretching(device)
        #expect(device.notice.endsAt == Self.start + 50 && run.body?.race == nil)
        for second in stride(from: 1.0, through: 399, by: 1) { pass(device, run, to: second) }
        #expect(device.rings == 7 && run.body?.stretches?.index == 7 && device.notice.endsAt == Self.start + 400 && !run.isFinishing)
        pass(device, run, to: 400.4)
        #expect(run.isFinishing && run.body?.finishPressedAt == Self.start + 400 && device.rings == 8 && device.notice.endsAt == nil)
        // There is nothing left to go on with, and nobody asks how far it was.
        run.keepGoing()
        #expect(run.isFinishing && !run.asksHowFar)
        await run.discard()
    }

    @Test("It is paid once, for the seconds held, with no track and one outing")
    func stretchIsPaidOnce() async throws {
        let device = Device(), run = await stretching(device)
        pass(device, run, to: 400)
        #expect(run.isFinishing)
        device.server.answer = .lost
        await run.save()
        device.server.answer = .ok
        await run.sendUnsent()
        await run.sendUnsent()
        // The answer to the first was lost, so the same bytes went again.
        #expect(device.server.runs.count == 2 && Set(device.server.runs).count == 1)
        let sent = try #require(try device.server.submissions().first)
        #expect(sent.activity == .stretching && sent.activeSeconds == 360 && sent.distanceMetres == nil && sent.method == .flexibilityMinutes)
        #expect(sent.startedAt == Self.start && sent.endedAt == Self.start + 400)
        #expect(device.server.tracks.isEmpty && device.server.outings.count == 1)
        #expect(device.kept("run-").isEmpty && device.kept("draft").isEmpty)
    }

    @Test("Closed in the middle, the right hold is there again; closed until after the last, it ended when that did")
    func stretchAfterTheAppWasClosed() async throws {
        let device = Device(), run = await stretching(device)
        pass(device, run, to: 30)
        device.now = Self.start + 183
        let again = device.open()
        await again.load()
        #expect(again.body?.stretches?.index == 3 && device.rings == 0 && device.notice.endsAt == Self.start + 200)
        device.now = Self.start + 5_000
        let late = device.open()
        await late.load()
        #expect(late.isFinishing && late.body?.finishPressedAt == Self.start + 400 && device.rings == 0)
        #expect(late.body?.paidSeconds(at: device.now) == 360)
        await late.discard()
    }

    @Test("Left in a pause all night it ended half an hour into it, for what was held, and can still go on to its end")
    func stretchLeftInAPause() async throws {
        let device = Device(), run = await stretching(device)
        pass(device, run, to: 25)
        run.pause()
        device.now += 10 * 3_600
        let again = device.open()
        await again.load()
        await again.finish()
        #expect(again.body?.finishPressedAt == Self.start + 1_825 && !again.asksHowLong && again.body?.paidSeconds(at: device.now) == 20)
        again.keepGoing()
        #expect(again.body?.stretches?.index == 0 && device.notice.endsAt == device.now + 30)
        // 25 seconds of this hold are left, and the seven after it.
        device.now += 380
        again.tick()
        #expect(again.isFinishing && again.body?.finishPressedAt == device.now)
        await again.save()
        #expect(try device.server.submissions().map(\.activeSeconds) == [360])
    }

    @Test("Finished while still getting into the first pose, there is nothing to save, and it can go on")
    func nothingHeldYet() async throws {
        let device = Device(), run = await stretching(device)
        pass(device, run, to: 4)
        await run.finish()
        await run.save()
        #expect(run.isFinishing && run.unsent.isEmpty && device.server.runs.isEmpty && device.kept("run-").isEmpty)
        run.keepGoing()
        #expect(run.body?.stretches?.index == 0 && !run.isFinishing)
        await run.discard()
        #expect(device.kept("draft").isEmpty)
    }

    @Test("With no signal from START on, and closed before Save and after it, a stretch is sent once when there is one")
    func stretchWithNoSignal() async throws {
        let device = Device()
        device.server.answer = .noSignal
        let run = await stretching(device)
        pass(device, run, to: 400)
        let again = device.open()
        await again.load()
        #expect(again.isFinishing && again.body?.figures == nil)
        await again.save()
        #expect(again.saved == .waitingForSignal && again.unsent.count == 1)
        let last = device.open()
        await last.load()
        device.server.answer = .ok
        await last.sendUnsent()
        await last.sendUnsent()
        #expect(last.unsent.isEmpty && device.server.tracks.isEmpty)
        #expect(try device.server.submissions().map(\.activeSeconds) == [360])
    }

    @Test("Pause gives the hold back after five seconds, Skip keeps what was held, and Finish pays that")
    func stretchPausedAndSkipped() async throws {
        let device = Device(), run = await stretching(device)
        pass(device, run, to: 25)
        run.pause()
        #expect(device.notice.endsAt == nil)
        // Neither button is there in a pause, and neither does anything.
        run.skipHold()
        #expect(run.body?.stretches?.index == 0)
        device.now = Self.start + 100
        run.resume()
        #expect(device.notice.endsAt == Self.start + 130)
        pass(device, run, to: 110)
        run.holdLonger()
        #expect(device.notice.endsAt == Self.start + 145)
        run.skipHold()
        #expect(run.body?.stretches?.index == 1 && device.notice.endsAt == Self.start + 160)
        await run.finish()
        // 20 before the pause, and 5 after getting back into place.
        #expect(run.body?.paidSeconds(at: device.now) == 25)
        // Finished early, it can go on.
        run.keepGoing()
        #expect(!run.isFinishing && run.body?.stretches?.index == 1)
        await run.discard()
    }

    @Test("The last hold skipped is the end of it")
    func lastStretchSkipped() async throws {
        let device = Device()
        device.isMeasured = false
        let run = device.open()
        #expect(await run.start(.stretching, target: .none, stretches: StretchSession([.catCow])))
        pass(device, run, to: 15)
        run.skipHold()
        #expect(run.isFinishing && run.body?.finishPressedAt == Self.start + 15 && run.body?.paidSeconds(at: device.now) == 10)
        await run.discard()
    }
}
