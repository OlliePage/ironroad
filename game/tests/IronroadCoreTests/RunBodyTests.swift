import Foundation
import Testing
@testable import IronroadCore

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }
private func changed(_ data: Data, _ change: (inout [String: Any]) throws -> Void) throws -> Data {
    var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    try change(&json)
    return try JSONSerialization.data(withJSONObject: json)
}

@Suite("The time of a run")
struct ActiveClockTests {
    @Test("A pause leaves the time shown and not the race")
    func pause() {
        var clock = ActiveClock(startedAt: start)
        clock.pause(at: at(600))
        #expect(clock.isPaused && clock.pausedFor(at: at(620)) == 20 && clock.activeSeconds(at: at(620)) == 600)
        clock.resume(at: at(648))
        #expect(clock.activeSeconds(at: at(700)) == 652 && clock.raceSeconds(at: at(700)) == 700)
        #expect(clock.pausedFor(at: at(700)) == nil)
    }

    @Test("Health is told of every pause up to the end, and of none that is still going at it")
    func pauses() {
        var clock = ActiveClock(startedAt: start)
        clock.pause(at: at(100))
        clock.resume(at: at(130))
        clock.pause(at: at(200))
        #expect(clock.pauses(until: at(200)) == [DateInterval(start: at(100), end: at(130))])
        #expect(clock.pauses(until: at(260)).last == DateInterval(start: at(200), end: at(260)))
    }

    @Test("Finish is a pause, for as long as it is read")
    func finishIsAPause() {
        var clock = ActiveClock(startedAt: start)
        clock.pause(at: at(700))
        clock.resume(at: at(820))
        #expect(clock.activeSeconds(at: at(830)) == 710 && clock.raceSeconds(at: at(830)) == 830)
    }

    @Test("A second press changes nothing")
    func pressedTwice() {
        var clock = ActiveClock(startedAt: start)
        clock.pause(at: at(10))
        clock.pause(at: at(20))
        clock.resume(at: at(30))
        clock.resume(at: at(40))
        #expect(clock.activeSeconds(at: at(50)) == 30)
    }

    @Test("A phone's clock put back never takes time away")
    func putBack() {
        var clock = ActiveClock(startedAt: start)
        clock.reach(at(300))
        #expect(clock.activeSeconds(at: at(120)) == 300 && clock.raceSeconds(at: at(120)) == 300)
        clock.pause(at: at(120))
        clock.resume(at: at(130))
        #expect(clock.activeSeconds(at: at(310)) == 310)
    }

    @Test("Part of a pause can turn out to be none, while it lasts and after it")
    func noPauseAfterAll() {
        var clock = ActiveClock(startedAt: start)
        clock.pause(at: at(100))
        clock.countAfterAll(from: at(110))
        #expect(!clock.isPaused && clock.activeSeconds(at: at(200)) == 190)
        // Finish, twenty seconds of reading its page, and Keep going: only the page is a pause.
        clock.pause(at: at(200))
        clock.pauseAfresh(from: at(260))
        clock.resume(at: at(280))
        clock.countAfterAll(from: at(200))
        #expect(clock.activeSeconds(at: at(300)) == 270)
        #expect(clock.pauses(until: at(300)) == [DateInterval(start: at(100), end: at(110)), DateInterval(start: at(260), end: at(280))])
    }
}

