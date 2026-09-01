import Testing

@testable import FitnessXPCore

@Suite("Level curve")
struct LevelCurveTests {

    /// Every row of the table in the spec. These are load-bearing: the whole
    /// game's pacing is calibrated against them, and a floating-point slip in
    /// the summation would shift them silently.
    static let specTable: [(level: Int, xp: Int)] = [
        (10, 1_154),
        (20, 4_470),
        (30, 13_363),
        (40, 37_224),
        (50, 101_333),
        (60, 273_742),
        (70, 737_627),
        (80, 1_986_068),
        (92, 6_517_253),
        (99, 13_034_431)
    ]

    @Test("Matches the spec's cumulative XP table exactly", arguments: specTable)
    func matchesSpecTable(row: (level: Int, xp: Int)) {
        #expect(LevelCurve.xp(forLevel: row.level) == row.xp)
    }

    @Test("Level 92 is the halfway point to 99")
    func ninetyTwoIsHalfway() {
        // The property the spec singles out as worth preserving.
        let ninetyTwo = LevelCurve.xp(forLevel: 92)
        let ninetyNine = LevelCurve.xp(forLevel: 99)
        let ratio = Double(ninetyTwo) / Double(ninetyNine)

        #expect(abs(ratio - 0.5) < 0.0005, "92 sits at \(ratio) of the way to 99")
    }

    @Test("Level 1 costs nothing")
    func levelOneIsFree() {
        #expect(LevelCurve.xp(forLevel: 1) == 0)
        #expect(LevelCurve.level(forXP: 0) == 1)
    }

    @Test("The curve rises strictly")
    func strictlyIncreasing() {
        for level in 2...99 {
            #expect(
                LevelCurve.xp(forLevel: level) > LevelCurve.xp(forLevel: level - 1),
                "level \(level) is not above \(level - 1)"
            )
        }
    }

    @Test("Each level's cost exceeds the last")
    func costsAccelerate() {
        // An exponential curve that flattened anywhere would break the pacing
        // the whole design rests on.
        for level in 3...99 {
            let thisStep = LevelCurve.xp(forLevel: level) - LevelCurve.xp(forLevel: level - 1)
            let lastStep = LevelCurve.xp(forLevel: level - 1) - LevelCurve.xp(forLevel: level - 2)
            #expect(thisStep > lastStep, "cost stopped rising at level \(level)")
        }
    }

    @Test("level(forXP:) inverts xp(forLevel:) at every threshold")
    func roundTrips() {
        for level in 1...99 {
            let threshold = LevelCurve.xp(forLevel: level)
            #expect(LevelCurve.level(forXP: threshold) == level, "at level \(level)")
        }
    }

    @Test("One XP short of a threshold is still the level below")
    func boundaryBelow() {
        for level in 2...99 {
            let threshold = LevelCurve.xp(forLevel: level)
            #expect(
                LevelCurve.level(forXP: threshold - 1) == level - 1,
                "\(threshold - 1) should still be level \(level - 1)"
            )
        }
    }

    @Test("Levels cap at 99 however much XP accumulates")
    func capsAt99() {
        #expect(LevelCurve.level(forXP: 13_034_431) == 99)
        #expect(LevelCurve.level(forXP: 50_000_000) == 99)
        #expect(LevelCurve.xp(forLevel: 150) == LevelCurve.xp(forLevel: 99))
    }

    @Test("Negative and zero XP are handled")
    func degenerateInput() {
        #expect(LevelCurve.level(forXP: -1) == 1)
        #expect(LevelCurve.xp(forLevel: 0) == 0)
        #expect(LevelCurve.xp(forLevel: -5) == 0)
    }

    @Test("XP to next level is nil only at 99")
    func xpToNext() {
        #expect(LevelCurve.xpToNextLevel(fromXP: 0) == LevelCurve.xp(forLevel: 2))
        #expect(LevelCurve.xpToNextLevel(fromXP: 13_034_431) == nil)

        let midFifty = LevelCurve.xp(forLevel: 50) + 100
        let expected = LevelCurve.xp(forLevel: 51) - midFifty
        #expect(LevelCurve.xpToNextLevel(fromXP: midFifty) == expected)
    }

    @Test("Progress stays within bounds and is monotonic")
    func progressBounds() {
        // This drives the tile's progress ring, so out-of-range would render
        // as a visibly broken arc.
        #expect(LevelCurve.progressThroughLevel(fromXP: LevelCurve.xp(forLevel: 40)) == 0.0)
        #expect(LevelCurve.progressThroughLevel(fromXP: 13_034_431) == 1.0)

        // Stops one step short of the ceiling: landing exactly on level 31's
        // threshold correctly resets progress to 0 for the new level, which
        // is not a monotonicity violation.
        let floorXP = LevelCurve.xp(forLevel: 30)
        let ceilingXP = LevelCurve.xp(forLevel: 31)
        var previous = -1.0
        for step in 0...9 {
            let xp = floorXP + (ceilingXP - floorXP) * step / 10
            let progress = LevelCurve.progressThroughLevel(fromXP: xp)
            #expect(progress >= 0 && progress < 1)
            #expect(progress >= previous, "progress went backwards within a level")
            previous = progress
        }

        // The reset itself is the intended behaviour.
        #expect(LevelCurve.progressThroughLevel(fromXP: ceilingXP) == 0.0)
        #expect(LevelCurve.level(forXP: ceilingXP) == 31)
    }

    @Test("Levels gained reports every level crossed, not just the last")
    func levelsGained() {
        // A big session at low level can cross several at once, and the
        // level-up card names all of them.
        #expect(LevelCurve.levelsGained(from: 0, adding: 0) == nil)
        #expect(LevelCurve.levelsGained(from: 0, adding: 10) == nil, "not enough for level 2")
        #expect(LevelCurve.levelsGained(from: 0, adding: 1_154) == 2...10)

        let atFifty = LevelCurve.xp(forLevel: 50)
        #expect(LevelCurve.levelsGained(from: atFifty, adding: 1) == nil)
    }

    @Test("Crossing into 99 does not overshoot")
    func gainingIntoCap() {
        let atNinetyEight = LevelCurve.xp(forLevel: 98)
        let gained = LevelCurve.levelsGained(from: atNinetyEight, adding: 100_000_000)
        #expect(gained == 99...99)
    }
}
