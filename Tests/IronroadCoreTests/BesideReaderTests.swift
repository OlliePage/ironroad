import Foundation
import Testing

@testable import IronroadCore

@Suite("What the iPhone and the Watch say to each other")
struct BesideReaderTests {
    private static let six = Date(timeIntervalSince1970: 1_798_394_400)
    private static let id = "5c0e7a52-0000-4000-8000-00000000a001"

    private func message(_ revision: Int, id: String = BesideReaderTests.id, records: Int = 0, overtakes: Int = 0) throws -> Data {
        let state = BesideState(workoutID: id, revision: revision, kind: .lift, startedAt: Self.six, records: records, overtakes: overtakes)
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
        let race = BesideState.Race(plannedMetres: 12_345.678, metresPerSecond: 4.166_666, cadence: 27.333, ghostName: String(repeating: letter, count: 60),
                                    ghostMetres: 12_345.678, ghostMetresPerSecond: 4.166_666, levels: marks, at: 6_000)
        let state = BesideState(workoutID: Self.id, revision: 123_456, kind: .ride, isIndoor: false, startedAt: at, pausedAt: at, countsFrom: at,
                                rest: .init(startedAt: at, endsAt: at.addingTimeInterval(150.123_4)), next: String(repeating: letter, count: 200),
                                metres: 12_345.678, records: 12, overtakes: 12, race: race)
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

    @Test("A pulse comes back as it was, and a newer app's does not")
    func pulse() throws {
        let pulse = BesidePulse(workoutID: Self.id, beatsPerMinute: 121, at: Self.six + 0.123_456)
        let data = try #require(pulse.data)
        #expect(BesidePulse(data) == pulse && data.count < 200)
        let newer = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"v\":1", with: "\"v\":2")
        #expect(BesidePulse(Data(newer.utf8)) == nil)
    }
}