@Suite("A run on the disk")
struct RunBodyTests {
    private static func body(planned: Double? = 5_000) -> RunBody {
        RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: planned, startedAt: start, distanceSource: .gps)
    }

    @Test("It comes back as it was, and goes on where it stopped")
    func roundTrip() throws {
        var body = Self.body()
        body.reach(101.5, at: at(33))
        body.zones.add(33, zone: 3)
        body.keep(.init(total: 120.5, bySkill: [.endurance: 120.5], lead: .endurance, nextLevel: nil))
        body.save = .healthAnswered(.saved(.init(id: "a", start: start, end: at(33))))
        let data = try RunDraft(deviceID: "d", revision: 3, updatedAt: at(33), body: body).data()
        var back = try JSONDecoder().decode(RunDraft.self, from: data)
        #expect(back.body == body && back.kind == "run" && back.revision == 3)
        var again = back.body
        again.reach(200, at: at(60))
        body.reach(200, at: at(60))
        #expect(again == body)
        back = try JSONDecoder().decode(RunDraft.self, from: try changed(data) { $0["later"] = 1 })
        #expect(back.body.figures == nil)
    }

    /// 400 m, five minutes and more with nobody there, and 640 m by the time Finish was pressed.
    @Test("Metres that were asked about count with the time they took, or not at all", arguments: [true, false])
    func whoseTheyWere(isOurs: Bool) {
        var body = Self.body()
        body.reach(400, at: at(100))
        body.clock.pause(at: at(100))
        body.unclaimed = Unclaimed(metres: 640, since: [at(100)])
        body.reach(400, at: at(300))
        body.finishPressedAt = at(300)
        body.settle(isOurs: isOurs, total: 1_040, at: at(900))
        #expect(body.metres == (isOurs ? 1_040 : 400) && body.clock.activeSeconds(at: at(900)) == (isOurs ? 300 : 100))
        #expect(body.clock.isPaused && body.unclaimed == nil && body.track.count == 30)
        #expect(body.track[9] == 400 && body.track[19] == (isOurs ? 720 : 400) && body.track.last == body.metres)
    }

    @Test("A key of a newer app is passed over")
    func unknownKey() throws {
        let data = try RunDraft(deviceID: "d", revision: 1, updatedAt: start, body: Self.body()).data()
        let more = try changed(data) { json in
            var body = try #require(json["body"] as? [String: Any])
            body["wind"] = "north"
            json["body"] = body
        }
        #expect(try JSONDecoder().decode(RunDraft.self, from: more).body.plannedMetres == 5_000)
    }

    /// Every name that build 3640 wrote in a run, the first that players had. An
    /// update must never find somebody's run "damaged", so whatever a later
    /// version adds has to be optional. Do not add to this list to make the test pass.
    private static let namesOfBuild3640: Set<String> = [
        "schemaVersion", "kind", "deviceID", "revision", "updatedAt", "body",
        "runID", "activity", "isIndoor", "plannedMetres", "clock", "distanceSource", "metres", "track", "pace", "zones", "finishPressedAt",
        "typedMetres", "highestXP", "highestTotal", "lead", "save", "healthAnswer", "setAsideReason", "race", "figures", "reachedSeconds",
        "measuredAt",
        // The clock, the kilometres and the zones.
        "startedAt", "before", "runningSince", "pausedAt", "ended", "latest", "start", "duration", "done", "markedAt", "recent", "kilometre",
        "seconds", "last",
        // The steps to the server.
        "running", "finished", "saving", "healthAnswered", "submissionWritten", "accepted", "recordID", "trackSent", "saved", "refused",
        "noAnswer", "_0", "id", "end",
        // The race.
        "stones", "isMeasured", "isPaused", "glide", "passedAt", "toldAt", "bursts", "slide", "turnedAt", "pacers", "raceSeconds", "atMetres",
        "fromGap", "runs", "medal", "ghost", "legs", "change", "fromRaceSeconds", "joins", "returns", "gap", "isInFront", "passed", "ahead",
        "levels", "skill", "level", "at", "speed", "error", "name", "distanceMetres", "headStartMetres", "joined", "atRaceSeconds",
        "lastTime", "usual", "best", "past", "setPace", "justAhead",
        // The figures it is paid by.
        "scoringVersion", "instant", "bodyMassKilograms", "energyMultiplier", "trainingMultiplier", "comebackMultiplier", "drinkMultiplier",
        "flexibilityMinutesEarlierToday", "totalsBefore", "earned", "granted", "decayed", "muscleMemory",
    ]

    @Test("A run begun before an update is there after it, and goes on, wherever it had got to")
    func begunBeforeTheUpdate() throws {
        func asWrittenThen(_ any: Any) -> Any {
            if let object = any as? [String: Any] { return object.filter { Self.namesOfBuild3640.contains($0.key) }.mapValues(asWrittenThen) }
            return (any as? [Any])?.map(asWrittenThen) ?? any
        }
        var body = Self.body()
        body.figures = TrainPlayerFigures(
            schemaVersion: 1, scoringVersion: 9, instant: start, bodyMassKilograms: 80, energyMultiplier: 1, trainingMultiplier: nil,
            comebackMultiplier: nil, drinkMultiplier: nil,
            totalsBefore: [.init(skill: "endurance", earned: 60_000, granted: 0, decayed: 0, muscleMemory: 0)])
        let gold = Ghost(kind: .past(id: "a"), name: "Gold", track: [40, 80], raceSeconds: 1_200, distanceMetres: 5_000, headStartMetres: 0,
                         runID: "a")
        body.race = RaceState(activity: .running, plannedMetres: 5_000, ghost: .pace(300, kit: .running),
                              medals: [.init(medal: .gold, ghost: gold)], levels: [.endurance: 40])
        for second in stride(from: 5.0, through: 400, by: 5) {
            body.reach(second * 3, at: at(second))
            body.reachRace(at: at(second), ahead: [.init(skill: .endurance, level: 41, atMetres: 1_000)],
                           reached: [(skill: .endurance, level: second < 300 ? 40 : 41)])
        }
        body.zones.add(400, zone: 3)
        body.keep(.init(total: 120.5, bySkill: [.endurance: 120.5], lead: .endurance, nextLevel: nil))
        body.clock.pause(at: at(400))
        body.pauseRace(at: at(400))
        let health = WorkoutRecorderSave.saved(.init(id: "a", start: start, end: at(400)))
        for step in [RunSaveStep.running, .finished, .saving, .healthAnswered(health), .submissionWritten(Data("{}".utf8)),
                     .accepted(recordID: "health-a"), .trackSent, .done] {
            body.save = step
            let now = try RunDraft(deviceID: "d", revision: 3, updatedAt: at(400), body: body).data()
            let then = try JSONSerialization.data(withJSONObject: asWrittenThen(JSONSerialization.jsonObject(with: now)))
            guard case .run(let read) = LiveWorkoutDraft.read(then) else {
                Issue.record("A run of build 3640 is no longer read at \(step)")
                continue
            }
            #expect(read.body.save == step && read.body.metres == 1_200 && read.body.track == body.track && read.body.clock == body.clock)
            #expect(read.body.healthAnswer == body.healthAnswer && read.body.figures == body.figures && read.body.splits == body.splits)
            #expect(read.body.race?.race.ghost?.kind == .setPace && read.body.race?.medals.count == 1)
            var on = read.body
            on.clock.resume(at: at(500))
            on.resumeRace(at: at(500))
            on.reach(1_230, at: at(510))
            on.reachRace(at: at(510))
            #expect(on.metres == 1_230 && on.clock.activeSeconds(at: at(510)) == 410)
        }
    }

    @Test("Every ten seconds of the race has its distance, a pause included")
    func track() {
        var body = Self.body()
        body.reach(0, at: start)
        for second in 1...60 { body.reach(Double(second) * 3, at: at(Double(second))) }
        #expect(body.track == [30, 60, 90, 120, 150, 180])
        body.clock.pause(at: at(60))
        body.reach(180, at: at(60))
        body.clock.resume(at: at(85))
        body.reach(180, at: at(85))
        body.reach(195, at: at(90))
        #expect(body.track == [30, 60, 90, 120, 150, 180, 180, 180, 195])
        #expect(body.clock.activeSeconds(at: at(90)) == 65)
    }

    @Test("Time with the app closed lies on a straight line, and a total never falls")
    func gap() {
        var body = Self.body()
        body.reach(30, at: at(10))
        body.reach(150, at: at(50))
        body.reach(140, at: at(60))
        #expect(body.track == [30, 60, 90, 120, 150, 150] && body.metres == 150)
    }

    @Test("What the server is sent is a track it takes")
    func submission() {
        var body = Self.body()
        for second in stride(from: 1.0, through: 1_234, by: 1) { body.reach(second * 2.9, at: at(second)) }
        let sent = ActivityTrackSubmission(
            recordID: "health-a", runID: "a", activity: .running, startedAt: start, endedAt: at(1_234), activeSeconds: 1_234,
            distanceMetres: body.distance ?? 0, isIndoor: false, distanceSource: .gps, metres: body.track)
        #expect(sent.metres.count == 123 && sent.validate() == nil)
    }
}

