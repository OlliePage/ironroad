import Foundation
import Testing

@testable import IronroadCore

private let day: Double = 86_400
private let fed = Date(timeIntervalSince1970: 1_700_000_000)
private func at(_ days: Double) -> Date { fed.addingTimeInterval(days * day) }

/// `docs/superpowers/specs/2026-12-27-fading-redesign-design.md`.
@Suite("Fading speed")
struct FadingSpeedTests {
    /// A fifth of the way through level 56.
    private let best56 = 0.8 * Double(LevelCurve.xp(forLevel: 56)) + 0.2 * Double(LevelCurve.xp(forLevel: 57))

    private func award(_ id: String, _ xp: Double, on date: Date, skill: Skill = .chest) -> ProjectionEntry {
        .derivedAward(DerivedAwardEntry(id: id, occurredAt: date, scoringVersion: 1, xpBySkill: [skill: xp], source: "test"))
    }

    private func replay(_ stream: [ProjectionEntry], to date: Date, _ speeds: [(Double, SkillDecay.Speed)],
                        pauses: [SkillDecay.PauseInterval] = []) throws -> ProjectionState {
        try Projection.replay(stream: stream, versions: ScoringVersion.registry, evaluateDecayThrough: date, decayPauses: pauses,
                              decaySpeeds: speeds.map { .init(startsAt: at($0.0), speed: $0.1) })
    }

    private func chest(_ days: Double, _ speeds: [(Double, SkillDecay.Speed)]) throws -> SkillTotals {
        try #require(try replay([award("a", best56, on: fed)], to: at(days), speeds).totals[.chest])
    }

    @Test("Each speed takes the levels worked out by hand for a best of 56",
          arguments: [(SkillDecay.Speed.easy, [56, 53, 47]), (.normal, [55, 52, 47]), (.hard, [53, 49, 41])])
    func levelsByHand(speed: SkillDecay.Speed, levels: [Int]) throws {
        #expect(try [14.0, 28, 84].map { try chest($0, [(-1, speed)]).level } == levels)
    }

    @Test("Nothing fades inside the wait, and it starts straight after")
    func waits() throws {
        for (speed, wait) in [(SkillDecay.Speed.easy, 14.0), (.normal, 7), (.hard, 7)] {
            #expect(try chest(wait, [(-1, speed)]).decayed == 0)
            #expect(try chest(wait + 0.5, [(-1, speed)]).decayed > 0)
        }
    }

    @Test("A speed starting after two idle weeks takes nothing for those weeks")
    func neverBackDated() throws {
        #expect(try chest(14, [(14, .normal)]).decayed == 0)
        // The first day costs what one day costs, and no more.
        let first = try chest(15, [(14, .normal)]).decayed
        #expect(abs(first - (try chest(8, [(-1, .normal)]).decayed)) < 1e-6)
    }

    @Test("What had faded before the first speed is unchanged by it")
    func earlierFadingStands() throws {
        let before = try replay([award("a", best56, on: fed)], to: at(40), [])
        let after = try replay([award("a", best56, on: fed)], to: at(40), [(40, .normal)])
        #expect(before.decayEvents == after.decayEvents)
        #expect(before.totals == after.totals)
    }

    @Test("A skill below its best fades from the level it has, one week after training")
    func fadesFromTheLevelHeld() throws {
        // Ninety idle days, then one small session: well below best.
        let stream = [award("a", best56, on: fed), award("b", 100, on: at(90))]
        let speeds: [(Double, SkillDecay.Speed)] = [(80, .normal)]
        let trained = try #require(try replay(stream, to: at(90), speeds).totals[.chest])
        #expect(trained.level < trained.peakLevel)
        #expect(try replay(stream, to: at(97), speeds).totals[.chest]?.total == trained.total)
        #expect(try #require(try replay(stream, to: at(98), speeds).totals[.chest]).total < trained.total)
    }

    @Test("A gentler speed gives nothing back, and stops the fading until its own wait ends")
    func gentlerGivesNothingBack() throws {
        let faded = try chest(10, [(-1, .hard)]).total
        #expect(try chest(14, [(-1, .hard), (10, .easy)]).total == faded)
        #expect(try chest(16, [(-1, .hard), (10, .easy)]).total < faded)
        // Below Normal's floor already: it stays, and never rises.
        let deep = try chest(200, [(-1, .hard)])
        #expect(deep.level == 41)
        #expect(try chest(300, [(-1, .hard), (200, .normal)]).total == deep.total)
    }

    @Test("A pause holds a chosen speed still")
    func pauseHolds() throws {
        let stream = [award("a", best56, on: fed)]
        let paused = try replay(stream, to: at(20), [(-1, .normal)], pauses: [.init(start: at(5), end: at(15))])
        #expect(abs(try #require(paused.totals[.chest]).decayed - (try chest(10, [(-1, .normal)]).decayed)) < 1e-6)
    }

    @Test("Looking every day and looking once agree")
    func cadenceDoesNotMatter() throws {
        let stream = [award("a", best56, on: fed), award("b", 50, on: at(20)), award("c", 50, on: at(41.3))]
        var accumulator = Projection.Accumulator(versions: ScoringVersion.registry)
        accumulator.decaySpeeds = [.init(startsAt: at(12), speed: .normal), .init(startsAt: at(30), speed: .hard)]
        for entry in stream { try accumulator.append(entry) }
        let once = try accumulator.totals(evaluateDecayThrough: at(60))[.chest]?.total
        #expect(once == (try accumulator.snapshot(evaluateDecayThrough: at(60)).totals[.chest]?.total))
        var last = Double.infinity
        for step in stride(from: 42.0, through: 60, by: 0.25) {
            let now = try #require(try accumulator.totals(evaluateDecayThrough: at(step))[.chest]?.total)
            #expect(now <= last + 1e-6)
            last = now
        }
    }

    @Test("The day a level is due to drop is the day it drops")
    func nextDropIsRight() throws {
        for (speed, days) in [(SkillDecay.Speed.easy, 3.0), (.normal, 3), (.normal, 20), (.hard, 33.3)] {
            let state = try replay([award("a", best56 + 5_000, on: fed)], to: at(days), [(-1, speed)])
            let drops = try #require(state.dropDates[.chest])
            let drop = try #require(drops.first)
            let level = try #require(state.totals[.chest]).level
            func levelAt(_ date: Date) throws -> Int {
                try #require(try replay([award("a", best56 + 5_000, on: fed)], to: date, [(-1, speed)]).totals[.chest]).level
            }
            #expect(try levelAt(drop.addingTimeInterval(-60)) == level)
            #expect(try levelAt(drop.addingTimeInterval(60)) == level - 1)
            // And so is every one after it, down to the lowest it can fall.
            #expect(drops.count == level - (speed == .hard ? 41 : 44))
            for (lost, date) in drops.enumerated() {
                #expect(try levelAt(date.addingTimeInterval(-60)) == level - lost)
                #expect(try levelAt(date.addingTimeInterval(60)) == level - lost - 1)
            }
        }
    }

    @Test("A skill as low as it can fall has no drop to come")
    func noDropAtTheFloor() throws {
        let state = try replay([award("a", best56, on: fed)], to: at(2_000), [(-1, .normal)])
        #expect(state.totals[.chest]?.level == 44)
        #expect(state.dropDates[.chest] == [])
    }
}
