import Foundation
import Testing
@testable import IronroadCore

@Suite("The sum behind an activity's XP")
struct ActivityXPBasisTests {

    @Test func aFastRideIsWorkedBackToTheLevelsHeldBeforeIt() throws {
        let basis = try #require(try ActivityAwardSample.fastRide.basis())
        #expect(basis.scoringVersion == 7)
        #expect(basis.minuteXP == 210)
        #expect(isClose(basis.referenceSpeedMetresPerSecond.map { $0 * 3.6 }, 25))
        #expect(basis.referenceWatts == nil)
        #expect(isClose(basis.creditedMinutes, 36.75672))
        #expect(isClose(basis.measuredPaceFactor, 2.450448))
        #expect(basis.paceFactor == 1.5)
        #expect(basis.estimateShare == nil)
        #expect(isClose(basis.baseXP, 11_578.3668))
        #expect(basis.weekendMultiplier == 1)
        #expect(basis.energyMultiplier == 1)

        #expect(basis.skills.map(\.skill) == ["endurance", "quads", "glutes"])
        #expect(basis.skills.map(\.levelBefore) == [21, 42, 48])
        let expected: [(share: Double, base: Double, multiplier: Double, earned: Double, memory: Double)] = [
            (1, 11_578.3668, 1.404958678, 16_267.126909, 277),
            (0.33, 3_820.861044, 2.619834711, 10_010.024388, 0),
            (0.33, 3_820.861044, 3.115702479, 11_904.666228, 0)
        ]
        for (skill, figures) in zip(basis.skills, expected) {
            #expect(isClose(skill.share, figures.share), "\(skill.skill)")
            #expect(isClose(skill.baseXP, figures.base), "\(skill.skill)")
            #expect(isClose(skill.levelMultiplier, figures.multiplier), "\(skill.skill)")
            #expect(isClose(skill.earnedXP, figures.earned), "\(skill.skill)")
            #expect(isClose(skill.muscleMemoryXP, figures.memory), "\(skill.skill)")
        }
    }

    @Test func aRideAtTheReferenceSpeedIsPaidItsOwnMinutes() throws {
        let basis = try #require(try ActivityAwardSample.referenceRide.basis())
        #expect(isClose(basis.creditedMinutes, 15))
        #expect(isClose(basis.measuredPaceFactor, 1))
        #expect(isClose(basis.paceFactor, 1))
        #expect(isClose(basis.baseXP, 3_150))
    }

    @Test func aSlowRideKeepsTheRulesLowestFactor() throws {
        let crawl = ActivityAwardSample(activity: .cycling, active: 900, metres: 1_000, levels: [.endurance: 5])
        let basis = try #require(try crawl.basis())
        #expect(isClose(basis.measuredPaceFactor, 0.16))
        #expect(basis.paceFactor == 0.4)
    }

    /// Power pays by the square of the factor, so that is what multiplies the
    /// minutes: 187 W against 150 W is × 1.158, not the × 1.076 it squares.
    @Test func powerIsMeasuredAgainstItsOwnReference() throws {
        let ride = ActivityAwardSample(
            activity: .cycling, active: 900, watts: 187, levels: [.endurance: 30, .quads: 12, .glutes: 9])
        let basis = try #require(try ride.basis())
        #expect(basis.minuteXP == 140)
        #expect(basis.referenceWatts == 150)
        #expect(basis.referenceSpeedMetresPerSecond == nil)
        #expect(basis.creditedMinutes == 15)
        #expect(isClose(basis.measuredPaceFactor, 1.158333, within: 1e-5))
        #expect(isClose(basis.paceFactor, 1.158333, within: 1e-5))
        #expect(isClose(basis.baseXP, 2_432.50006, within: 1e-4))
        #expect(basis.skills.map(\.levelBefore) == [30, 12, 9])
    }

    @Test func aTimeOnlyWalkIsPaidHalfOfItsMinutes() throws {
        let walk = ActivityAwardSample(activity: .walking, active: 2_000, levels: [.endurance: 3, .calves: 7])
        let basis = try #require(try walk.basis())
        #expect(basis.minuteXP == 70)
        #expect(isClose(basis.creditedMinutes, 33.333333))
        #expect(basis.estimateShare == 0.5)
        #expect(isClose(basis.baseXP, 1_166.666667))
        #expect(basis.paceFactor == nil)
        #expect(basis.measuredPaceFactor == nil)
        #expect(basis.referenceSpeedMetresPerSecond == nil)
        #expect(basis.referenceWatts == nil)
        #expect(basis.skills.map(\.levelBefore) == [3, 1, 1, 7])
    }

