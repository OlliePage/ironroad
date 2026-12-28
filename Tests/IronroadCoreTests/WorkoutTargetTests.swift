import Foundation
import Testing
@testable import IronroadCore

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }
private func near(_ one: Double?, _ other: Double, _ within: Double = 0.001) -> Bool { one.map { abs($0 - other) <= within } ?? false }

@Suite("A run set by time")
struct WorkoutTargetTests {
    private static func body(_ target: WorkoutTarget = .seconds(900), activity: ActivityType = .running, isIndoor: Bool = false) -> RunBody {
        var body = RunBody(runID: UUID(), activity: activity, isIndoor: isIndoor, plannedMetres: target.metres, plannedSeconds: target.seconds, startedAt: start,
                           distanceSource: isIndoor ? .typed : .gps)
        body.race = RaceState(activity: activity, plannedMetres: target.metres, ghost: nil)
        return body
    }

    /// Told once a second at an even pace, as the phone tells it.
    private static func run(_ body: inout RunBody, metres: Double, seconds: Int) {
        for second in 1...seconds {
            body.reach(metres * Double(second) / Double(seconds), at: at(Double(second)))
            body.reachRace(at: at(Double(second)))
        }
    }

    @Test("The time fills the line, and the flag stands where your pace will take you")
    func theTimeFillsTheLine() {
        var body = Self.body()
        Self.run(&body, metres: 1_870, seconds: 630)
        #expect(body.target == .seconds(900) && near(body.reached(at: at(630)), 0.7))
        #expect(near(body.flagMetres(at: at(630)), 1_870 / 0.7, 0.01))
        let strip = body.strip(at: at(630))
        #expect(near(strip?.you, 0.7) && strip?.hasFlag == true)
    }

    @Test("A distance is filled by how far you are, and no target by nothing")
    func theOtherTwo() {
        var body = Self.body(.metres(5_000))
        #expect(body.reached(at: at(1)) == nil && body.flagMetres(at: at(1)) == 5_000)
        Self.run(&body, metres: 2_000, seconds: 700)
        #expect(body.reached(at: at(700)) == 0.4 && body.flagMetres(at: at(700)) == 5_000 && body.timeIsUp(from: at(700)) == nil)
        body = Self.body(.none)
        Self.run(&body, metres: 2_000, seconds: 700)
        #expect(body.target == .none && body.reached(at: at(700)) == nil && body.flagMetres(at: at(700)) == nil)
        #expect(body.strip(at: at(700))?.hasFlag == false)
    }

    @Test("A pause stops the time, and the moment it is up comes later")
    func aPauseStopsIt() {
        var body = Self.body()
        #expect(body.timeIsUp(from: start) == at(900))
        body.clock.pause(at: at(600))
        #expect(near(body.reached(at: at(900)), 0.6667) && body.timeIsUp(from: at(900)) == nil)
        body.clock.resume(at: at(900))
        #expect(body.timeIsUp(from: at(900)) == at(1_200))
    }

    @Test("Past the time the line stays full and there is nothing more to tell")
    func pastTheTimeItStaysFull() {
        var body = Self.body()
        Self.run(&body, metres: 2_800, seconds: 960)
        #expect(body.reached(at: at(960)) == 1 && near(body.strip(at: at(960))?.you, 1) && body.timeIsUp(from: at(960)) == nil)
    }

    @Test("Once told, and once finished, it has no moment left")
    func toldOrFinished() {
        var body = Self.body()
        body.toldTimeIsUp = true
        #expect(body.timeIsUp(from: at(60)) == nil)
        body = Self.body()
        body.finishPressedAt = at(450)
        #expect(body.timeIsUp(from: at(460)) == nil && body.reached(at: at(2_000)) == 0.5)
    }

    @Test("The first metres foretell nothing: the flag stands where an ordinary pace would put it")
    func theFirstMetres() {
        var body = Self.body()
        #expect(body.flagMetres(at: start) == nil)
        body.reach(0, at: start)
        #expect(near(body.flagMetres(at: start), 2_500))
        body.reach(20, at: at(4))
        #expect(near(body.flagMetres(at: at(4)), 2_500))
        body.reach(60, at: at(20))
        #expect(near(body.flagMetres(at: at(20)), 2_700))
    }

    @Test("On a treadmill the time alone fills a line")
    func onATreadmill() {
        let body = Self.body(isIndoor: true)
        #expect(body.flagMetres(at: at(450)) == nil && body.reached(at: at(450)) == 0.5)
        let line = RunStrip.line(0.5)
        #expect(line.you == 0.5 && line.hasFlag && line.levels.isEmpty && line.kilometres.isEmpty && line.ghost == nil)
        #expect(RunStrip.line(1.4).you == 1)
    }

    @Test("A run kept by today's app opens as it was set")
    func aKeptRunOfTodaysAppOpens() throws {
        let data = try RunDraft(deviceID: "d", revision: 1, updatedAt: start, body: Self.body(.metres(5_000))).data()
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var kept = try #require(json["body"] as? [String: Any])
        for key in ["plannedSeconds", "toldTimeIsUp"] { kept.removeValue(forKey: key) }
        json["body"] = kept
        let body = try JSONDecoder().decode(RunDraft.self, from: JSONSerialization.data(withJSONObject: json)).body
        #expect(body.target == .metres(5_000) && body.plannedSeconds == nil && body.toldTimeIsUp == nil)
    }

    @Test("A run set by time comes back set by it")
    func aTimedRunComesBack() throws {
        var body = Self.body()
        body.toldTimeIsUp = true
        let data = try RunDraft(deviceID: "d", revision: 1, updatedAt: start, body: body).data()
        #expect(try JSONDecoder().decode(RunDraft.self, from: data).body == body)
    }

    @Test("Fifteen minutes trains Endurance from the first minute, as five kilometres does, and five minutes does not")
    func aLongTimeIsEnduranceFromTheStart() throws {
        func lead(_ target: WorkoutTarget) throws -> Skill? {
            var body = Self.body(target)
            body.figures = TrainPlayerFigures(schemaVersion: 1, scoringVersion: ScoringVersion.v9.id, instant: start, bodyMassKilograms: 80, energyMultiplier: 1,
                                              trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: [])
            body.reach(200, at: at(60))
            guard case .figures(let figures) = RunPreview.read(body, at: at(60)) else { return nil }
            return figures.lead
        }
        #expect(try lead(.seconds(900)) == .endurance && lead(.metres(5_000)) == .endurance)
        #expect(try lead(.seconds(300)) == .conditioning)
    }
}
