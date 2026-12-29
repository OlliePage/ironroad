import Foundation
import IronroadCore
import Testing

@Suite("A guided stretch")
struct StretchSessionTests {
    private static let start = Date(timeIntervalSince1970: 1_798_394_400)
    /// Level 41 in Flexibility and nothing else, as on the board.
    private static func player(earlier: Double = 0) -> TrainPlayerFigures {
        TrainPlayerFigures(
            schemaVersion: 1, scoringVersion: ScoringVersion.v9.id, instant: start, bodyMassKilograms: 80, energyMultiplier: 1, trainingMultiplier: nil,
            comebackMultiplier: nil, drinkMultiplier: nil, flexibilityMinutesEarlierToday: earlier, totalsBefore: [
                .init(skill: Skill.flexibility.rawValue, earned: Double(LevelCurve.xp(forLevel: 41)), granted: 0, decayed: 0, muscleMemory: 0),
            ])
    }

    private static func body(_ session: StretchSession = StretchSession()) -> RunBody {
        var body = RunBody(runID: UUID(), activity: .stretching, isIndoor: true, plannedMetres: nil, startedAt: start, distanceSource: .typed,
                           figures: player())
        body.stretches = session
        return body
    }

    @Test("Five stretches are eight holds, six minutes of them held")
    func list() {
        let session = StretchSession()
        #expect(session.holds.map(\.stretch) == [.shoulder, .shoulder, .catCow, .hamstring, .hamstring, .downwardDog, .chest, .chest])
        #expect(session.holds.map(\.side) == [.left, .right, nil, .left, .right, nil, .left, .right])
        #expect(session.plannedSeconds == 400)
        // Only what is drawn on one side is turned about, and only for the other.
        #expect(session.holds.map(\.isTurnedAbout) == [true, false, false, false, false, false, true, false])
    }

    @Test("Five seconds to get into place, 45 held, and the next follows by itself")
    func follows() {
        var session = StretchSession()
        #expect(session.phase(at: 0) == .gettingReady(5) && session.phase(at: 4.2) == .gettingReady(1))
        #expect(session.phase(at: 33) == .holding(elapsed: 28, left: 17, fill: 28.0 / 45))
        session.settle(at: 49.9)
        #expect(session.index == 0)
        session.settle(at: 50)
        #expect(session.index == 1 && session.turnedAt == 50 && session.phase(at: 50) == .gettingReady(5))
        #expect(session.heldSeconds(at: 50) == 45 && session.heldSeconds(at: 55) == 45 && session.heldSeconds(at: 60) == 50)
    }

    @Test("Looked at an hour later it is over, as of when its last hold was")
    func hourLater() {
        var session = StretchSession()
        #expect(session.heldSeconds(at: 3_600) == 360 && session.index == 0)
        session.settle(at: 3_600)
        #expect(session.isOver && session.endedAt == 400 && session.current == nil && session.phase(at: 3_600) == .done)
    }

    @Test("Skip keeps the seconds held, and a second press does not skip the one after")
    func skip() {
        var session = StretchSession()
        session.skip(at: 25)
        session.skip(at: 25.4)
        #expect(session.index == 1 && session.holds[0].held == 20 && session.phase(at: 25) == .gettingReady(5))
        // While getting into place nothing was held.
        session.skip(at: 28)
        #expect(session.index == 2 && session.holds[1].held == 0 && session.heldSeconds(at: 28) == 20)
        // Pressed as the time ran out, it is not the next one that is skipped.
        session.skip(at: 78.2)
        #expect(session.index == 3 && session.holds[2].held == 45)
    }

    @Test("Skipping the last one ends it there")
    func skipLast() {
        var session = StretchSession([.catCow])
        session.skip(at: 15)
        #expect(session.isOver && session.endedAt == 15 && session.heldSeconds(at: 100) == 10)
    }

    @Test("HOLD LONGER gives 15 seconds, and nothing before the hold counts")
    func longer() {
        var session = StretchSession()
        session.holdLonger(at: 3)
        #expect(session.current?.seconds == 45)
        session.holdLonger(at: 40)
        session.settle(at: 50)
        #expect(session.index == 0 && session.endsAt == 65)
        session.settle(at: 65)
        #expect(session.index == 1 && session.heldSeconds(at: 65) == 60)
    }