    /// The minutes in each zone never left the phone, so there are none to show.
    @Test func aHeartRateAwardCarriesItsBaseAndNoPace() throws {
        let tennis = ActivityAwardSample(activity: .tennis, active: 1_800, heartRateBaseXP: 2_000, levels: [.conditioning: 60])
        let basis = try #require(try tennis.basis())
        #expect(basis.baseXP == 2_000)
        #expect(basis.minuteXP == nil)
        #expect(basis.creditedMinutes == nil)
        #expect(basis.paceFactor == nil)
        #expect(basis.estimateShare == nil)
        #expect(basis.skills.map(\.skill) == ["conditioning"])
        #expect(basis.skills.map(\.levelBefore) == [60])
    }

    /// A stretch after 45 minutes that same day is part full and part half
    /// rate, which its own record cannot say: the stored base stands.
    @Test func aFlexibilityAwardCarriesItsStoredBaseWhateverCameEarlierThatDay() throws {
        let yoga = ActivityAwardSample(activity: .yoga, active: 1_800, levels: [.flexibility: 25])
        let basis = try #require(try yoga.basis(flexibilityMinutesEarlierToday: 45))
        #expect(isClose(basis.baseXP, 1_530))
        #expect(basis.minuteXP == nil)
        #expect(basis.creditedMinutes == nil)
        #expect(basis.skills.map(\.levelBefore) == [25])

        let pilates = ActivityAwardSample(activity: .pilates, active: 1_800, levels: [.core: 40, .flexibility: 10])
        let split = try #require(try pilates.basis())
        #expect(isClose(split.baseXP, 2_040))
        #expect(split.skills.map(\.skill) == ["core", "flexibility"])
        #expect(split.skills.map(\.share) == [0.5, 0.5])
        #expect(split.skills.map(\.levelBefore) == [40, 10])
    }

    @Test func aBonusWeekendAndEnergyAreTakenOutBeforeTheLevelIsRead() throws {
        var ride = ActivityAwardSample.fastRide
        ride.weekend = 1.5
        ride.energy = 0.75
        let basis = try #require(try ride.basis())
        #expect(basis.weekendMultiplier == 1.5)
        #expect(basis.energyMultiplier == 0.75)
        #expect(isClose(basis.baseXP, 11_578.3668))
        #expect(basis.skills.map(\.levelBefore) == [21, 42, 48])
    }

    @Test func aComebackIsTakenOutBeforeTheLevelIsReadToo() throws {
        for (weekend, energy) in [(1.0, 1.0), (1.5, 0.75)] {
            var ride = ActivityAwardSample.fastRide
            ride.weekend = weekend
            ride.comeback = 2
            ride.energy = energy
            let basis = try #require(try ride.basis())
            #expect(basis.weekendMultiplier == weekend)
            #expect(basis.comebackMultiplier == 2)
            #expect(basis.energyMultiplier == energy)
            #expect(isClose(basis.baseXP, 11_578.3668))
            #expect(basis.skills.map(\.levelBefore) == [21, 42, 48])
            #expect(isClose(basis.skills.first?.earnedXP, 32_534.253818 * weekend * energy, within: 1e-5))
        }
    }

    @Test(arguments: [(1, nil, 1), (1, 2, 1), (1.5, 2, 0.75)] as [(Double, Double?, Double)])
    func everyLevelIsReadBackExactly(weekend: Double, comeback: Double?, energy: Double) throws {
        for level in LevelCurve.minimumLevel...LevelCurve.maximumLevel {
            var ride = ActivityAwardSample.referenceRide
            ride.levels = [.endurance: level, .quads: level, .glutes: level]
            ride.weekend = weekend
            ride.comeback = comeback
            ride.energy = energy
            #expect(try ride.basis()?.skills.map(\.levelBefore) == [level, level, level], "level \(level)")
        }
    }

    /// Twice what level 66 pays is exactly what level 99 pays, so a sum that
    /// was never told of the comeback would still come out, and name a level
    /// the player never held.
    @Test func doubledXPFromLevel66IsNotReadAs99() throws {
        var ride = ActivityAwardSample.referenceRide
        ride.levels = [.endurance: 66, .quads: 66, .glutes: 66]
        ride.comeback = 2
        #expect(try ride.basis()?.skills.map(\.levelBefore) == [66, 66, 66])

        let score = try ride.score()
        let untold = ActivityXPBasisPayload.workingOut(
            record: ride.record, method: score.method, rules: .v7, grading: .v7, baseXP: score.skillShares,
            earned: ride.earned(from: score.skillShares), muscleMemory: [:], weekendMultiplier: 1, energyMultiplier: 1)
        #expect(untold?.skills.map(\.levelBefore) == [99, 99, 99])
    }

