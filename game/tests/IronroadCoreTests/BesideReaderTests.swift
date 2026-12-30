import Foundation
import Testing

@testable import IronroadCore

@Suite("What the iPhone and the Watch say to each other")
struct BesideReaderTests {
    private static let six = Date(timeIntervalSince1970: 1_798_394_400)
    private static let id = "5c0e7a52-0000-4000-8000-00000000a001"

    private func message(_ revision: Int, id: String = BesideReaderTests.id, records: Int = 0, overtakes: Int = 0, overtaken: Int? = nil) throws -> Data {
        let state = BesideState(workoutID: id, revision: revision, kind: .lift, startedAt: Self.six, records: records, overtakes: overtakes,
                                overtaken: overtaken)
        return try #require(state.data)
    }

    @Test("An older message that comes late is passed over, and so is one of another workout")
    func order() throws {
        var reader = BesideReader()
        _ = reader.take(try message(7))
        _ = reader.take(try message(6))
        #expect(reader.state?.revision == 7)
        _ = reader.take(try message(8, id: "another"))
        #expect(reader.state?.revision == 7 && reader.state?.workoutID == Self.id)
    }

    @Test("A record taps once, and one already counted when the Watch joined taps nobody")
    func records() throws {
        var reader = BesideReader(), joining = BesideReader()
        let first = reader.take(try message(1)), second = reader.take(try message(2, records: 1)), third = reader.take(try message(3, records: 1))
        #expect(first.isEmpty && second == [.record] && third.isEmpty)
        let joined = joining.take(try message(9, records: 3))
        #expect(joined.isEmpty)
    }

    @Test("Two overtakes in one message tap once, beside a record")
    func overtakes() throws {
        var reader = BesideReader()
        _ = reader.take(try message(1))
        let two = reader.take(try message(2, overtakes: 2)), both = reader.take(try message(3, records: 1, overtakes: 3))
        #expect(two == [.overtake] && both == [.record, .overtake])
        // Being passed has a tap of its own, and an older iPhone never says it.
        let fell = reader.take(try message(4, records: 1, overtakes: 3, overtaken: 61)), same = reader.take(try message(5, records: 1, overtakes: 3, overtaken: 61))
        #expect(fell == [.overtaken] && same.isEmpty)
    }

    @Test("A newer app's message and one that is no message change nothing")
    func strangers() throws {
        var reader = BesideReader()
        _ = reader.take(try message(1))
        let newer = String(decoding: try message(2, records: 1), as: UTF8.self).replacingOccurrences(of: "\"v\":1", with: "\"v\":2")
        #expect(newer.contains("\"v\":2"))
        let taps = reader.take(Data(newer.utf8)) + reader.take(Data("heart".utf8))
        #expect(taps.isEmpty && reader.state?.revision == 1)
    }

    @Test("An iPhone with no workout ends whichever one the Watch helps with")
    func nothing() throws {
        var reader = BesideReader()
        _ = reader.take(try message(40))
        let nothing = try #require(BesideState.nothing(at: Self.six).data)
        _ = reader.take(nothing)
        #expect(reader.state?.ended == true && reader.state?.workoutID == Self.id)
        var fresh = BesideReader()
        _ = fresh.take(nothing)
        #expect(fresh.state?.ended == true)
    }