@Suite("Kilometres and pace")
struct RunSplitsTests {
    @Test("A kilometre ends between two readings, on the straight line")
    func crossing() throws {
        var splits = RunSplits()
        splits.add(metres: 990, activeSeconds: 330)
        splits.add(metres: 1_010, activeSeconds: 336)
        #expect(splits.done.map(\.kilometre) == [1])
        #expect(abs(try #require(splits.done.first).seconds - 333) < 0.001)
    }

    @Test("Two in one reading are two kilometres")
    func twoAtOnce() {
        var splits = RunSplits()
        splits.add(metres: 900, activeSeconds: 300)
        splits.add(metres: 2_100, activeSeconds: 700)
        #expect(splits.done.map { $0.seconds.rounded() } == [333, 333])
    }

    @Test("Pace is the last thirty seconds, and waits for 15 seconds and 50 metres")
    func pace() throws {
        var splits = RunSplits()
        for second in 1...14 { splits.add(metres: Double(second) * 5, activeSeconds: Double(second)) }
        #expect(splits.pace == nil)
        for second in 15...100 { splits.add(metres: Double(second) * 5, activeSeconds: Double(second)) }
        #expect(abs(try #require(splits.pace) - 200) < 0.001)
        for second in 101...115 { splits.add(metres: 500 + Double(second - 100) * 2.5, activeSeconds: Double(second)) }
        #expect(abs(try #require(splits.pace) - 30 / 112.5 * 1_000) < 0.001)
        for second in 116...150 { splits.add(metres: 537.5, activeSeconds: Double(second)) }
        #expect(splits.pace == nil)
    }

