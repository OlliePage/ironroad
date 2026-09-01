import Foundation
import Testing

@testable import FitnessXPCore

private let maxHR = 190.0

/// Heart rates that land squarely inside each band at `maxHR`, so a test
/// failure means the band logic moved rather than a boundary being grazed.
private enum BandHeartRate {
    static let belowBands = 90.0    // 47.4%
    static let band1 = 100.0        // 52.6%
    static let band2 = 120.0        // 63.2%
    static let band3 = 142.0        // 74.7%
    static let band4 = 160.0        // 84.2%
    static let band5 = 180.0        // 94.7%
}

private func segment(_ bpm: Double, minutes: Double) -> CardioXP.HeartRateSegment {
    CardioXP.HeartRateSegment(beatsPerMinute: bpm, duration: minutes * 60)
}

@Suite("MyZone bands")
struct MyZoneBandTests {

    @Test("Points per minute follow the MyZone table", arguments: [
        (49.9, 0.0), (50.0, 1.0), (59.9, 1.0),
        (60.0, 2.0), (69.9, 2.0),
        (70.0, 3.0), (79.9, 3.0),
        (80.0, 4.0), (89.9, 4.0),
        (90.0, 4.0), (100.0, 4.0), (140.0, 4.0)
    ])
    func bandBoundaries(percent: Double, expected: Double) {
        #expect(CardioXP.pointsPerMinute(atPercentOfMaximum: percent) == expected)
    }

    @Test("Bands 4 and 5 both pay 4")
    func bandsFourAndFivePayTheSame() {
        // This is the MyZone table as specified, not an oversight: past 90%
        // the points stop rising.
        #expect(
            CardioXP.pointsPerMinute(atPercentOfMaximum: 85)
                == CardioXP.pointsPerMinute(atPercentOfMaximum: 95)
        )
    }

    @Test("Below 50% earns nothing, which is what the MET-minute path is for")
    func belowFiftyPercentEarnsNothing() {
        #expect(CardioXP.pointsPerMinute(atPercentOfMaximum: 0) == 0)
        #expect(CardioXP.pointsPerMinute(atPercentOfMaximum: 49) == 0)
    }

    @Test("MEP total sums time in band")
    func mepTotalSumsSegments() throws {
        let total = try CardioXP.mepTotal(
            segments: [
                segment(BandHeartRate.band1, minutes: 10),  // 1 × 10 = 10
                segment(BandHeartRate.band3, minutes: 10),  // 3 × 10 = 30
                segment(BandHeartRate.band5, minutes: 5)    // 4 ×  5 = 20
            ],
            maximumHeartRate: maxHR
        )
        #expect(total == 60)
    }

    @Test("A zero-length session scores zero rather than throwing")
    func emptySession() throws {
        #expect(try CardioXP.mepTotal(segments: [], maximumHeartRate: maxHR) == 0)
    }

    @Test("A nonsense maximum heart rate is rejected")
    func invalidMaximum() {
        #expect(throws: CardioXP.Error.invalidHeartRate) {
            try CardioXP.mepTotal(segments: [], maximumHeartRate: 0)
        }
    }
}

@Suite("Cardio session XP")
struct CardioSessionXPTests {

    // The spec's worked example, an 80 kg person. These four rows are the
    // calibration: they fix the relationship between the two paths, and
    // between cardio and lifting.
    private static let bodyMass = 80.0

    @Test("Row 1 — 30 min gentle amble, 100 kcal, below 50% max HR")
    func gentleAmble() throws {
        let mep = try CardioXP.mepTotal(
            segments: [segment(BandHeartRate.belowBands, minutes: 30)],
            maximumHeartRate: maxHR
        )
        #expect(mep == 0)

        let award = try CardioXP.sessionXP(
            mepTotal: mep,
            activeEnergyKilocalories: 100,
            bodyMassKilograms: Self.bodyMass
        )

        #expect(award.mepPathXP == 0)
        #expect(award.metMinutePathXP == 600)
        #expect(award.xp == 600)
        #expect(award.path == .metMinutes)
        // The whole point of the second path: a gentle walk must not be worth
        // nothing.
        #expect(award.xp > 0)
    }