    @Test("The longest message there can be is under 1,024 bytes, and comes back as it was", arguments: ["x", "é", "👨‍👩‍👧"])
    func size(letter: String) throws {
        let at = Self.six.addingTimeInterval(1_234.567_891)
        let marks = (1...6).map { BesideState.Race.Mark(skill: .conditioning, level: 90 + $0, atMetres: Double($0) * 1_234.567, isReached: false) }
        let race = BesideState.Race(plannedMetres: 12_345.678, plannedSeconds: 7_200, metresPerSecond: 14.166_666, usualSpeed: 14.166_666, cadence: 127.333, ghostName: String(repeating: letter, count: 60),
                                    ghostMetres: 12_345.678, ghostMetresPerSecond: 4.166_666, levels: marks, at: 6_000)
        let state = BesideState(workoutID: Self.id, revision: 123_456, kind: .ride, isIndoor: false, startedAt: at, pausedAt: at, countsFrom: at,
                                rest: .init(startedAt: at, endsAt: at.addingTimeInterval(150.123_4)), next: String(repeating: letter, count: 200),
                                metres: 12_345.678, records: 12, overtakes: 6_012, overtaken: 5_912, race: race,
                                player: BesideState.mark(of: "https://ironroad.fly.dev#credential-" + String(repeating: "a1", count: 32)))
        let data = try #require(state.data)
        #expect(data.count < BesideState.mostBytes, "\(data.count) bytes")
        #expect(BesideState(data) == state)
        // The four nearest to where the player is.
        #expect(state.race?.levels.map(\.level) == [93, 94, 95, 96])
        if letter == "x" { #expect(state.next?.count == 80 && state.race?.ghostName?.count == 60) }
    }

    @Test("A message with no race in it reads")
    func noRace() throws {
        let data = try message(1)
        #expect(!String(decoding: data, as: UTF8.self).contains("race"))
        let read = try #require(BesideState(data))
        #expect(read.race == nil && read.rest == nil && !read.ended && read.recording == nil)
    }

    @Test("A message says whose workout it is, to the last one, and an older app's says nothing of it")
    func player() throws {
        let mine = BesideState.mark(of: "https://one.test#credential-a"), friends = BesideState.mark(of: "https://one.test#credential-b")
        #expect(mine != friends && mine.count == 16 && mine == BesideState.mark(of: "https://one.test#credential-a"))
        let state = BesideState(workoutID: Self.id, kind: .lift, startedAt: Self.six).of(mine)
        #expect(state.player == mine && state.numbered(4).player == mine && state.over.player == mine)
        let sent = try #require(state.numbered(4).data)
        #expect(BesideState(sent) == state.numbered(4))
        let older = try message(1)
        #expect(!String(decoding: older, as: UTF8.self).contains("player") && BesideState(older)?.player == nil)
    }

    @Test("The clock is the run's own, stands still in a pause, and is the same message a minute later")
    func clock() throws {
        var run = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: nil, startedAt: Self.six, distanceSource: .gps)
        run.clock.reach(Self.six + 60)
        let before = BesideState(run)
        run.clock.reach(Self.six + 120)
        #expect(BesideState(run) == before && before.activeSeconds(at: Self.six + 120) == 120)
        run.clock.pause(at: Self.six + 130)
        let paused = BesideState(run)
        #expect(paused.pausedAt == Self.six + 130 && paused.activeSeconds(at: Self.six + 500) == 130)
        run.clock.resume(at: Self.six + 190)
        let after = BesideState(run)
        #expect(after.pausedAt == nil && after.activeSeconds(at: Self.six + 200) == 140)
        #expect(after.recording == WorkoutRecordingKind(activity: .running, isIndoor: false))
    }