    @Test func aSumWithNoComebackIsSentExactlyAsItWasBefore() throws {
        func sent(_ ride: ActivityAwardSample) throws -> [String: Any] {
            let basis = try #require(try ride.basis())
            #expect(try APIJSONCoding.decode(ActivityXPBasisPayload.self, from: APIJSONCoding.encode(basis)).comebackMultiplier == ride.comeback)
            return try #require(try JSONSerialization.jsonObject(with: APIJSONCoding.encode(basis)) as? [String: Any])
        }
        var ride = ActivityAwardSample.fastRide
        let keys: Set = ["scoringVersion", "minuteXP", "referenceSpeedMetresPerSecond", "creditedMinutes", "measuredPaceFactor",
                         "paceFactor", "baseXP", "weekendMultiplier", "energyMultiplier", "skills"]
        #expect(Set(try sent(ride).keys) == keys)
        ride.comeback = 2
        let doubled = try sent(ride)
        #expect(Set(doubled.keys) == keys.union(["comebackMultiplier"]))
        #expect(doubled["comebackMultiplier"] as? Double == 2)
    }

    // MARK: - No sum rather than a wrong one

    /// The builder's result with one stored figure moved off what the rules give.
    private func altered(
        _ sample: ActivityAwardSample = .fastRide, method: ActivityScoreMethod? = nil, grading: ScoringVersion = .v7,
        base changeBase: (inout [Skill: Double]) -> Void = { _ in },
        earned changeEarned: (inout [Skill: Double]) -> Void = { _ in },
        memory: [Skill: Double]? = nil
    ) throws -> ActivityXPBasisPayload? {
        let score = try sample.score()
        var base = score.skillShares
        changeBase(&base)
        var earned = sample.earned(from: base)
        changeEarned(&earned)
        return ActivityXPBasisPayload.workingOut(
            record: sample.record, method: method ?? score.method, rules: .v7, grading: grading, baseXP: base,
            earned: earned, muscleMemory: memory ?? sample.muscleMemory, weekendMultiplier: 1, energyMultiplier: 1)
    }

    @Test func anEarnedFigureThatFitsNoWholeLevelHasNoSum() throws {
        #expect(try altered() != nil, "the unaltered award must have a sum, or the cases below prove nothing")
        #expect(try altered(earned: { $0[.quads]! *= 1.0001 }) == nil)
        #expect(try altered(earned: { $0[.endurance]! += 0.01 }) == nil)
    }

    @Test func aStoredBaseTheRulesDoNotReproduceHasNoSum() throws {
        #expect(try altered() != nil)
        #expect(try altered(base: { base in for skill in base.keys { base[skill]! *= 1.001 } }) == nil)
        #expect(try altered(method: .durationEstimate) == nil)
    }

    @Test func skillsThatDoNotMatchTheBaseHaveNoSum() throws {
        #expect(try altered() != nil)
        #expect(try altered(earned: { $0[.quads] = nil }) == nil)
        #expect(try altered(earned: { $0[.back] = 12 }) == nil)
        #expect(try altered(memory: [.back: 5]) == nil)
    }

    /// Before version 4 only lifting skills, Prayer and Flexibility took a
    /// level multiplier: Endurance must then have earned its base exactly.
    @Test func aSkillWithNoLevelMultiplierMustHaveEarnedItsBase() throws {
        let graded = try #require(try altered(grading: .v3, earned: { $0[.endurance] = 11_578.3668 }))
        #expect(graded.skills.map(\.levelBefore) == [nil, 42, 48])
        #expect(graded.skills.first?.levelMultiplier == 1)
        #expect(try altered(grading: .v3) == nil)
    }

    /// A hundred-millionth of an XP is inside the rounding of a stored figure,
    /// so more than one level fits it.
    @Test func anAwardTooSmallToTellOneLevelFromTheNextHasNoSum() throws {
        let speck = ActivityAwardSample(activity: .tennis, active: 60, heartRateBaseXP: 1e-8, levels: [.conditioning: 60])
        #expect(try speck.basis() == nil)
        let small = ActivityAwardSample(activity: .tennis, active: 60, heartRateBaseXP: 1, levels: [.conditioning: 60])
        #expect(try small.basis() != nil)
    }
}