    @Test("A slow start has no pace before 50 metres")
    func slow() {
        var splits = RunSplits()
        for second in 1...40 { splits.add(metres: Double(second), activeSeconds: Double(second)) }
        #expect(splits.pace == nil)
    }
}

@Suite("Heart zones")
struct HeartZonesTests {
    @Test("The bands a heart is paid by, and all below them in the first", arguments: [(40.0, 1), (80, 1), (150, 2), (165, 4), (178, 5)])
    func zone(beats: Double, zone: Int) throws {
        let version = try #require(ScoringVersion.supported(id: ScoringVersion.current.id))
        #expect(HeartZones.zone(beats: beats, reference: .init(maximumHeartRate: 190, restingHeartRate: 60), constants: version.cardio) == zone)
    }

    @Test("The five add up to the clock, through gaps and a restart")
    func addsUp() throws {
        var clock = HeartZoneClock()
        clock.add(20, zone: nil)
        #expect(!clock.hasReadings)
        clock.add(60, zone: 3)
        clock = try JSONDecoder().decode(HeartZoneClock.self, from: JSONEncoder().encode(clock))
        clock.add(10, zone: nil)
        #expect(clock.seconds == [20, 0, 70, 0, 0] && clock.hasReadings)
    }
}

/// A lift that is left open ends half an hour after its last set. So does everything else.
@Suite("Left going")
struct LeftGoingTests {
    private static let hour = 3_600.0

    private static func body(_ activity: ActivityType = .running, isIndoor: Bool = false) -> RunBody {
        RunBody(runID: UUID(), activity: activity, isIndoor: isIndoor, plannedMetres: nil, startedAt: start, distanceSource: .gps)
    }

    /// Three metres a second, told every ten.
    private static func go(_ body: inout RunBody, from: Double, to: Double) {
        for second in stride(from: from + 10, through: to, by: 10) { body.reach((body.metres ?? 0) + 30, at: at(second)) }
    }

    @Test("A run left going all night ended half an hour after its last metre, and nothing after that goes with it")
    func allNight() {
        var body = Self.body()
        Self.go(&body, from: 0, to: 1_800)
        // GPS wanders a little all night, and in the morning the phone goes to the kitchen.
        for hour in 1...8 { body.reach((body.metres ?? 0) + 60, at: at(1_800 + Double(hour) * Self.hour)) }
        Self.go(&body, from: 9 * Self.hour, to: 9 * Self.hour + 120)
        body.zones.add(9 * Self.hour + 120, zone: 4)
        body.finish(at: at(9 * Self.hour + 120))
        let active = body.clock.activeSeconds(at: at(9 * Self.hour + 120))
        #expect(active >= 3_600 && active <= 3_600 + 9 * 240 && body.asksHowLong && body.leftGoing?.reason == .silent)
        #expect(body.finishPressedAt == at(active) && body.longestActiveSeconds == 9 * Self.hour + 120)
        body.cutToItsEnd()
        #expect(body.track.count == Int(active / 10) && abs(body.zones.seconds.reduce(0, +) - active) < 0.001)
        #expect(body.clock.raceSeconds(at: body.finishPressedAt ?? start) == active)
    }