    @Test("A run says for itself when a ghost has been passed, and the Watch taps for it once")
    func passesGhost() throws {
        var run = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: nil, startedAt: Self.six, distanceSource: .gps)
        // It goes 200 m in a minute.
        let ghost = Ghost(kind: .lastTime, name: "Last time", raceSeconds: 1_800, distanceMetres: 6_000, headStartMetres: 0)
        run.race = RaceState(activity: .running, plannedMetres: nil, ghost: ghost)
        var reader = BesideReader(), taps: [BesideReader.Tap] = []
        for second in 1...300 {
            // 40 m behind after two minutes, and 170 m in front after five.
            let seconds = Double(second), metres = seconds <= 120 ? seconds * 3 : 360 + (seconds - 120) * 4.5
            run.reach(metres, at: Self.six + seconds)
            run.reachRace(at: Self.six + seconds, ahead: [], reached: [])
            let data = try #require(BesideState(run).numbered(second).data)
            taps += reader.take(data)
        }
        #expect(run.race?.passedAt != nil && taps == [.overtake])
    }

    // MARK: - The race of a row or a ride

    /// Four metres a second for a minute, against a ghost that goes 5 km in 1,250 seconds from 10 m behind.
    private func outing(_ activity: ActivityType, metres: Double = 240) -> RunBody {
        var run = RunBody(runID: UUID(), activity: activity, isIndoor: true, plannedMetres: 5_000, startedAt: Self.six, distanceSource: .machine)
        run.race = RaceState(activity: activity, plannedMetres: 5_000,
                             ghost: Ghost(kind: .lastTime, name: "Last time", raceSeconds: 1_250, distanceMetres: 5_000, headStartMetres: 0))
        for second in 1...60 {
            run.reach(metres * Double(second) / 60, at: Self.six + Double(second))
            run.reachRace(at: Self.six + Double(second), ahead: [LevelAhead(skill: .back, level: 57, atMetres: 740)], reached: [])
        }
        return run
    }

    @Test("A row and a ride tell their race. A run, and anything paused, has none to tell")
    func toldRace() throws {
        let row = outing(.rowing), race = try #require(BesideState.Race(row, at: Self.six + 60))
        #expect(race.plannedMetres == 5_000 && race.ghostName == "Last time" && race.cadence == nil)
        #expect(race.levels == [.init(skill: .back, level: 57, atMetres: 740, isReached: false)])
        #expect(abs((race.metresPerSecond ?? 0) - 4) < 0.01 && abs((race.usualSpeed ?? 0) - 4) < 0.01 && abs((race.ghostMetresPerSecond ?? 0) - 4) < 0.01)
        #expect(abs((race.ghostMetres ?? 0) - 240) < 1)
        #expect(BesideState.Race(outing(.cycling), at: Self.six + 60) != nil && BesideState.Race(outing(.running), at: Self.six + 60) == nil)
        var paused = row
        paused.clock.pause(at: Self.six + 60)
        #expect(BesideState.Race(paused, at: Self.six + 61) == nil)
    }

    /// Every second a message, from second 0.
    private func told(_ second: Int, metres: Double, ghost: Double?, levels: [BesideState.Race.Mark] = [], overtakes: Int = 0, id: String = "row") -> BesideState {
        BesideState(workoutID: id, revision: second, kind: .row, startedAt: Self.six, metres: metres, overtakes: overtakes,
                    race: .init(plannedMetres: 5_000, metresPerSecond: 4, ghostName: ghost.map { _ in "Last time" }, ghostMetres: ghost,
                                ghostMetresPerSecond: ghost.map { _ in 4 }, levels: levels, at: metres))
    }

    @Test("Between messages the river runs on for three seconds, and then everybody waits")
    func roadRunsOn() throws {
        var road = BesideRoad()
        #expect(road.instant(at: Self.six) == nil && road.strip(at: Self.six) == nil)
        road.take(told(1, metres: 1_000, ghost: 990), at: Self.six)
        let now = try #require(road.instant(at: Self.six)), later = try #require(road.instant(at: Self.six + 2)), lost = try #require(road.instant(at: Self.six + 30))
        #expect(now.you == 1_000 && abs(later.you - 1_008) < 0.01 && abs(lost.you - 1_012) < 0.01)
        #expect(abs((lost.ghosts.first?.metres ?? 0) - 1_002) < 0.01 && lost.gap == 10 && !later.isStanding && lost.isStanding && lost.ghosts.first?.isStanding == true)
        #expect(road.strip(at: Self.six)?.you == 0.2 && road.strip(at: Self.six)?.hasFlag == true)
        // An iPad's row has no race in it: its river has nobody else there, and no end.
        road.take(BesideState(workoutID: "row", revision: 2, kind: .row, startedAt: Self.six, metres: 1_012), at: Self.six + 31)
        let alone = try #require(road.instant(at: Self.six + 31))
        #expect(alone.you == 1_012 && alone.ghosts.isEmpty && road.share(at: Self.six + 31) == nil)
        road.take(BesideState(workoutID: "run", revision: 1, kind: .run, startedAt: Self.six, metres: 1_012), at: Self.six + 32)
        #expect(road.instant(at: Self.six + 32) == nil)
    }

    @Test("In a pause the river stands where it was, with the same ghost, and it goes on after")
    func roadPaused() throws {
        var road = BesideRoad()
        road.take(told(1, metres: 1_000, ghost: 990), at: Self.six)
        road.take(BesideState(workoutID: "row", revision: 2, kind: .row, startedAt: Self.six, pausedAt: Self.six + 1, metres: 1_004), at: Self.six + 1)
        let early = try #require(road.instant(at: Self.six + 1)), late = try #require(road.instant(at: Self.six + 60))
        #expect(early.you == late.you && late.isStanding && late.name == "Last time" && road.share(at: Self.six + 60) == road.share(at: Self.six + 1))
        road.take(told(3, metres: 1_005, ghost: 995), at: Self.six + 61)
        #expect(road.instant(at: Self.six + 61)?.isStanding == false)
    }

    @Test("Passing somebody, and a level, show once. Those from before the Watch came do not")
    func roadMoments() throws {
        func mark(_ level: Int, _ metres: Double, _ isReached: Bool) -> BesideState.Race.Mark { .init(skill: .back, level: level, atMetres: metres, isReached: isReached) }
        var road = BesideRoad()
        road.take(told(1, metres: 1_000, ghost: 1_001, levels: [mark(56, 900, true), mark(57, 1_004, false)], overtakes: 1), at: Self.six)
        let first = try #require(road.instant(at: Self.six))
        #expect(first.inFrontFor == nil && first.bursts.isEmpty && first.stones.count == 2)
        road.take(told(2, metres: 1_005, ghost: 1_004, levels: [mark(56, 900, true), mark(57, 1_004, true)], overtakes: 2), at: Self.six + 1)
        let passed = try #require(road.instant(at: Self.six + 2))
        #expect(passed.inFrontFor == 1 && passed.bursts.map(\.atMetres) == [1_004] && passed.bursts.first?.seconds == 1)
        #expect(road.levelUp(at: Self.six + 2)?.mark.level == 57 && road.levelUp(at: Self.six + 20) == nil)
        #expect(road.instant(at: Self.six + 20)?.bursts.isEmpty == true)
        // Another workout begins its own road.
        road.take(told(1, metres: 20, ghost: nil, id: "next"), at: Self.six + 30)
        let next = try #require(road.instant(at: Self.six + 30))
        #expect(next.you == 20 && next.ghosts.isEmpty && next.name == nil && next.inFrontFor == nil)
    }

    @Test("A pulse comes back as it was, and a newer app's does not")
    func pulse() throws {
        let pulse = BesidePulse(workoutID: Self.id, beatsPerMinute: 121, at: Self.six + 0.123_456)
        let data = try #require(pulse.data)
        #expect(BesidePulse(data) == pulse && data.count < 200)
        let newer = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"v\":1", with: "\"v\":2")
        #expect(BesidePulse(Data(newer.utf8)) == nil)
    }
}
