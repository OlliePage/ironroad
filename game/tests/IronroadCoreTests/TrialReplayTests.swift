import Foundation
import Testing
@testable import IronroadCore

@Suite("A trial record, played again")
struct TrialReplayTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    private static func record(_ kind: String, _ events: [(Double, TrialEvent)]) -> TrialRecord {
        var record = TrialRecord()
        record.begin(.init(build: "3700", device: "iPhone18,1", system: "27.0", kind: kind, startedAt: start))
        for (seconds, event) in events { record.add(event, at: start + seconds, of: start) }
        return record
    }

    private static func one(_ events: [(Double, TrialEvent)]) throws -> TrialReplay {
        try #require(try TrialReplay.read(record("running", events).text).first)
    }

    @Test("Three workouts in one file are three, each with its own header, and every sort of event comes back")
    func aFileOfThreeWorkouts() throws {
        let run: [(Double, TrialEvent)] = [
            (0, .session(.started)), (4.5, .signal(.good)), (60, .app(.asleep)), (130.2, .gap(.heart, seconds: 40)), (131, .linkDropped), (132, .link(.helping)),
            (300, .age(.distance, seconds: 2)), (300, .session(.finished)), (305, .save(.health, .ok)), (306.1, .save(.track, .serverError)),
        ]
        let walk: [(Double, TrialEvent)] = [(0, .session(.started)), (9, .session(.lostToAnotherApp))]
        let lift: [(Double, TrialEvent)] = [
            (0, .session(.started)), (30, .setLogged(.app)), (30, .rest(.started)), (32, .rest(.leftToNotice)), (60, .rest(.cutShort)),
            (60, .setLogged(.lockScreen)), (60, .rest(.started)), (61, .press(.tooSoon)), (151, .restOver(.panel, late: 1)), (160, .setTakenBack),
            (170, .hold(.started)), (220, .hold(.ended)), (221, .setLogged(.watch)), (240, .rest(.leftToWatch)), (300, .restOver(.tap, late: 0)), (400, .save(.submission, .asked)),
        ]
        let workouts = try TrialReplay.read(Self.record("running", run).text + Self.record("walking indoor", walk).text
                                             + Self.record("lift", lift).text)
        try #require(workouts.count == 3)
        #expect(workouts.map(\.header.kind) == ["running", "walking indoor", "lift"] && workouts[0].header.build == "3700")
        #expect(workouts[0].events == run.map { TrialReplay.Event(seconds: $0.0, event: $0.1) })
        #expect(workouts[1].events == walk.map { TrialReplay.Event(seconds: $0.0, event: $0.1) })
        #expect(workouts[2].events == lift.map { TrialReplay.Event(seconds: $0.0, event: $0.1) })
    }

    @Test("A last line cut short is left out, though what is left of it can be read")
    func aCutLastLineIsDropped() throws {
        let whole = Self.record("running", [(0, .session(.started)), (84, .gap(.distance, seconds: 17))]).text
        // "gap distance 1".
        let cut = try TrialReplay.read(String(whole.dropLast(2)))
        #expect(cut.first?.events == [.init(seconds: 0, event: .session(.started))])
        #expect(try TrialReplay.read("").isEmpty)
        #expect(throws: TrialReplay.Failure.noHeader) { try TrialReplay.read("0.0, session started\n") }
    }

    @Test("A heart rate, a place, a distance, a weight or a count is not something a record can say", arguments: [
        "12.0, heart 151", "12.0, place 51.45 -2.58", "12.0, gap distance 17 at 51.45", "12.0, session started 5000", "12.0, gap distance 017",
        "12.0, set logged app 80 8", "12.0, set 8", "12.0, rest over panel 1 press",
    ])
    func onlyItsOwnWords(line: String) {
        #expect(throws: TrialReplay.Failure.unknown(line)) { try TrialReplay.read(Self.record("running", []).text + line + "\n") }
    }

    @Test("A gap is told as it was, and so is the quiet before Finish")
    func aGapIsReported() throws {
        // Readings at 0, 10, 20 and 95, and none after 108.
        let replay = try Self.one([
            (0, .session(.started)), (95, .gap(.distance, seconds: 75)), (120, .gap(.heart, seconds: 40)), (160, .age(.distance, seconds: 52)),
            (160, .session(.finished)),
        ])
        #expect(replay.gaps() == [20...95, 108...160])
        #expect(replay.gaps(longerThan: 60) == [20...95] && replay.gaps(.heart) == [80...120])
    }

    @Test("A run with a gap and a pause in it is the same run again")
    func aRunIsPlayedAgain() throws {
        var lived = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: nil, startedAt: Self.start, distanceSource: .gps)
        func reach(_ metres: Double, _ second: Double) { lived.reach(metres, at: Self.start + second) }
        for second in stride(from: 5.0, through: 100, by: 5) { reach(3 * second, second) }
        // Eighty seconds with nothing, walked.
        reach(460, 180)
        for second in stride(from: 185.0, through: 200, by: 5) { reach(460 + 3 * (second - 180), second) }
        lived.clock.pause(at: Self.start + 203.4)
        reach(520, 203.4)
        lived.clock.resume(at: Self.start + 250.4)
        reach(520, 250.4)
        for second in stride(from: 255.0, through: 300, by: 5) { reach(520 + 3 * (second - 250), second) }
        lived.clock.pause(at: Self.start + 304.2)
        reach(670, 304.2)

        let track = ActivityTrackPayload(activeSeconds: 257.2, raceSeconds: 304.2, distanceMetres: 670, stepSeconds: 10, metres: lived.track)
        let replay = try Self.one([
            (0, .session(.started)), (180, .gap(.distance, seconds: 80)), (203.4, .session(.paused)), (250.4, .session(.resumed)),
            (304.2, .age(.distance, seconds: 4)), (304.2, .session(.finished)),
        ])
        let again = try replay.run(track), end = try #require(again.finishPressedAt)
        #expect(again.track == lived.track && again.track.count == 30 && again.metres == 670)
        #expect(abs(again.clock.activeSeconds(at: end) - 257.2) < 0.001)
        #expect(abs(again.clock.raceSeconds(at: end) - 304.2) < 0.001)
        // The line over the gap is drawn from the readings at its two ends.
        #expect(again.track[9] == 300 && again.track[17] == 460 && again.track[13] == 380)
    }

    @Test("Finished, gone on with and finished again, it ends at the last")
    func keptGoing() throws {
        let replay = try Self.one([
            (0, .session(.started)), (21, .session(.finished)), (35, .session(.keptGoing)), (52, .session(.finished)),
        ])
        let track = ActivityTrackPayload(activeSeconds: 38, raceSeconds: 52, distanceMetres: 114, stepSeconds: 10, metres: [30, 60, 63, 78, 108])
        let again = try replay.run(track), end = try #require(again.finishPressedAt)
        #expect(end == Self.start + 52 && again.clock.activeSeconds(at: end) == 38 && again.metres == 114 && again.track == track.metres)
    }

    @Test("Where the times began again nobody can say when anything was, and it says which build did that")
    func timesBeginAgain() throws {
        let replay = try Self.one([(0, .session(.started)), (600, .app(.asleep)), (0.4, .session(.takenUpAgain)), (90, .session(.finished))])
        let track = ActivityTrackPayload(activeSeconds: 900, raceSeconds: 900, distanceMetres: 2_700, stepSeconds: 10, metres: [])
        #expect(throws: TrialReplay.Failure.timesBeginAgain(build: "3700")) { try replay.run(track) }
    }
}
