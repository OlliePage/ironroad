import Foundation
import Testing

@testable import IronroadCore

private let maxHR = 190.0
private let reference = CardioXP.HeartRateReference(maximumHeartRate: maxHR)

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

    @Test("Points per minute follow the MyZone table under the shipped constants", arguments: [
        (49.9, 0.0), (50.0, 1.0), (59.9, 1.0),
        (60.0, 2.0), (69.9, 2.0),
        (70.0, 3.0), (79.9, 3.0),
        (80.0, 4.0), (89.9, 4.0),
        (90.0, 4.0), (100.0, 4.0), (140.0, 4.0)
    ])
    func bandBoundaries(percent: Double, expected: Double) {
        #expect(CardioXP.pointsPerMinute(atIntensityPercent: percent) == expected)
    }

    @Test("Bands 4 and 5 both pay 4")
    func bandsFourAndFivePayTheSame() {
        // This is the MyZone table as specified, not an oversight: past 90%
        // the points stop rising.
        #expect(
            CardioXP.pointsPerMinute(atIntensityPercent: 85)
                == CardioXP.pointsPerMinute(atIntensityPercent: 95)
        )
    }

    @Test("Below 50% earns nothing, which is what the MET-minute path is for")
    func belowFiftyPercentEarnsNothing() {
        #expect(CardioXP.pointsPerMinute(atIntensityPercent: 0) == 0)
        #expect(CardioXP.pointsPerMinute(atIntensityPercent: 49) == 0)
    }

    @Test("MEP total sums time in band")
    func mepTotalSumsSegments() throws {
        let total = try CardioXP.mepTotal(
            segments: [
                segment(BandHeartRate.band1, minutes: 10),  // 1 × 10 = 10
                segment(BandHeartRate.band3, minutes: 10),  // 3 × 10 = 30
                segment(BandHeartRate.band5, minutes: 5)    // 4 ×  5 = 20
            ],
            reference: reference
        )
        #expect(total == 60)
    }

    @Test("A zero-length session scores zero rather than throwing")
    func emptySession() throws {
        #expect(try CardioXP.mepTotal(segments: [], reference: reference) == 0)
    }

    @Test("A nonsense maximum heart rate is rejected")
    func invalidMaximum() {
        #expect(throws: CardioXP.Error.invalidHeartRate) {
            try CardioXP.mepTotal(segments: [], reference: .init(maximumHeartRate: 0))
        }
    }
}

@Suite("Cardio session XP")
struct CardioSessionXPTests {

    // The spec's worked example, an 80 kg person. Decision 16 retired the
    // `max` between the two paths, and decision 28 moved the rate from 60 to
    // 50 a point under v2; the rows are re-pinned under both versions so
    // neither move can drift again unnoticed.
    private static let bodyMass = 80.0

    @Test("With any heart-rate segment present, kilocalories are not consulted")
    func heartRatePathWhenAnySegmentPresent() throws {
        // Thirty gentle minutes in band 1: 30 points. Two thousand
        // kilocalories at 80 kg would pay 12,000 on the MET path, and under
        // the old `max` would have won. Decision 16: it is never consulted.
        let award = try CardioXP.sessionXP(
            heartRate: [segment(BandHeartRate.band1, minutes: 30)],
            reference: reference,
            activeEnergyKilocalories: 2_000,
            bodyMassKilograms: Self.bodyMass
        )
        #expect(award.path == .myZoneEffortPoints)
        #expect(award.mepTotal == 30)
        #expect(award.xp == 1_800)
        #expect(award.metMinutes == 0)
    }

    @Test("Row 1 — a gentle amble below 50% with heart rate present earns nothing")
    func gentleAmbleWithHeartRateEarnsNothing() throws {
        // The spec's row 1 used the kilocalorie path to rescue this session.
        // Decision 16 makes the kilocalorie path a fallback for a session
        // *without* heart-rate data, so with a heart-rate record below every
        // band the session scores zero. Zero is still an award: it resets
        // the endurance grace clock ("low-intensity sessions also reset the
        // endurance grace clock in full").
        let award = try CardioXP.sessionXP(
            heartRate: [segment(BandHeartRate.belowBands, minutes: 30)],
            reference: reference,
            activeEnergyKilocalories: 100,
            bodyMassKilograms: Self.bodyMass
        )
        #expect(award.path == .myZoneEffortPoints)
        #expect(award.xp == 0)
    }