    @Test("Row 2 — 60 min flat walk, 280 kcal, HR around 51%")
    func flatWalk() throws {
        let mep = try CardioXP.mepTotal(
            segments: [segment(BandHeartRate.band1, minutes: 60)],
            maximumHeartRate: maxHR
        )
        #expect(mep == 60)

        let award = try CardioXP.sessionXP(
            mepTotal: mep,
            activeEnergyKilocalories: 280,
            bodyMassKilograms: Self.bodyMass
        )

        #expect(award.mepPathXP == 3_600)
        #expect(award.metMinutePathXP == 1_680)
        #expect(award.xp == 3_600)
        #expect(award.path == .myZoneEffortPoints)
    }

    @Test("Row 3 — hard 45 min intervals, 600 kcal")
    func hardIntervals() throws {
        let mep = try CardioXP.mepTotal(
            segments: [
                segment(BandHeartRate.band4, minutes: 35),  // 4 × 35 = 140
                segment(BandHeartRate.band2, minutes: 5),   // 2 ×  5 =  10
                segment(BandHeartRate.band1, minutes: 5)    // 1 ×  5 =   5
            ],
            maximumHeartRate: maxHR
        )
        #expect(mep == 155)

        let award = try CardioXP.sessionXP(
            mepTotal: mep,
            activeEnergyKilocalories: 600,
            bodyMassKilograms: Self.bodyMass
        )

        #expect(award.mepPathXP == 9_300)
        #expect(award.metMinutePathXP == 3_600)
        #expect(award.xp == 9_300)
        // The spec's stated target for a hard 45-minute session.
        #expect((8_000...10_000).contains(award.xp))
    }

    @Test("Row 4 — 4 hr hike, 1,400 kcal, mostly bands 1–2")
    func longHike() throws {
        let mep = try CardioXP.mepTotal(
            segments: [
                segment(BandHeartRate.band1, minutes: 180),  // 1 × 180 = 180
                segment(BandHeartRate.band2, minutes: 60)    // 2 ×  60 = 120
            ],
            maximumHeartRate: maxHR
        )
        #expect(mep == 300)

        let award = try CardioXP.sessionXP(
            mepTotal: mep,
            activeEnergyKilocalories: 1_400,
            bodyMassKilograms: Self.bodyMass
        )

        #expect(award.mepPathXP == 18_000)
        #expect(award.metMinutePathXP == 8_400)
        #expect(award.xp == 18_000)
    }

    @Test("Intensity is the efficient route, but walking is not pointless")
    func intensityIsEfficientButWalkingCounts() throws {
        // The spec's stated ratio: per hour, the hard session pays about 3.4×
        // the walk. Enough to make intensity worth choosing, not so much that
        // low-intensity volume is a waste of time.
        let hardPerHour = 9_300.0 / 0.75
        let walkPerHour = 3_600.0 / 1.0
        #expect(abs(hardPerHour / walkPerHour - 3.4) < 0.05)
    }

    @Test("The four-hour hike out-earning the interval session is correct")
    func hikeOutEarnsIntervals() {
        // It is four hours of work against forty-five minutes. Being paid more
        // in total for it is the intended behaviour, not a leak.
        #expect(18_000 > 9_300)
    }

    @Test("A heavier person earns less on the MET-minute path for the same kcal")
    func metPathScalesWithBodyMass() throws {
        // MET-minutes are kcal per kg, so this is the formula working: the
        // same energy cost represents less relative effort for a larger body.
        let light = try CardioXP.sessionXP(
            mepTotal: 0, activeEnergyKilocalories: 500, bodyMassKilograms: 60
        )
        let heavy = try CardioXP.sessionXP(
            mepTotal: 0, activeEnergyKilocalories: 500, bodyMassKilograms: 100
        )
        #expect(light.xp > heavy.xp)
    }