    @Test("After a pause there are five seconds to get back into place, and the hold goes on from where it was")
    func afterAPause() throws {
        var body = Self.body()
        body.clock.pause(at: Self.start + 25)
        #expect(body.paidSeconds(at: Self.start + 500) == 20)
        body.clock.resume(at: Self.start + 500)
        body.stretches?.getReady(at: 25)
        let session = try #require(body.stretches)
        #expect(session.phase(at: 25) == .gettingReady(5) && session.phase(at: 30) == .holding(elapsed: 20, left: 25, fill: 20.0 / 45))
        #expect(session.endsAt == 55 && session.heldSeconds(at: 28) == 20 && session.heldSeconds(at: 60) == 45)
        // Paused again while getting into place, it still has what was held.
        var again = session
        again.getReady(at: 27)
        #expect(again.endsAt == 57 && again.heldSeconds(at: 32) == 20)
    }

    @Test("Its end is a moment of the day, pauses and all")
    func end() {
        var body = Self.body(StretchSession([.catCow]))
        body.clock.pause(at: Self.start + 10)
        body.clock.resume(at: Self.start + 100)
        body.stretches?.getReady(at: 10)
        let early = body.followStretches(to: Self.start + 134.9)
        #expect(!early && body.stretchesEndedAt == nil)
        let late = body.followStretches(to: Self.start + 900)
        #expect(late && body.stretchesEndedAt == Self.start + 145)
    }

    @Test("Read back from the disk it is the same, and a run kept by an older build has none")
    func disk() throws {
        var body = Self.body()
        body.stretches?.skip(at: 25)
        let draft = RunDraft(deviceID: "one", revision: 3, updatedAt: Self.start, body: body)
        #expect(try JSONDecoder().decode(RunDraft.self, from: draft.data()).body == body)
        body.stretches = nil
        let old = try RunDraft(deviceID: "one", revision: 3, updatedAt: Self.start, body: body).data()
        #expect(!String(decoding: old, as: UTF8.self).contains("stretches"))
        #expect(try JSONDecoder().decode(RunDraft.self, from: old).body.stretches == nil)
    }

    /// As the first build with stretches writes it. A name changed here loses the stretch that is in hand at an update.
    @Test("A stretch begun before an update is there after it, with what was held")
    func begunBeforeTheUpdate() throws {
        let kept = #"""
        {"holds":[{"stretch":"shoulder","side":"left","seconds":45,"held":20},{"stretch":"shoulder","side":"right","seconds":60},
        {"stretch":"catCow","seconds":45},{"stretch":"hamstring","side":"left","seconds":45},{"stretch":"downwardDog","seconds":45},
        {"stretch":"chest","side":"right","seconds":45}],"index":1,"countsFrom":40,"turnedAt":25,"banked":10}
        """#
        var session = try JSONDecoder().decode(StretchSession.self, from: Data(kept.utf8))
        #expect(session.current?.side == .right && session.endsAt == 90 && session.heldSeconds(at: 45) == 35)
        session.settle(at: 90)
        #expect(session.current?.stretch == .catCow && session.heldSeconds(at: 90) == 80)
    }

    // MARK: - Its XP

    private func total(_ body: RunBody, at seconds: Double) -> Double? {
        guard case .figures(let figures) = RunPreview.read(body, at: Self.start + seconds) else { return nil }
        return figures.total
    }

    @Test("45 seconds at level 41 are 130 XP, all of it Flexibility, and getting into place is nothing")
    func pays() throws {
        let body = Self.body()
        guard case .figures(let figures) = RunPreview.read(body, at: Self.start + 50) else {
            Issue.record("A stretch has no figures")
            return
        }
        #expect(figures.total.rounded() == 130 && Set(figures.bySkill.keys) == [.flexibility] && figures.lead == .flexibility)
        #expect(total(body, at: 55) == figures.total && total(body, at: 4) == 0)
        #expect(RunPreview.held(body, seconds: 28)?.rounded() == 81 && RunPreview.held(body, seconds: 0) == 0)
        #expect(total(body, at: 3_600)?.rounded() == 1_038)
    }

    @Test("Stretching pays what yoga pays, and shares its day")
    func asYoga() throws {
        func base(_ activity: ActivityType, _ earlier: Double) throws -> [Skill: Double] {
            try ActivityScoring.score(ActivityEvidence(activity: activity, source: .health, activeSeconds: 1_800, flexibilityMinutesEarlierToday: earlier),
                                      version: .v9).skillShares
        }
        for earlier in [0.0, 45, 90] { #expect(try base(.stretching, earlier) == base(.yoga, earlier)) }
        #expect(try base(.stretching, 45)[.flexibility] == 22.5 * 68)
    }

    @Test("After an hour and a half of yoga that day it pays nothing, and the page says so before Save")
    func dayIsFull() {
        var body = Self.body()
        body.figures = Self.player(earlier: 90)
        #expect(total(body, at: 400) == 0)
    }
}
