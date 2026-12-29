import Foundation
import Testing

@testable import IronroadCore

/// Which mountains a run's map makes room for, and the small things in front of it.
@Suite("Map levels and marks")
struct MapLevelsTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// A planned 6 km, with Endurance a hundred XP short of 62 and Quads far from its next level.
    private func run() -> RunBody {
        let short = Double(LevelCurve.xp(forLevel: 62)) - 100, far = Double(LevelCurve.xp(forLevel: 80)) + 1
        let totals: [XPForecastScoringContextPayload.Totals] = [
            .init(skill: Skill.endurance.rawValue, earned: short, granted: 0, decayed: 0, muscleMemory: 0),
            .init(skill: Skill.quads.rawValue, earned: far, granted: 0, decayed: 0, muscleMemory: 0),
        ]
        let figures = TrainPlayerFigures(schemaVersion: 1, scoringVersion: ScoringVersion.v9.id, instant: start, bodyMassKilograms: nil, energyMultiplier: 1,
                                         trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: totals)
        var body = RunBody(runID: UUID(), activity: .running, isIndoor: false, plannedMetres: 6_000, startedAt: start, distanceSource: .gps, figures: figures)
        body.race = RaceState(activity: .running, plannedMetres: 6_000, ghost: nil, levels: [.endurance: 61, .quads: 80])
        return body
    }

    @Test func aLevelAheadHasItsMountainFromTheStart() throws {
        let levels = MapLevels.read(run(), from: 0, to: 6_000, at: start)
        let endurance = try #require(levels.mountains.first { $0.skill == .endurance })
        #expect(endurance.from == 61)
        #expect(endurance.atMetres >= 0 && endurance.atMetres < 3_000)
        #expect(!endurance.isReached(at: try #require(levels.now[.endurance])))
        #expect(!levels.mountains.contains { $0.skill == .quads })
    }

    @Test func onlyLevelsGainedAreLeftAtTheEnd() throws {
        var body = run()
        body.reach(1_000, at: start.addingTimeInterval(330))
        body.reachRace(at: start.addingTimeInterval(330), ahead: [LevelAhead(skill: .quads, level: 81, atMetres: 4_000)], reached: [(.endurance, 62)])
        let going = MapLevels.read(body, from: 0, to: 6_000, at: start.addingTimeInterval(330))
        #expect(going.now[.endurance] == 62)
        #expect(Set(going.mountains.map(\.skill)) == [.endurance, .quads])

        body.finishPressedAt = start.addingTimeInterval(331)
        let over = MapLevels.read(body, from: 0, to: 1_000, at: start.addingTimeInterval(331))
        #expect(over.mountains.map(\.skill) == [.endurance])
        #expect(over.mountains.first?.atMetres == 1_000)
        // On the next lap it is behind you, and is no mountain of that lap.
        body.finishPressedAt = nil
        let next = MapLevels.read(body, from: 5_000, to: 10_000, at: start.addingTimeInterval(331))
        #expect(next.mountains.first { $0.skill == .endurance }?.from != 61)
    }

    @Test func aLongRunHasNoCrowdOfDots() {
        #expect(MapMarks.dots(.running, upTo: 6_000) == [1_000, 2_000, 3_000, 4_000, 5_000])
        #expect(MapMarks.dots(.cycling, upTo: 20_000) == [5_000, 10_000, 15_000])
        #expect(MapMarks.dots(.running, upTo: 42_195).count == 8)
        #expect(MapMarks.dots(.running, upTo: 0).isEmpty)
    }

    @Test(arguments: [375.0, 402])
    func theBadgeStaysOnThePage(_ width: Double) {
        let page = PageBox(left: 0, top: 0, right: width, bottom: 318)
        // A short name on one line, and one of forty letters on two.
        for (wide, high) in [(130.0, 24.0), (width - 16, 48)] {
            for x in [0.0, 60, width / 2, width - 60, width] {
                for y in [0.0, 80, 159, 240, 318] {
                    let box = MapMarks.badge(width: wide, height: high, beside: PagePoint(x: x, y: y), reach: 9, in: page, avoiding: [])
                    #expect(box.left >= 7.9 && box.right <= width - 7.9 && box.top >= 7.9 && box.bottom <= 310.1)
                    #expect(box.isApart(from: PageBox(left: x - 9, top: y - 9, right: x + 9, bottom: y + 9)))
                }
            }
        }
        // It gives way to a mountain's name.
        let name = PageBox(left: 120, top: 140, right: 190, bottom: 170)
        let box = MapMarks.badge(width: 130, height: 24, beside: PagePoint(x: 100, y: 159), reach: 9, in: page, avoiding: [name])
        #expect(box.isApart(from: name))
    }
}