    @Test("Invalid inputs are rejected rather than scored")
    func invalidInputs() {
        #expect(throws: CardioXP.Error.invalidBodyMass) {
            try CardioXP.sessionXP(
                mepTotal: 10, activeEnergyKilocalories: 100, bodyMassKilograms: 0
            )
        }
        #expect(throws: CardioXP.Error.invalidEnergy) {
            try CardioXP.sessionXP(
                mepTotal: 10, activeEnergyKilocalories: -1, bodyMassKilograms: 80
            )
        }
    }
}

@Suite("Hill ascent bonus")
struct AscentBonusTests {

    @Test("100 m of ascent routes 2% to quads and 2% to calves")
    func perHundredMetres() throws {
        let bonus = try CardioXP.ascentBonus(sessionXP: 10_000, ascentMetres: 100)
        #expect(bonus[.quads] == 200)
        #expect(bonus[.calves] == 200)
    }

    @Test("The bonus is added, not taken out of endurance")
    func bonusIsAdditive() throws {
        // Returned separately from the session award precisely so it cannot be
        // subtracted by accident.
        let bonus = try CardioXP.ascentBonus(sessionXP: 10_000, ascentMetres: 400)
        let total = bonus.values.reduce(0, +)
        #expect(total == 1_600)
        #expect(total < 10_000)
    }

    @Test("The combined share caps at 30%")
    func cappedAtThirtyPercent() throws {
        // 750 m is where 2% + 2% per 100 m reaches the cap. Well past it, the
        // total must not keep climbing.
        let atCap = try CardioXP.ascentBonus(sessionXP: 10_000, ascentMetres: 750)
        let farPast = try CardioXP.ascentBonus(sessionXP: 10_000, ascentMetres: 5_000)

        #expect(atCap.values.reduce(0, +) == 3_000)
        #expect(farPast.values.reduce(0, +) == 3_000)
        // Still split evenly at the cap.
        #expect(farPast[.quads] == farPast[.calves])
    }

    @Test("Flat ground earns no leg bonus")
    func flatGround() throws {
        #expect(try CardioXP.ascentBonus(sessionXP: 10_000, ascentMetres: 0).isEmpty)
    }

    @Test("Only quads and calves are fed")
    func onlyLegSkills() throws {
        let bonus = try CardioXP.ascentBonus(sessionXP: 10_000, ascentMetres: 300)
        #expect(Set(bonus.keys) == [.quads, .calves])
    }

    @Test("Negative ascent is rejected")
    func negativeAscent() {
        #expect(throws: CardioXP.Error.invalidAscent) {
            try CardioXP.ascentBonus(sessionXP: 10_000, ascentMetres: -100)
        }
    }
}

@Suite("Flexibility and prayer")
struct FlexibilityAndPrayerTests {

    @Test("Flexibility pays 25 XP a minute")
    func flexibilityBaseRate() throws {
        #expect(try CardioXP.flexibilityXP(minutes: 30) == 750)
    }

    @Test("Sessions over 45 minutes get 1.5×")
    func longSessionMultiplier() throws {
        // Boundary: the multiplier applies *over* 45 minutes, not at it.
        #expect(try CardioXP.flexibilityXP(minutes: 45) == 1_125)
        #expect(try CardioXP.flexibilityXP(minutes: 46) == 46 * 25 * 1.5)
    }

    @Test("An hour of yoga lands near an hour's walk")
    func yogaComparableToWalk() throws {
        // The spec's stated calibration. An hour's flat walk is 3,600.
        let hourOfYoga = try CardioXP.flexibilityXP(minutes: 60)
        #expect(hourOfYoga == 2_250)
        #expect((0.5...1.2).contains(hourOfYoga / 3_600))
    }

    @Test("Prayer pays 60 XP a mindful minute")
    func prayerBaseRate() throws {
        #expect(try CardioXP.prayerXP(mindfulMinutes: 10) == 600)
    }

    @Test("Prayer caps at 60 minutes a day")
    func prayerDailyCap() throws {
        // Without the cap, a timer left running becomes the dominant XP source.
        #expect(try CardioXP.prayerXP(mindfulMinutes: 60) == 3_600)
        #expect(try CardioXP.prayerXP(mindfulMinutes: 600) == 3_600)
        #expect(try CardioXP.prayerXP(mindfulMinutes: 1_440) == 3_600)
    }

