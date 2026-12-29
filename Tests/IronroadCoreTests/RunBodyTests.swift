import Foundation
import Testing
@testable import IronroadCore

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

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

    private func changed(_ data: Data, _ change: (inout [String: Any]) throws -> Void) throws -> Data {
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        try change(&json)
        return try JSONSerialization.data(withJSONObject: json)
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
