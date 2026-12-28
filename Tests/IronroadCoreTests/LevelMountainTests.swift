import Foundation
import Testing
@testable import IronroadCore

@Suite("The red mountains of a run")
struct LevelMountainTests {
    private static func passed(_ skill: Skill, _ levels: ClosedRange<Int>, from metres: Double) -> [LevelPassed] {
        levels.map { LevelPassed(skill: skill, level: $0, atMetres: metres + Double($0 - levels.lowerBound) * 100) }
    }

    @Test func oneMountainASkill() throws {
        #expect(LevelMountain.all(start: [.calves: 47], passed: []).isEmpty)
        #expect(LevelMountain.all(start: [.calves: 47], passed: Self.passed(.calves, 48...50, from: 800)).count == 1)

        var first = Self.passed(.endurance, 2...11, from: 900)
        first += Self.passed(.calves, 2...6, from: 700)
        first += Self.passed(.quads, 2...5, from: 2_000)
        first += Self.passed(.conditioning, 2...4, from: 1_500)
        first += Self.passed(.hamstrings, 2...4, from: 3_000)
        let start: [Skill: Int] = [.endurance: 1, .calves: 1, .quads: 1, .conditioning: 1, .hamstrings: 1]
        let mountains = LevelMountain.all(start: start, passed: first)
        #expect(mountains.map(\.skill) == [.endurance, .calves, .quads, .conditioning, .hamstrings])
        #expect(mountains.map(\.atMetres) == [900, 700, 2_000, 1_500, 3_000])
        #expect(zip(mountains, mountains.dropFirst()).allSatisfy { $0.tall >= $1.tall })
        #expect(mountains[0].levels(at: 11) == "1 to 11")
    }

    /// 76 units for one level, and never above 150.
    @Test func moreLevelsAreNeverLower() {
        let tall = (1...40).map { LevelMountain.all(start: [.quads: 1], passed: [LevelPassed(skill: .quads, level: 1 + $0, atMetres: 0)])[0].tall }
        #expect(tall[0] == 76)
        #expect(tall.last == 150)
        #expect(zip(tall, tall.dropFirst()).allSatisfy { $0 <= $1 })
    }

    /// It names the next level while it waits, then what was gained.
    @Test func theRangeCountsUp() throws {
        let ahead = [LevelAhead(skill: .calves, level: 48, atMetres: 900), LevelAhead(skill: .calves, level: 49, atMetres: 2_100)]
        let mountain = try #require(LevelMountain.all(start: [.calves: 47], passed: [], ahead: ahead).first)
        #expect([47, 48, 49].map { mountain.isReached(at: $0) } == [false, true, true])
        #expect([47, 48, 49].map { mountain.levels(at: $0) } == ["48", "48", "47 to 49"])
        #expect(mountain.atMetres == 900)
    }

    /// Two levels at once are told only by the second. They are still two.
    @Test func aJumpCountsBothLevels() throws {
        let mountain = try #require(LevelMountain.all(start: [.quads: 52], passed: [LevelPassed(skill: .quads, level: 54, atMetres: 400)]).first)
        #expect(mountain.gained == 2)
        #expect(mountain.levels(at: 54) == "52 to 54")
    }

    @Test func aSmallRockIsNotHiddenByItsName() throws {
        let passed = Self.passed(.calves, 48...48, from: 2_500) + Self.passed(.endurance, 21...26, from: 5_000)
        let mountains = LevelMountain.all(start: [.calves: 47, .endurance: 20], passed: passed)
        let map = InkedMapLayout.make(course: .paintedRoad(lapMetres: 6_000, repeats: false), height: 791, peaks: mountains.map(\.peak), seed: 1)
        #expect(MapRules.breaches(map) == [])
        let small = try #require(map.country.peaks.first { $0.id == Skill.calves.rawValue })
        let great = try #require(map.country.peaks.first { $0.id == Skill.endurance.rawValue })
        #expect(small.name.top >= small.rock.box.bottom)
        #expect(great.name.bottom <= great.rock.box.bottom)
    }
}