    @Test("Ten minutes of prayer a day for a year reaches level 57, not 66")
    func prayerAnnualCalibration() throws {
        // The spec says: "Ten minutes daily is about 220k XP a year — level 66
        // or so". The XP figure is right and is asserted here; the level is
        // not, and this test pins the real number so the claim cannot be
        // quietly relied on elsewhere.
        //
        // Reported rather than corrected: adjusting the 60 XP/min constant to
        // make the sentence true is a calibration decision, not a bug fix.
        let annual = try CardioXP.prayerXP(mindfulMinutes: 10) * 365
        #expect(annual == 219_000)

        let level = LevelCurve.level(forXP: Int(annual))
        #expect(level == 57)
        #expect(level != 66, "The spec's parenthetical is wrong; the formula is not")

        // What it would actually take to reach 66 in a year at 60 XP/min.
        let neededMinutesPerDay = Double(LevelCurve.xp(forLevel: 66)) / 365 / 60
        #expect(abs(neededMinutesPerDay - 22.7) < 0.1)
    }

    @Test("Zero minutes earns zero")
    func zeroMinutes() throws {
        #expect(try CardioXP.flexibilityXP(minutes: 0) == 0)
        #expect(try CardioXP.prayerXP(mindfulMinutes: 0) == 0)
    }

    @Test("Negative durations are rejected")
    func negativeDurations() {
        #expect(throws: CardioXP.Error.invalidDuration) {
            try CardioXP.flexibilityXP(minutes: -1)
        }
        #expect(throws: CardioXP.Error.invalidDuration) {
            try CardioXP.prayerXP(mindfulMinutes: -1)
        }
    }
}

@Suite("Maximum heart rate")
struct MaximumHeartRateTests {

    @Test("An observed maximum beats the age formula")
    func observedWins() throws {
        // 220 − age is a population average wide enough to put an individual a
        // whole band out, which would misprice every minute of every session.
        let max = try CardioXP.maximumHeartRate(observedInTrailingYear: 191, ageInYears: 35)
        #expect(max == 191)
    }

    @Test("The age formula is the fallback")
    func ageFallback() throws {
        let max = try CardioXP.maximumHeartRate(observedInTrailingYear: nil, ageInYears: 35)
        #expect(max == 185)
    }

    @Test("With neither, it throws rather than guessing")
    func noDataThrows() {
        #expect(throws: CardioXP.Error.invalidHeartRate) {
            try CardioXP.maximumHeartRate(observedInTrailingYear: nil, ageInYears: nil)
        }
    }
}

@Suite("Endurance and conditioning")
struct ClassificationTests {

    @Test("Below zone 3 is endurance, at or above is conditioning")
    func medianSplit() throws {
        #expect(try CardioXP.classify(medianPercentOfMaximum: 65) == .endurance)
        #expect(try CardioXP.classify(medianPercentOfMaximum: 69.9) == .endurance)
        #expect(try CardioXP.classify(medianPercentOfMaximum: 70) == .conditioning)
        #expect(try CardioXP.classify(medianPercentOfMaximum: 85) == .conditioning)
    }

    @Test("Walks and hikes are endurance whatever the heart rate does")
    func walksAreAlwaysEndurance() throws {
        #expect(
            try CardioXP.classify(medianPercentOfMaximum: 95, activityKind: .walkOrHike)
                == .endurance
        )
    }

    @Test("A median misclassifies intervals — the known weakness, pinned")
    func medianMisclassifiesIntervals() throws {
        // Forty minutes alternating zone 5 with walking recovery: the median
        // sits in zone 2, so the hardest conditioning session of the week
        // scores as endurance.
        //
        // Asserted as current behaviour, not as desired behaviour. Replacing
        // the median with time-above-zone-3 is an open decision.
        let median = 62.0
        #expect(try CardioXP.classify(medianPercentOfMaximum: median) == .endurance)
    }
}
