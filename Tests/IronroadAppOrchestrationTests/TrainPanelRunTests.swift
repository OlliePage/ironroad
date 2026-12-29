import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

/// What the Lock Screen says of a run is what the run's own page says.
@Suite("A run on the Lock Screen")
struct TrainPanelRunTests {
    private static let six = Date(timeIntervalSince1970: 1_798_394_400)

    /// 338 seconds a kilometre for 4.18 of 6 km, and 14 m in front.
    private static func body(against ghost: Ghost? = Ghost(kind: .lastTime, name: "Last time", raceSeconds: 2_035, distanceMetres: 6_000, headStartMetres: 0),
                             planned: Double? = 6_000) -> RunBody {
        var body = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: planned, startedAt: six, distanceSource: .gps)
        body.race = RaceState(activity: .running, plannedMetres: planned, ghost: ghost, levels: [.endurance: 61, .calves: 49])
        for second in stride(from: 1.0, through: 1_413, by: 1) {
            let metres = second / 1_413 * 4_180, now = six + second
            body.reach(metres, at: now)
            body.reachRace(at: now, ahead: [LevelAhead(skill: .endurance, level: 62, atMetres: 5_000), LevelAhead(skill: .calves, level: 50, atMetres: 2_300)],
                           reached: [(.endurance, 61), (.calves, metres >= 2_300 ? 50 : 49)])
        }
        return body
    }

    private static func reading(_ body: RunBody, at now: Date = six + 1_413, heartAt: Date? = six + 1_413) -> RunReading {
        RunReading(body: body, now: now, signal: .good, heart: heartAt.map { HeartRateReading(beats: 159, at: $0) }, heartZone: 4,
                   worth: RunWorth(total: 25_377, bySkill: [:], next: .init(level: 62, metres: 820)))
    }

    private static func run(_ reading: RunReading) throws -> TrainPanelState.Run {
        guard case .run(let run) = TrainPanelState.run(reading, revision: 3).body else { throw CocoaError(.featureUnsupported) }
        return run
    }

    @Test("Its words are those of the page")
    func words() throws {
        let reading = Self.reading(Self.body()), page = RunNumbers(reading), run = try Self.run(reading), strip = try #require(run.strip)
        #expect(run.distance == "4.18" && run.beats == "159" && run.pace == page.pace && run.pace != nil)
        #expect(run.ghost?.name == "Last time" && run.ghost?.gap == page.gap?.words && run.ghost?.gap.first == "+" && run.ghost?.isInFront == true)
        #expect(strip.xp == "25,377 XP" && strip.next == "62 in 820 m" && strip.hasFlag)
        #expect(abs(strip.progress - 4_180.0 / 6_000) < 0.001 && (strip.ghost ?? 1) < strip.progress)
        #expect(strip.marks.map(\.skill) == [.calves, .endurance] && strip.marks.map(\.isReached) == [true, false])
        #expect(run.pausedAt == nil && abs(run.countsFrom.timeIntervalSince(Self.six)) < 0.001)
        // A coin of its own takes its place on the page, and the panel has no coins.
        var gold = Ghost(kind: .lastTime, name: "Last time", raceSeconds: 2_035, distanceMetres: 6_000, headStartMetres: 0)
        gold.medal = .gold
        #expect(try Self.run(Self.reading(Self.body(against: gold))).strip?.ghost == strip.ghost)
    }

    @Test("Paused, all that would go out of date is left out, and the clocks need nobody")
    func paused() throws {
        var body = Self.body()
        body.clock.pause(at: Self.six + 1_413)
        body.pauseRace(at: Self.six + 1_413)
        let now = Self.six + 1_461, run = try Self.run(Self.reading(body, at: now, heartAt: now)), since = try #require(run.pausedAt)
        #expect(run.ghost == nil && run.beats == nil && run.pace == nil && run.strip?.ghost == nil && run.distance == "4.18")
        #expect(abs(since.timeIntervalSince(Self.six + 1_413)) < 0.001 && run.figures == [.time, .paused(since)])
        #expect(abs(run.writtenAt.timeIntervalSince(run.countsFrom) - 1_413) < 0.001)
    }

    @Test("A row is in metres and for 500 m, and what an older app wrote still opens as a run")
    func row() throws {
        var body = RunBody(runID: UUID(), activity: .rowing, isIndoor: true, plannedMetres: 5_000, startedAt: Self.six, distanceSource: .machine)
        for second in stride(from: 10.0, through: 900, by: 10) { body.reach(second * 4, at: Self.six + second) }
        let row = try Self.run(Self.reading(body, at: Self.six + 900)), run = try Self.run(Self.reading(Self.body()))
        #expect(row.isRow && row.distance == "3,600" && row.pace == "2:05" && row.shown(isStale: true).isRow && !run.isRow)
        // Nothing new is written for a run, so an older extension reads it too.
        #expect(try !String(decoding: JSONEncoder().encode(run), as: UTF8.self).contains("activity"))
    }

    @Test("With nothing to measure it there is the clock, and nothing is worked out")
    func noDistance() throws {
        let body = RunBody(runID: UUID(), activity: .walking, isIndoor: true, plannedMetres: nil, startedAt: Self.six, distanceSource: .typed)
        let run = try Self.run(RunReading(body: body, now: Self.six + 60, signal: nil))
        #expect(run.distance == nil && run.strip == nil && run.pace == nil && run.ghost == nil && run.figures.isEmpty)
    }

    @Test("Nobody to race, an old heart rate and no pace yet are left out, never a dash")
    func leftOut() throws {
        let run = try Self.run(Self.reading(Self.body(against: nil), heartAt: Self.six))
        #expect(run.ghost == nil && run.strip?.ghost == nil && run.beats == nil)
        var begun = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: nil, startedAt: Self.six, distanceSource: .gps)
        begun.reach(12, at: Self.six + 4)
        #expect(try Self.run(Self.reading(begun, at: Self.six + 4)).pace == nil)
    }
}