    @Test("The kilocalorie path pays only when there is no heart rate at all")
    func kilocaloriePathOnlyWithoutHeartRate() throws {
        // Row 1's figures on the fallback: 100 kcal at 80 kg is 75 MET-minutes,
        // 600 XP.
        let award = try CardioXP.sessionXP(
            heartRate: [],
            reference: reference,
            activeEnergyKilocalories: 100,
            bodyMassKilograms: Self.bodyMass
        )
        #expect(award.path == .metMinutes)
        #expect(award.metMinutes == 75)
        #expect(award.xp == 600)
        #expect(award.mepTotal == 0)
    }

    @Test("A session with neither heart rate nor kilocalories is refused, not guessed")
    func noEvidenceThrows() {
        #expect(throws: CardioXP.Error.noEvidence) {
            try CardioXP.sessionXP(
                heartRate: [],
                reference: reference,
                activeEnergyKilocalories: nil,
                bodyMassKilograms: Self.bodyMass
            )
        }
    }

    @Test("The fallback needs body mass")
    func fallbackNeedsBodyMass() {
        #expect(throws: CardioXP.Error.invalidBodyMass) {
            try CardioXP.sessionXP(
                heartRate: [],
                reference: reference,
                activeEnergyKilocalories: 300,
                bodyMassKilograms: nil
            )
        }
    }

    @Test("The rate is 60 a point under v1 and 50 under v2")
    func rateIsSixtyUnderV1AndFiftyUnderV2() throws {
        // Row 2: 60 minutes in band 1 is 60 points.
        let segments = [segment(BandHeartRate.band1, minutes: 60)]
        let v1 = try CardioXP.sessionXP(
            heartRate: segments, reference: reference,
            activeEnergyKilocalories: 280, bodyMassKilograms: Self.bodyMass,
            constants: ScoringVersion.v1.cardio
        )
        let v2 = try CardioXP.sessionXP(
            heartRate: segments, reference: reference,
            activeEnergyKilocalories: 280, bodyMassKilograms: Self.bodyMass,
            constants: ScoringVersion.v2.cardio
        )
        #expect(v1.mepTotal == 60)
        #expect(v1.xp == 3_600)
        #expect(v2.mepTotal == 60)
        #expect(v2.xp == 3_000)
    }

    @Test("Row 3 — hard 45 min intervals: 155 points, 9,300 under v1, 7,750 under v2")
    func hardIntervals() throws {
        let segments = [
            segment(BandHeartRate.band4, minutes: 35),  // 4 × 35 = 140
            segment(BandHeartRate.band2, minutes: 5),   // 2 ×  5 =  10
            segment(BandHeartRate.band1, minutes: 5)    // 1 ×  5 =   5
        ]
        let v1 = try CardioXP.sessionXP(
            heartRate: segments, reference: reference,
            activeEnergyKilocalories: 600, bodyMassKilograms: Self.bodyMass,
            constants: ScoringVersion.v1.cardio
        )
        let v2 = try CardioXP.sessionXP(
            heartRate: segments, reference: reference,
            activeEnergyKilocalories: 600, bodyMassKilograms: Self.bodyMass,
            constants: ScoringVersion.v2.cardio
        )
        #expect(v1.mepTotal == 155)
        #expect(v1.xp == 9_300)
        // The spec's "8–10k for a hard 45-minute session" was written at 60 a
        // point; decision 28's 50 lands it just under. Recorded, not hidden.
        #expect(v2.xp == 7_750)
    }

    @Test("Row 4 — 4 hr hike, mostly bands 1–2: 300 points")
    func longHike() throws {
        let segments = [
            segment(BandHeartRate.band1, minutes: 180),  // 1 × 180 = 180
            segment(BandHeartRate.band2, minutes: 60)    // 2 ×  60 = 120
        ]
        let v1 = try CardioXP.sessionXP(
            heartRate: segments, reference: reference,
            activeEnergyKilocalories: 1_400, bodyMassKilograms: Self.bodyMass,
            constants: ScoringVersion.v1.cardio
        )
        let v2 = try CardioXP.sessionXP(
            heartRate: segments, reference: reference,
            activeEnergyKilocalories: 1_400, bodyMassKilograms: Self.bodyMass,
            constants: ScoringVersion.v2.cardio
        )
        #expect(v1.mepTotal == 300)
        #expect(v1.xp == 18_000)
        #expect(v2.xp == 15_000)
        // Four hours of work against forty-five minutes: being paid more in
        // total for it is the intended behaviour, not a leak.
        #expect(v2.xp > 7_750)
    }

    @Test("Intensity is still the efficient route per hour")
    func intensityIsEfficientPerHour() {
        // The spec's stated ratio, about 3.4× per hour, survives the rate
        // change because both sessions scale together.
        let hardPerHour = 7_750.0 / 0.75
        let walkPerHour = 3_000.0 / 1.0
        #expect(abs(hardPerHour / walkPerHour - 3.44) < 0.01)
    }

    @Test("A heavier person earns less on the MET-minute path for the same kcal")
    func metPathScalesWithBodyMass() throws {
        // MET-minutes are kcal per kg, so this is the formula working: the
        // same energy cost represents less relative effort for a larger body.
        let light = try CardioXP.sessionXP(
            heartRate: [], reference: reference,
            activeEnergyKilocalories: 500, bodyMassKilograms: 60
        )
        let heavy = try CardioXP.sessionXP(
            heartRate: [], reference: reference,
            activeEnergyKilocalories: 500, bodyMassKilograms: 100
        )
        #expect(light.xp > heavy.xp)
    }

    @Test("Invalid inputs are rejected rather than scored")
    func invalidInputs() {
        #expect(throws: CardioXP.Error.invalidBodyMass) {
            try CardioXP.sessionXP(
                heartRate: [], reference: reference,
                activeEnergyKilocalories: 100, bodyMassKilograms: 0
            )
        }
        #expect(throws: CardioXP.Error.invalidEnergy) {
            try CardioXP.sessionXP(
                heartRate: [], reference: reference,
                activeEnergyKilocalories: -1, bodyMassKilograms: 80
            )
        }
        #expect(throws: CardioXP.Error.invalidHeartRate) {
            try CardioXP.sessionXP(
                heartRate: [segment(BandHeartRate.band2, minutes: 10)],
                reference: .init(maximumHeartRate: 0),
                activeEnergyKilocalories: 100, bodyMassKilograms: 80
            )
        }
    }

    @Test("Cardio is flat under v1 to v3 and takes the level multiplier from v4")
    func cardioTakesTheLevelMultiplierFromV4() {
        // Decision 28 pinned cardio flat at 50 a point so the career arcs
        // matched; decision 39 (15 September) gives endurance and
        // conditioning the multiplier every other skill takes, at 35 a
        // point, so ten hard minutes stay worth about a working set at
        // equal levels instead of a shrinking fraction of one. The rows
        // above are base XP: the server applies `P`.
        for version in [ScoringVersion.v1, ScoringVersion.v2, ScoringVersion.v3] {
            #expect(!version.skillsTakingLevelMultiplier.contains(.endurance))
            #expect(!version.skillsTakingLevelMultiplier.contains(.conditioning))
        }
        #expect(ScoringVersion.v4.skillsTakingLevelMultiplier.contains(.endurance))
        #expect(ScoringVersion.v4.skillsTakingLevelMultiplier.contains(.conditioning))
        #expect(ScoringVersion.v4.cardio.mepScale == 35)
    }
}

