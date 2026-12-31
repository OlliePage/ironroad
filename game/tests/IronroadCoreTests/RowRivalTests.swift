import Foundation
import Testing

@testable import IronroadCore

@Suite("A rival joins a measured row")
struct RowRivalTests {
    private let start = Date(timeIntervalSince1970: 1_798_394_400)

    private func row(_ byte: String = "00", activity: ActivityType = .rowing, source: ActivityDistanceSource = .machine,
                     previous: Double = 5_000, kind: GhostKind = .lastTime, optIn: Bool = true) throws -> RunBody {
        let id = try #require(UUID(uuidString: "4CA9380A-128B-47AB-8071-AD2CF22101\(byte)"))
        var body = RunBody(runID: id, activity: activity, isIndoor: true, plannedMetres: 5_000, startedAt: start, distanceSource: source)
        let ghost = Ghost(kind: kind, name: "Last time", raceSeconds: 1_250, distanceMetres: previous, headStartMetres: 0, runID: "past")
        body.race = RaceState(activity: activity, plannedMetres: 5_000, ghost: ghost, allowsRowRival: optIn)
        return body
    }

    private func reach(_ body: inout RunBody, _ metres: Double, _ seconds: Double) {
        body.reach(metres, at: start + seconds)
        body.reachRace(at: start + seconds)
    }

    @Test("Existing callers and older saved rows remain ordinary ghost races")
    func ordinaryRow() throws {
        var body = try row(optIn: false)
        let previous = try #require(body.race?.race.first)
        body.race = RaceState(activity: .rowing, plannedMetres: 5_000, ghost: previous)
        reach(&body, 2_490, 620)
        let data = try JSONEncoder().encode(body)
        #expect(!String(decoding: data, as: UTF8.self).contains("allowsRowRival"))
        body = try JSONDecoder().decode(RunBody.self, from: data)
        reach(&body, 2_550, 634)
        let now = start + 634
        let message = BesideState(body, race: .init(body, at: now))
        #expect(message.race?.rival == nil)
        #expect(message.race?.ghostName == "Last time")
        reach(&body, 5_000, 1_210)
        #expect(body.rivalResult(at: start + 1_210) == nil)
        #expect(body.raceWinner(at: start + 1_210) == .you)
    }

    @Test("Only some rows have a rival. Changing your ghost cannot move his finish or replace the ghost's own score")
    func encounter() throws {
        var body = try row()
        reach(&body, 2_496, 624)
        #expect(body.race?.instant(atRaceSeconds: 624).rival == nil)
        reach(&body, 2_504, 626)
        let initial = try #require(body.race?.instant(atRaceSeconds: 626))
        let rival = try #require(initial.rival)
        #expect(abs(rival.joinedFor - 1) < 0.001)
        #expect(abs(rival.metresPerSecond - 4.2) < 0.001)
        #expect(initial.ghosts.count == 1 && initial.name == "Last time")
        let saved = try JSONEncoder().encode(body)
        body = try JSONDecoder().decode(RunBody.self, from: saved)
        body.pauseRace(at: start + 626)
        body.race(.pace(500, kit: .rowing), at: start + 628)
        body.resumeRace(at: start + 630)
        reach(&body, 5_000, 1_210)
        let result = try #require(body.rivalResult(at: start + 1_210))
        #expect(result.youWon && result.canRoll)
        #expect(abs(result.rivalSeconds - (625 + 2_500 / 4.2)) < 0.001)
        #expect(body.raceWinner(at: start + 1_210) == .nobody)
        reach(&body, 5_050, 1_230)
        #expect(body.rivalResult(at: start + 1_230) == result)
    }

    @Test("No interruption for a different draw, another activity, typed distance, dissimilar row or invented pace")
    func quiet() throws {
        for var body in try [row("40"), row(activity: .cycling), row(source: .typed), row(previous: 1_000), row(kind: .setPace)] {
            reach(&body, 2_500, 625)
            #expect(body.race?.instant(atRaceSeconds: 625).rival == nil)
            reach(&body, 5_000, 1_100)
            #expect(body.rivalResult(at: start + 1_100) == nil)
        }
    }

