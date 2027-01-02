import Foundation
import Testing

@testable import IronroadCore

@Suite("A rival joins a measured row")
struct RowRivalTests {
    private let start = Date(timeIntervalSince1970: 1_798_394_400)

    private func row(_ byte: String = "00", activity: ActivityType = .rowing, source: ActivityDistanceSource = .machine,
                     previous: Double = 5_000, kind: GhostKind = .lastTime, optIn: Bool = true, ghostID: String = "past") throws -> RunBody {
        let id = try #require(UUID(uuidString: "4CA9380A-128B-47AB-8071-AD2CF22101\(byte)"))
        var body = RunBody(runID: id, activity: activity, isIndoor: true, plannedMetres: 5_000, startedAt: start, distanceSource: source)
        let ghost = Ghost(kind: kind, name: "Last time", raceSeconds: 1_250, distanceMetres: previous, headStartMetres: 0, runID: ghostID)
        body.race = RaceState(activity: activity, plannedMetres: 5_000, ghost: ghost, allowsRowRival: optIn)
        return body
    }

    private func reach(_ body: inout RunBody, _ metres: Double, _ seconds: Double) {
        body.reach(metres, at: start + seconds)
        body.reachRace(at: start + seconds)
    }

    private let prior = "activity-health-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f301"

    private var enabled: RivalProfile {
        var season = RivalCareer(seed: 7, daysPerWeek: 1, weeklyXP: 0, levels: [.init(skill: "back", level: 75)], difficulty: .normal).season
        season.equipped = ["stoker_gauntlets"]
        var profile = RivalProfile(settings: .init(revision: 7, state: .active, name: "Kellan"), weekStart: start,
                                   trainingDays: [1, 1, 1, 1], meetingsThisWeek: 0, season: season)
        profile.rowReturnsEnabled = true
        return profile
    }

    private func reply(_ run: RunBody, ghost: String? = nil, line: Double = 5_000, speed: Double = 3.5) -> RivalProfile {
        var answer = enabled
        answer.rowMeeting = RivalRowMeeting(runID: run.runID, ghostID: ghost ?? prior, line: line, factor: 1.05,
                                            ghostSpeed: speed, meetingID: UUID())
        return answer
    }

    @Test("Only the invited measured row sends its original personal ghost and target")
    func invitation() throws {
        var body = try row(optIn: false, ghostID: prior)
        #expect(body.rowRivalRequest(enabled) == nil)
        reach(&body, 100, 25)
        let request = try #require(body.rowRivalRequest(enabled))
        #expect(request.workoutID == body.runID && request.rowGhostID == prior && request.rowMetres == 5_000)
        var older = enabled
        older.rowReturnsEnabled = nil
        var capped = RivalProfile(settings: enabled.settings, weekStart: start, trainingDays: [], meetingsThisWeek: 1)
        capped.rowReturnsEnabled = true
        #expect(body.rowRivalRequest(older) == nil && body.rowRivalRequest(capped) == nil)
        for var other in try [row("40", ghostID: prior), row(source: .typed, ghostID: prior), row(ghostID: "outing-imported"),
                              row(previous: 3_000, ghostID: prior), row(kind: .setPace, ghostID: prior)] {
            reach(&other, 100, 25)
            #expect(other.rowRivalRequest(enabled) == nil)
        }
        let wrong = try row("01", ghostID: prior)
        for bad in [enabled, reply(wrong), reply(body, ghost: prior + "2"), reply(body, line: 1_000), reply(body, speed: 0)] {
            let accepted = body.acceptRowRival(bad, for: request)
            #expect(!accepted)
        }
        reach(&body, 2_500, 625)
        let late = reply(body)
        let accepted = body.acceptRowRival(late, for: request)
        #expect(!accepted && body.race?.instant(atRaceSeconds: 625).rival == nil)
        #expect(body.race?.rivalBody == nil)
    }