@Suite("The reserve scale")
struct HeartRateReserveScaleTests {
    private let reserve = CardioXP.Constants(intensityBasis: .reserve)

    @Test("The same heart rate reads lower on reserve than on percent of maximum")
    func reserveReadsLower() throws {
        // 136 against 190 is 71.6 per cent of maximum. Against a resting
        // rate of 55 the reserve is 135 and 136 has climbed 81 of it: 60.0
        // per cent. Fitness's scale is stricter than MyZone's for every
        // reading below the maximum, which is why a band table written for
        // one cannot be reused on the other.
        let against = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 55)
        let ofMaximum = try CardioXP.intensityPercent(beatsPerMinute: 136, reference: against)
        let ofReserve = try CardioXP.intensityPercent(
            beatsPerMinute: 136, reference: against, constants: reserve
        )
        #expect(abs(ofMaximum - 71.58) < 0.01)
        #expect(abs(ofReserve - 60) < 0.01)
        #expect(ofReserve < ofMaximum)
        // Percent of maximum never consults the resting rate.
        let noResting = CardioXP.HeartRateReference(maximumHeartRate: 190)
        #expect(try CardioXP.intensityPercent(beatsPerMinute: 136, reference: noResting) == ofMaximum)
    }

    @Test("Below rest is nought per cent, never negative")
    func belowRestIsZero() throws {
        let against = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 55)
        #expect(try CardioXP.intensityPercent(beatsPerMinute: 50, reference: against, constants: reserve) == 0)
        #expect(try CardioXP.intensityPercent(beatsPerMinute: 190, reference: against, constants: reserve) == 100)
    }

    @Test("A missing resting rate is the assumed 60; an impossible one is refused")
    func restingRateFallback() throws {
        let unknown = CardioXP.HeartRateReference(maximumHeartRate: 190)
        #expect(try CardioXP.restingHeartRate(for: unknown, constants: reserve) == 60)
        let known = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 48)
        #expect(try CardioXP.restingHeartRate(for: known, constants: reserve) == 48)
        // At or above the maximum there is no reserve to measure.
        #expect(throws: CardioXP.Error.invalidHeartRate) {
            try CardioXP.restingHeartRate(
                for: .init(maximumHeartRate: 190, restingHeartRate: 190), constants: reserve
            )
        }
        #expect(throws: CardioXP.Error.invalidHeartRate) {
            try CardioXP.restingHeartRate(
                for: .init(maximumHeartRate: 190, restingHeartRate: 0), constants: reserve
            )
        }
    }

    @Test("A band table must be five ascending bounds and five non-decreasing payments")
    func bandTableIsValidated() {
        let empty: [CardioXP.HeartRateSegment] = []
        let bad = [
            CardioXP.Constants(bandLowerBoundsPercent: [50, 60, 70, 80]),
            CardioXP.Constants(bandLowerBoundsPercent: [50, 70, 60, 80, 90]),
            CardioXP.Constants(bandLowerBoundsPercent: [50, 60, 70, 80, 101]),
            CardioXP.Constants(pointsPerMinuteByBand: [1, 2, 3, 4]),
            CardioXP.Constants(pointsPerMinuteByBand: [1, 2, 3, 4, 3]),
            CardioXP.Constants(pointsPerMinuteByBand: [1, 2, 3, 4, -1]),
            CardioXP.Constants(conditioningFromBand: 0),
            CardioXP.Constants(conditioningFromBand: 6),
            CardioXP.Constants(assumedRestingHeartRate: 0)
        ]
        for constants in bad {
            #expect(throws: CardioXP.Error.invalidConstants) {
                try CardioXP.mepTotal(segments: empty, reference: reference, constants: constants)
            }
        }
        // The shipped table and v4's both pass.
        #expect(throws: Never.self) {
            try CardioXP.mepTotal(segments: empty, reference: reference, constants: .default)
        }
        #expect(throws: Never.self) {
            try CardioXP.mepTotal(segments: empty, reference: reference, constants: ScoringVersion.v4.cardio)
        }
    }
}