    @Test("Nobody's outing is cut short while it goes on", arguments: ["a long stop", "the app closed", "a long pause", "hardly moving"])
    func goesOn(how: String) {
        var body = Self.body(.walking), end = 0.0
        Self.go(&body, from: 0, to: 1_800)
        switch how {
        case "a long stop":
            Self.go(&body, from: 2 * Self.hour, to: 2 * Self.hour + 900)
            end = 2 * Self.hour + 900
        case "the app closed":
            body.reach(9_000, at: at(5_400))
            end = 5_400
        case "a long pause":
            body.clock.pause(at: at(1_800))
            body.signs?.waited(from: at(1_800), to: at(6_000))
            body.clock.resume(at: at(6_000))
            Self.go(&body, from: 6_000, to: 6_300)
            end = 6_300
        default:
            for second in stride(from: 1_810.0, through: 9_000, by: 10) { body.reach((body.metres ?? 0) + 3, at: at(second)) }
            end = 9_000
        }
        body.finish(at: at(end))
        #expect(body.leftGoing == nil && !body.asksHowLong && body.finishPressedAt == at(end))
        #expect(body.clock.activeSeconds(at: at(end)) == (how == "a long pause" ? 2_100 : end))
    }

    @Test("What nothing measures is as long as it says, is asked about after three hours, and is never longer than a day",
          arguments: [(0.75, 0.75, nil), (9, 9, .neverMeasured), (30, 24, .aDay)] as [(Double, Double, LeftGoing.Reason?)])
    func neverMeasured(hours: Double, kept: Double, reason: LeftGoing.Reason?) {
        var body = Self.body(.cycling, isIndoor: true)
        body.signs?.pressed(at: at(60))
        body.finish(at: at(hours * Self.hour))
        #expect(body.clock.activeSeconds(at: at(hours * Self.hour)) == kept * Self.hour && body.leftGoing?.reason == reason)
        #expect(body.asksHowLong == (reason != nil))
    }

    @Test("The player puts the time right, either way, and Keep going has lost nothing")
    func putRight() {
        var body = Self.body()
        Self.go(&body, from: 0, to: 600)
        body.clock.pause(at: at(600))
        body.signs?.waited(from: at(600), to: at(900))
        body.clock.resume(at: at(900))
        Self.go(&body, from: 900, to: 1_200)
        body.finish(at: at(4 * Self.hour))
        #expect(body.clock.activeSeconds(at: start) == 2_700 && body.finishPressedAt == at(3_000))
        body.put(activeSeconds: 900)
        #expect(body.clock.activeSeconds(at: start) == 900 && body.finishPressedAt == at(1_200))
        #expect(body.clock.pauses(until: at(1_200)) == [DateInterval(start: at(600), end: at(900))])
        body.put(activeSeconds: 7_200)
        #expect(body.clock.activeSeconds(at: start) == 7_200 && body.finishPressedAt == at(7_500))
        // No longer than until Finish was pressed.
        body.put(activeSeconds: 80_000)
        #expect(body.clock.activeSeconds(at: start) == 4 * Self.hour - 300)
        body.takeBackTheEnd()
        #expect(body.leftGoing == nil && body.finishPressedAt == at(4 * Self.hour) && body.clock.activeSeconds(at: start) == 4 * Self.hour - 300)
    }

    @Test("A ride is paid by the watts up to its end, and not by a bike that has stood still since")
    func watts() {
        var body = Self.body(.cycling, isIndoor: true), power = PowerAverage()
        for second in 0...7_200 { power.take(MachineReading(watts: second <= 1_800 ? 200 : 0), at: at(Double(second)), paused: false) }
        body.power = power
        body.signs?.saw(at: at(1_800))
        body.finish(at: at(7_200))
        body.put(activeSeconds: 1_800)
        #expect(abs((body.averageWatts ?? 0) - 200) < 0.5)
        body.cutToItsEnd()
        #expect(abs((body.power?.averageWatts ?? 0) - 200) < 0.5)
    }

    /// Nothing that was earned, or begun, before this rule changes by it.
    @Test("One that was begun before this rule ends when Finish is pressed, as it did then")
    func begunBefore() throws {
        var body = Self.body(.cycling, isIndoor: true)
        Self.go(&body, from: 0, to: 600)
        let data = try changed(RunDraft(deviceID: "d", revision: 1, updatedAt: at(600), body: body).data()) { json in
            var body = try #require(json["body"] as? [String: Any])
            body["signs"] = nil
            json["body"] = body
        }
        var old = try JSONDecoder().decode(RunDraft.self, from: data).body
        old.reach(1_900, at: at(700))
        old.finish(at: at(9 * Self.hour))
        old.cutToItsEnd()
        #expect(old.clock.activeSeconds(at: start) == 9 * Self.hour && old.finishPressedAt == at(9 * Self.hour) && old.leftGoing == nil)
    }
}