    @Test("The server's frozen pace survives a restart and a changed ghost. Only the observed win can be checked after Save",
          arguments: [true, false])
    func frozenMeeting(win: Bool) throws {
        var body = try row(optIn: false, ghostID: prior)
        reach(&body, 100, 25)
        let request = try #require(body.rowRivalRequest(enabled)), answer = reply(body)
        let accepted = body.acceptRowRival(answer, for: request)
        #expect(accepted && body.rowRivalRequest(enabled) == nil)
        let replacement = reply(body, speed: 4)
        let repeated = body.acceptRowRival(replacement, for: request)
        #expect(!repeated)
        body = try JSONDecoder().decode(RunBody.self, from: JSONEncoder().encode(body))
        body.clock.pause(at: start + 25)
        body.pauseRace(at: start + 25)
        body.race(.pace(500, kit: .rowing), at: start + 26)
        body.clock.resume(at: start + 125)
        body.resumeRace(at: start + 125)
        reach(&body, 100, 125)
        reach(&body, 2_500, 725)
        let instant = try #require(body.race?.instant(atRaceSeconds: 725))
        let rival = try #require(instant.rival)
        #expect(instant.rivalName == "Kellan" && abs(rival.metresPerSecond - 3.5 * 1.05) < 0.001)
        #expect(instant.rivalBody == OwnBody(levels: [.back: 75], worn: [.hands: "stoker_gauntlets"]))
        let seconds = win ? 1_350.0 : 1_460.0
        reach(&body, 5_000, seconds)
        #expect(body.winningRowMeetingID == nil)
        body.finish(at: start + seconds)
        #expect(body.rivalResult(at: start + seconds)?.youWon == win)
        #expect(body.winningRowMeetingID == (win ? answer.rowMeeting?.meetingID : nil))
        body.typedMetres = 5_000
        #expect(body.winningRowMeetingID == nil)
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
        let race = BesideState.Race(plannedMetres: 20_000, metresPerSecond: 4.2, usualSpeed: 4.01, cadence: 27.6, ghostName: String(repeating: "é", count: 60),
                                    ghostMetres: 12_345.678, ghostMetresPerSecond: 4.166_666, rival: rival, levels: marks)
        let controls = BesideRow(phase: .live, rowerConnected: true, rivalName: "Rook")
        let state = BesideState(workoutID: UUID().uuidString, revision: 123_456, kind: .row, startedAt: start, metres: 12_345.678,
                                overtakes: 6_012, overtaken: 5_912, race: race, player: String(repeating: "a", count: 16), hasPennant: true, row: controls)
        let data = try #require(state.data)
        #expect(data.count < BesideState.mostBytes)
        #expect(BesideState(data) == state)

        // A Watch joining halfway must receive every marker, control and
        // piece of kit in its first message, without borrowing an earlier one.
        let look = OwnBody(levels: [.quads: 99, .chest: 62, .core: 40], worn: [
            .head: "blackiron_helm", .body: "blackiron_cuirass", .legs: "blackiron_greaves",
            .feet: "blackiron_sabatons", .hands: "blackiron_gauntlets", .weapon: "ironbound_barbell",
            .neck: "road_amulet", .ring: "lotus_band"
        ])
        let full = BesideState(workoutID: state.workoutID, revision: state.revision, kind: .row,
                               startedAt: start, metres: state.metres, overtakes: state.overtakes,
                               overtaken: state.overtaken, race: race, player: state.player, hasPennant: true, row: controls, rivalBody: look)
        let crowded = try #require(full.data)
        #expect(crowded.count < BesideState.mostBytes)
        var reader = BesideReader()
        _ = reader.take(crowded)
        #expect(reader.state == full)
        // Another catalogue must never turn an index into a different item.
        var message = try #require(JSONSerialization.jsonObject(with: crowded) as? [String: Any])
        let encoded = try #require(message["kit"] as? String)
        var bytes = try #require(Data(base64Encoded: encoded))
        bytes[0] ^= 1
        message["kit"] = bytes.base64EncodedString()
        let incompatible = try JSONSerialization.data(withJSONObject: message)
        #expect(BesideState(incompatible) == state)
        _ = reader.take(try #require(state.numbered(state.revision + 1).of(String(repeating: "b", count: 16)).data))
        #expect(reader.state?.rivalBody == nil)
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