@Suite("Version 4: Fitness's zones, MyZone's points rising to the top, under the level multiplier")
struct VersionFourBandTableTests {
    private let v4 = ScoringVersion.v4.cardio
    /// A fit adult's resting rate and a held maximum: **assumption** for
    /// the worked examples, not Ollie's own figures.
    private let against = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 50)

    @Test("The table is heart-rate reserve, 30/60/70/80/90, paying 2/3/4/5/6")
    func theTable() {
        #expect(v4.intensityBasis == .reserve)
        #expect(v4.bandLowerBoundsPercent == [30, 60, 70, 80, 90])
        #expect(v4.pointsPerMinuteByBand == [2, 3, 4, 5, 6])
        #expect(v4.conditioningFromBand == 2)
        #expect(v4.mepScale == 35)
        #expect(v4.assumedRestingHeartRate == 60)
        // Everything MyZone's table paid the same, v4 still pays the same
        // or more; the top two bands are where it rises.
        for (v2Points, v4Points) in zip(ScoringVersion.v2.cardio.pointsPerMinuteByBand, v4.pointsPerMinuteByBand) {
            #expect(v4Points >= v2Points)
        }
    }

    @Test("Bands two to five are Fitness's zones two to five", arguments: [
        (29.9, 0), (30.0, 1), (59.9, 1),
        (60.0, 2), (69.9, 2),
        (70.0, 3), (79.9, 3),
        (80.0, 4), (89.9, 4),
        (90.0, 5), (100.0, 5)
    ])
    func bandBoundaries(percent: Double, band: Int) {
        #expect(CardioXP.band(atIntensityPercent: percent, constants: v4) == band)
    }

    @Test("Moderate efforts pay what MyZone's table paid; the hard ones pay more; a gentle walk pays double")
    func archetypesAgainstVersionTwo() throws {
        // Heart rates against a maximum of 190 and a resting rate of 50.
        // Left: MyZone's band and points (v2). Right: v4's band and points.
        let rows: [(bpm: Double, v2: Double, v4: Double, note: String)] = [
            (90, 0, 0, "below both floors"),
            (100, 1, 2, "gentle walk: grey, band one on reserve"),
            (125, 2, 2, "brisk hike: blue, still band one on reserve"),
            (145, 3, 3, "steady run: green, band two on reserve"),
            (165, 4, 5, "hard intervals: yellow, band four on reserve"),
            (178, 4, 6, "all-out: red, band five on reserve")
        ]
        for row in rows {
            let ofMaximum = try CardioXP.intensityPercent(
                beatsPerMinute: row.bpm, reference: against, constants: ScoringVersion.v2.cardio
            )
            let ofReserve = try CardioXP.intensityPercent(
                beatsPerMinute: row.bpm, reference: against, constants: v4
            )
            #expect(
                CardioXP.pointsPerMinute(atIntensityPercent: ofMaximum, constants: ScoringVersion.v2.cardio) == row.v2,
                "\(row.note)"
            )
            #expect(
                CardioXP.pointsPerMinute(atIntensityPercent: ofReserve, constants: v4) == row.v4,
                "\(row.note)"
            )
        }
    }

    @Test("Decision 28's runner keeps the same arc: three points a minute at a steady run")
    func steadyRunIsUnchanged() throws {
        // Decision 28 calibrated cardio on a runner at MyZone's zone three,
        // three points a minute. At 145 bpm against 190 and 50 that is
        // 76 per cent of maximum and 68 per cent of reserve: band two on
        // v4, still three points, so the career arc the decision pinned is
        // untouched by the change of scale.
        let percent = try CardioXP.intensityPercent(beatsPerMinute: 145, reference: against, constants: v4)
        #expect(CardioXP.pointsPerMinute(atIntensityPercent: percent, constants: v4) == 3)
    }

    @Test("The conditioning split sits at band two on reserve, about where 70 per cent of maximum was")
    func conditioningSplit() throws {
        // 70 per cent of a 190 maximum is 133 bpm; against a resting rate
        // of 50 that is 59 per cent of reserve, so the nearest Fitness
        // boundary is zone two's 60. Median in band two or above is
        // conditioning; below is endurance.
        #expect(try CardioXP.classify(medianIntensityPercent: 60, constants: v4) == .conditioning)
        #expect(try CardioXP.classify(medianIntensityPercent: 59.9, constants: v4) == .endurance)
        #expect(try CardioXP.classify(medianIntensityPercent: 95, activityKind: .walkOrHike, constants: v4) == .endurance)
    }

    @Test("Ten hard minutes: the 14 September ride under v2 and v4")
    func theIndoorCycle() throws {
        // 607 seconds held at 136 bpm against a maximum of 190. Under v2
        // that is 71.6 per cent of maximum, band three, three points a
        // minute: 30.35 points, 1,517.50 XP flat. Under v4 against a
        // resting rate of 50 it is 61.4 per cent of reserve, band two,
        // three points a minute: the same 30.35 points, 1,062.25 base XP at
        // 35 a point before the server applies `P`. Against a resting rate
        // of 60 the same ride is 58.5 per cent of reserve, band one, two
        // points a minute: 20.23 points, 708.17 base XP. The resting rate
        // moves a ten-minute ride by a third, which is why it is read from
        // Health and shown beside the award.
        let ride = [segment(136, minutes: 607.0 / 60)]
        let v2 = try CardioXP.sessionXP(
            heartRate: ride, reference: against,
            activeEnergyKilocalories: 113, bodyMassKilograms: 80,
            constants: ScoringVersion.v2.cardio
        )
        let restingFifty = try CardioXP.sessionXP(
            heartRate: ride, reference: against,
            activeEnergyKilocalories: 113, bodyMassKilograms: 80,
            constants: v4
        )
        let restingSixty = try CardioXP.sessionXP(
            heartRate: ride, reference: .init(maximumHeartRate: 190, restingHeartRate: 60),
            activeEnergyKilocalories: 113, bodyMassKilograms: 80,
            constants: v4
        )
        #expect(abs(v2.xp - 1_517.5) < 0.01)
        #expect(abs(restingFifty.xp - 1_062.25) < 0.01)
        #expect(abs(restingSixty.xp - 708.17) < 0.01)
        #expect(restingFifty.basis == .reserve)
        #expect(v2.basis == .percentOfMaximum)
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

    @Test("Under v4, prayerXP keeps the flat 60-minute cap: prayerHalfRateMinutes is still zero")
    func prayerXPUnderV4IsUnchanged() throws {
        let constants = ScoringVersion.v4.cardio
        #expect(constants.prayerHalfRateMinutes == 0)
        #expect(try CardioXP.prayerXP(mindfulMinutes: 0, constants: constants) == 0)
        #expect(try CardioXP.prayerXP(mindfulMinutes: 30, constants: constants) == 30 * 136)
        #expect(try CardioXP.prayerXP(mindfulMinutes: 60, constants: constants) == 60 * 136)
        #expect(try CardioXP.prayerXP(mindfulMinutes: 75, constants: constants) == 60 * 136)
        #expect(try CardioXP.prayerXP(mindfulMinutes: 90, constants: constants) == 60 * 136)
        #expect(try CardioXP.prayerXP(mindfulMinutes: 120, constants: constants) == 60 * 136)
    }

    @Test("Under v5, prayerXP follows decision 8's curve at 0, 30, 60, 75, 90 and 120 minutes")
    func prayerXPUnderV5FollowsTheCurve() throws {
        let constants = ScoringVersion.v5.cardio
        #expect(constants.prayerHalfRateMinutes == 30)
        #expect(try CardioXP.prayerXP(mindfulMinutes: 0, constants: constants) == 0)
        // 30 minutes: entirely inside the full-rate cap.
        #expect(try CardioXP.prayerXP(mindfulMinutes: 30, constants: constants) == 30 * 136)
        // 60 minutes: exactly the full-rate cap.
        #expect(try CardioXP.prayerXP(mindfulMinutes: 60, constants: constants) == 60 * 136)
        // 75 minutes: 60 full-rate plus 15 minutes at half.
        #expect(try CardioXP.prayerXP(mindfulMinutes: 75, constants: constants) == (60 + 0.5 * 15) * 136)
        // 90 minutes: 60 full-rate plus the entire 30-minute half-rate band.
        #expect(try CardioXP.prayerXP(mindfulMinutes: 90, constants: constants) == (60 + 0.5 * 30) * 136)
        // 120 minutes: past the ceiling — the same as 90.
        #expect(try CardioXP.prayerXP(mindfulMinutes: 120, constants: constants) == (60 + 0.5 * 30) * 136)
        #expect(
            try CardioXP.prayerXP(mindfulMinutes: 120, constants: constants)
                == CardioXP.prayerXP(mindfulMinutes: 90, constants: constants)
        )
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
        #expect(try CardioXP.classify(medianIntensityPercent: 65) == .endurance)
        #expect(try CardioXP.classify(medianIntensityPercent: 69.9) == .endurance)
        #expect(try CardioXP.classify(medianIntensityPercent: 70) == .conditioning)
        #expect(try CardioXP.classify(medianIntensityPercent: 85) == .conditioning)
    }

    @Test("Walks and hikes are endurance whatever the heart rate does")
    func walksAreAlwaysEndurance() throws {
        #expect(
            try CardioXP.classify(medianIntensityPercent: 95, activityKind: .walkOrHike)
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
        #expect(try CardioXP.classify(medianIntensityPercent: median) == .endurance)
    }
}