    @Test("Going past is measured once and arrives with the same ghost and gap on the wrist")
    func beside() throws {
        var body = try row()
        reach(&body, 2_500, 625)
        reach(&body, 2_600, 650)
        reach(&body, 2_650, 660)
        let now = start + 660
        let message = BesideState(body, race: .init(body, at: now), hasPennant: true).numbered(1).of("player")
        #expect(message.hasPennant && message.over.hasPennant)
        let data = try #require(message.data)
        #expect(data.count < BesideState.mostBytes)
        var road = BesideRoad()
        road.take(BesideState(data), at: now)
        let shown = try #require(road.instant(at: now))
        #expect(shown.ghosts.count == 1)
        #expect(shown.rival?.gap == 3 && shown.rival?.passedFor == 0)
        #expect(road.instant(at: now + 5)?.rival?.passedFor == nil)
        #expect(road.instant(at: now + 5)?.rival?.isStanding == true)
        #expect(body.rivalResult(at: now) == nil)
        reach(&body, 5_000, 1_240)
        body.finishPressedAt = start + 1_240
        body.clock.pause(at: start + 1_240)
        let finish = try #require(BesideState(body).numbered(9).over.data)
        #expect(BesideState(finish)?.hasPennant == false)
        let result = try #require(BesideState(finish)?.rivalResult)
        #expect(!result.youWon && !result.canRoll)
        #expect(body.raceWinner(at: start + 1_240) == .you)
        #expect(!RowRivalResult(yourSeconds: 1_250, rivalSeconds: 1_250).canRoll)
    }

    @Test("The slower first half caps Rook's speed, leaving out a pause. He keeps racing once he joins")
    func pause() throws {
        var body = try row()
        reach(&body, 1_000, 300)
        body.clock.pause(at: start + 300)
        body.pauseRace(at: start + 300)
        body.clock.resume(at: start + 400)
        body.resumeRace(at: start + 400)
        reach(&body, 1_000, 400)
        reach(&body, 2_500, 850)
        let rival = try #require(body.race?.instant(atRaceSeconds: 850).rival)
        #expect(abs(rival.metresPerSecond - 3.5) < 0.001)
        body.clock.pause(at: start + 850)
        body.pauseRace(at: start + 850)
        #expect(body.race?.instant(atRaceSeconds: 860).rival?.gap == -35)
    }

    @Test("A rowing message fits the wrist even with four levels, a long name and an overtake")
    func size() throws {
        let marks = (1...4).map { BesideState.Race.Mark(skill: .conditioning, level: 90 + $0, atMetres: Double($0) * 1_234.567, isReached: false) }
        let rival = RowRivalInstant(metres: 12_345.678, gap: 12.34, metresPerSecond: 4.166_666, joinedFor: 1_234.567, passedFor: 1.234)
        let race = BesideState.Race(plannedMetres: 20_000, metresPerSecond: 4.2, usualSpeed: 4.01, ghostName: String(repeating: "é", count: 60),
                                    ghostMetres: 12_345.678, ghostMetresPerSecond: 4.166_666, rival: rival, levels: marks)
        let state = BesideState(workoutID: UUID().uuidString, revision: 123_456, kind: .row, startedAt: start, metres: 12_345.678,
                                overtakes: 6_012, overtaken: 5_912, race: race, player: String(repeating: "a", count: 16), hasPennant: true)
        let data = try #require(state.data)
        #expect(data.count < BesideState.mostBytes)
        #expect(BesideState(data) == state)
    }

    @Test("Watch controls follow the current row, its player and its clock")
    func commands() throws {
        var body = try row()
        reach(&body, 2_500, 625)
        let now = start + 625
        let live = BesideRow(phase: .live, rowerConnected: true)
        let host = BesideState(body, race: .init(body, at: now, strokes: 27), row: live)
        let sent = host.of("owner").numbered(12)
        let sentData = try #require(sent.data)
        let display = try #require(BesideState(sentData))
        #expect(display.race?.cadence == 27)
        #expect(display.row == live && display.over.row == nil)
        let pause = BesideRowCommand(display, action: .pause, at: now)
        let pauseData = try #require(pause.data)
        let received = try #require(BesideRowCommand(pauseData))
        #expect(received.applies(to: sent.numbered(14), now: now + 1))
        #expect(!received.applies(to: sent.of("someone else"), now: now))
        #expect(!received.applies(to: host, now: now))
        #expect(!received.applies(to: sent.over, now: now))
        #expect(!received.applies(to: sent, now: now + 10))
        #expect(received.relayed(for: host).applies(to: host, now: now))
        #expect(!BesideRowCommand(display, action: .save, at: now).applies(to: display, now: now))
        #expect(!BesideRowCommand(display, action: .discard, at: now).applies(to: display, now: now))
        body.clock.pause(at: now)
        #expect(!received.applies(to: BesideState(body, row: live).of("owner"), now: now))
    }
}
