import Foundation
import Testing

@testable import IronroadCore

private let maxHR = 190.0
private let workoutID = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
private let start = Date(timeIntervalSince1970: 1_789_403_160) // 2026-09-14T16:26:00Z

/// Evenly spaced samples at one heart rate across `minutes`, every
/// `everySeconds`, beginning at `from`.
private func steady(
    _ bpm: Double, minutes: Double, from: Date = start, everySeconds: Double = 5
) -> [HeartRateSample] {
    stride(from: 0.0, to: minutes * 60, by: everySeconds).map {
        HeartRateSample(at: from.addingTimeInterval($0), beatsPerMinute: bpm)
    }
}

private func workout(
    activity: CardioActivity = .cycling,
    minutes: Double = 30,
    samples: [HeartRateSample],
    kilocalories: Double? = nil,
    id: String = workoutID
) -> RecordedCardioWorkout {
    RecordedCardioWorkout(
        id: id,
        activity: activity,
        start: start,
        end: start.addingTimeInterval(minutes * 60),
        heartRateSamples: samples,
        activeEnergyKilocalories: kilocalories
    )
}

@Suite("Recorded workouts to segments")
struct CardioWorkoutSegmentTests {

    @Test("A sample covers the time until the next one, and the last runs to the end")
    func sampleCoverage() {
        let session = workout(minutes: 1, samples: [
            HeartRateSample(at: start, beatsPerMinute: 120),
            HeartRateSample(at: start.addingTimeInterval(20), beatsPerMinute: 130),
            HeartRateSample(at: start.addingTimeInterval(45), beatsPerMinute: 140)
        ])
        let segments = CardioWorkoutScoring.segments(for: session)
        #expect(segments == [
            CardioXP.HeartRateSegment(beatsPerMinute: 120, duration: 20),
            CardioXP.HeartRateSegment(beatsPerMinute: 130, duration: 25),
            CardioXP.HeartRateSegment(beatsPerMinute: 140, duration: 15)
        ])
    }

    @Test("A gap in the record is capped: minutes nobody measured are not paid")
    func coverageIsCapped() {
        // Two readings ten minutes apart. The first must not stand for ten
        // minutes at its band; it stands for the cap.
        let session = workout(minutes: 20, samples: [
            HeartRateSample(at: start, beatsPerMinute: 150),
            HeartRateSample(at: start.addingTimeInterval(600), beatsPerMinute: 150)
        ])
        let segments = CardioWorkoutScoring.segments(for: session)
        #expect(segments.map(\.duration) == [120, 120])
    }

    @Test("Samples outside the workout's interval never score, whatever the query returned")
    func ambientSamplesAreDropped() {
        // An hour of hard ambient readings before and after a ten-minute
        // ride. Only the ride's own readings survive.
        let before = steady(170, minutes: 60, from: start.addingTimeInterval(-3_600))
        let after = steady(170, minutes: 60, from: start.addingTimeInterval(601))
        let inside = steady(130, minutes: 10)
        let session = workout(minutes: 10, samples: before + inside + after)
        let segments = CardioWorkoutScoring.segments(for: session)
        #expect(segments.allSatisfy { $0.beatsPerMinute == 130 })
        #expect(abs(segments.reduce(0) { $0 + $1.duration } - 600) < 0.001)
    }

    @Test("Unordered and nonsense readings are tolerated")
    func unorderedAndInvalidReadings() {
        let session = workout(minutes: 1, samples: [
            HeartRateSample(at: start.addingTimeInterval(30), beatsPerMinute: 140),
            HeartRateSample(at: start, beatsPerMinute: 120),
            HeartRateSample(at: start.addingTimeInterval(10), beatsPerMinute: .nan),
            HeartRateSample(at: start.addingTimeInterval(20), beatsPerMinute: 0)
        ])
        let segments = CardioWorkoutScoring.segments(for: session)
        #expect(segments == [
            CardioXP.HeartRateSegment(beatsPerMinute: 120, duration: 30),
            CardioXP.HeartRateSegment(beatsPerMinute: 140, duration: 30)
        ])
    }

    @Test("The median is weighted by how long each reading stood")
    func durationWeightedMedian() {
        // Fifty minutes at 120 and a ten-minute burst at 180: the plain
        // median of readings would agree here, but a burst sampled ten times
        // as densely must not outvote the long stretch.
        let segments = [
            CardioXP.HeartRateSegment(beatsPerMinute: 120, duration: 50 * 60)
        ] + Array(repeating: CardioXP.HeartRateSegment(beatsPerMinute: 180, duration: 6), count: 100)
        let median = CardioWorkoutScoring.medianIntensityPercent(
            segments: segments, reference: .init(maximumHeartRate: 200)
        )
        #expect(median == 60)
        #expect(CardioWorkoutScoring.medianIntensityPercent(
            segments: [], reference: .init(maximumHeartRate: 200)
        ) == nil)
    }
}

@Suite("Maximum heart rate and the band breakdown")
struct CardioMaximumHeartRateTests {

    @Test("A lone spike never sets the maximum")
    func aSpikeDoesNotSetTheMaximum() {
        // Thirty minutes held at 150 with one five-second reading of 210:
        // the spike covers five seconds, short of the thirty required, so
        // the sustained maximum is the rate actually held.
        let session = workout(minutes: 30, samples:
            steady(150, minutes: 15)
                + [HeartRateSample(at: start.addingTimeInterval(15 * 60), beatsPerMinute: 210)]
                + steady(150, minutes: 15, from: start.addingTimeInterval(15 * 60 + 5)))
        let segments = CardioWorkoutScoring.segments(for: session)
        #expect(CardioWorkoutScoring.sustainedMaximumHeartRate(segments: segments) == 150)
    }

    @Test("A peak held for half a minute is the maximum")
    func aHeldPeakSetsTheMaximum() {
        let session = workout(minutes: 30, samples:
            steady(150, minutes: 29) + steady(185, minutes: 1, from: start.addingTimeInterval(29 * 60)))
        let segments = CardioWorkoutScoring.segments(for: session)
        #expect(CardioWorkoutScoring.sustainedMaximumHeartRate(segments: segments) == 185)
        // Forty seconds clears the threshold; twenty does not.
        let brief = [CardioXP.HeartRateSegment(beatsPerMinute: 190, duration: 20)]
            + [CardioXP.HeartRateSegment(beatsPerMinute: 160, duration: 600)]
        #expect(CardioWorkoutScoring.sustainedMaximumHeartRate(segments: brief) == 160)
        let held = [CardioXP.HeartRateSegment(beatsPerMinute: 190, duration: 40)]
            + [CardioXP.HeartRateSegment(beatsPerMinute: 160, duration: 600)]
        #expect(CardioWorkoutScoring.sustainedMaximumHeartRate(segments: held) == 190)
    }

    @Test("Nothing held long enough is no maximum at all")
    func nothingSustainedIsNil() {
        let segments = [
            CardioXP.HeartRateSegment(beatsPerMinute: 170, duration: 5),
            CardioXP.HeartRateSegment(beatsPerMinute: 165, duration: 5)
        ]
        #expect(CardioWorkoutScoring.sustainedMaximumHeartRate(segments: segments) == nil)
        #expect(CardioWorkoutScoring.sustainedMaximumHeartRate(segments: []) == nil)
    }

    @Test("Minutes are split by band on the same thresholds the points use")
    func bandMinutesSplitTheSession() throws {
        // Against a 190 maximum: 100 is band one, 120 band two, 142 band
        // three, 160 band four, 180 band five, 90 below every band.
        let segments = [
            CardioXP.HeartRateSegment(beatsPerMinute: 90, duration: 60),
            CardioXP.HeartRateSegment(beatsPerMinute: 100, duration: 10 * 60),
            CardioXP.HeartRateSegment(beatsPerMinute: 120, duration: 10 * 60),
            CardioXP.HeartRateSegment(beatsPerMinute: 142, duration: 5 * 60),
            CardioXP.HeartRateSegment(beatsPerMinute: 160, duration: 3 * 60),
            CardioXP.HeartRateSegment(beatsPerMinute: 180, duration: 2 * 60)
        ]
        let bands = try #require(CardioWorkoutScoring.bandMinutes(
            segments: segments, reference: .init(maximumHeartRate: maxHR)
        ))
        #expect(bands == CardioWorkoutScoring.BandMinutes(
            belowBands: 1, band1: 10, band2: 10, band3: 5, band4: 3, band5: 2
        ))
        #expect(bands.total == 31)
        // The points these minutes earn agree with the breakdown.
        let points = try CardioXP.mepTotal(segments: segments, reference: .init(maximumHeartRate: maxHR))
        #expect(points == 10 + 20 + 15 + 12 + 8)
    }

    @Test("A score carries its band breakdown on the heart-rate path and none on the fallback")
    func scoreCarriesBands() throws {
        let ride = workout(minutes: 30, samples: steady(120, minutes: 30))
        let score = try CardioWorkoutScoring.score(
            ride, bodyMassKilograms: 80, maximumHeartRate: maxHR, version: .v2
        )
        let bands = try #require(score.bandMinutes)
        #expect(abs(bands.band2 - 30) < 0.001)
        #expect(bands.band3 == 0)
        let fallback = workout(minutes: 30, samples: [], kilocalories: 240)
        #expect(try CardioWorkoutScoring.score(
            fallback, bodyMassKilograms: 80, maximumHeartRate: maxHR, version: .v2
        ).bandMinutes == nil)
    }

    @Test("The same ride a band apart: why the denominator matters")
    func theDenominatorMovesABand() throws {
        // Ten minutes at 136 bpm. Against a sustained maximum of 190 that
        // is 71.6%, band three, 1,517.50 XP to conditioning. Against a
        // single spike of 205 it is 66.3%, band two, 1,011.67 XP to
        // endurance: the first live award read a band low for this reason.
        let seconds = 607.0
        let ride = RecordedCardioWorkout(
            id: workoutID, activity: .cycling,
            start: start, end: start.addingTimeInterval(seconds),
            heartRateSamples: steady(136, minutes: seconds / 60),
            activeEnergyKilocalories: 113
        )
        let held = try CardioWorkoutScoring.award(
            for: ride, bodyMassKilograms: 80, maximumHeartRate: 190, version: .v2
        )
        let spiked = try CardioWorkoutScoring.award(
            for: ride, bodyMassKilograms: 80, maximumHeartRate: 205, version: .v2
        )
        #expect(held.skill == .conditioning)
        #expect(held.xp == 1_517.5)
        #expect(spiked.skill == .endurance)
        #expect(spiked.xp == 1_011.67)
    }
}

@Suite("Version 4: recorded workouts on the reserve scale")
struct CardioWorkoutReserveScaleTests {

    @Test("The 14 September ride under v4: the resting rate decides the band")
    func indoorCycleOnReserve() throws {
        // 607 seconds at 136 bpm against a held maximum of 190. Resting 50:
        // 61.4 per cent of reserve, band two, three points a minute,
        // 1,062.25 base XP at 35 a point, conditioning (median in band
        // two). Resting 60: 58.5 per cent, band one, two points a minute,
        // 708.17 base XP, endurance. Base, because the server applies the
        // level multiplier to a derived award (decision 39).
        let seconds = 607.0
        let ride = RecordedCardioWorkout(
            id: workoutID, activity: .cycling,
            start: start, end: start.addingTimeInterval(seconds),
            heartRateSamples: steady(136, minutes: seconds / 60),
            activeEnergyKilocalories: 113
        )
        let fit = try CardioWorkoutScoring.score(
            ride, bodyMassKilograms: 80, maximumHeartRate: 190, restingHeartRate: 50, version: .v4
        )
        #expect(fit.skill == .conditioning)
        #expect(abs(fit.award.xp - 1_062.25) < 0.01)
        #expect(fit.award.basis == .reserve)
        #expect(fit.restingHeartRate == 50)
        #expect(fit.medianIntensityPercent.map { abs($0 - 61.43) < 0.01 } == true)
        let bands = try #require(fit.bandMinutes)
        #expect(abs(bands.band2 - seconds / 60) < 0.001)

        let average = try CardioWorkoutScoring.award(
            for: ride, bodyMassKilograms: 80, maximumHeartRate: 190, restingHeartRate: 60, version: .v4
        )
        #expect(average.skill == .endurance)
        #expect(average.xp == 708.17)
        #expect(average.formulaVersion == 4)
    }

    @Test("No resting rate means the version's assumed 60, and the score says so")
    func assumedRestingRateIsRecorded() throws {
        let ride = workout(minutes: 30, samples: steady(136, minutes: 30))
        let assumed = try CardioWorkoutScoring.score(
            ride, bodyMassKilograms: 80, maximumHeartRate: 190, version: .v4
        )
        let stated = try CardioWorkoutScoring.score(
            ride, bodyMassKilograms: 80, maximumHeartRate: 190, restingHeartRate: 60, version: .v4
        )
        #expect(assumed.restingHeartRate == 60)
        #expect(assumed.award == stated.award)
        #expect(assumed.bandMinutes == stated.bandMinutes)
    }

    @Test("Under v2 the resting rate is never consulted")
    func versionTwoIgnoresRest() throws {
        let ride = workout(minutes: 30, samples: steady(136, minutes: 30))
        let without = try CardioWorkoutScoring.score(
            ride, bodyMassKilograms: 80, maximumHeartRate: 190, version: .v2
        )
        let with = try CardioWorkoutScoring.score(
            ride, bodyMassKilograms: 80, maximumHeartRate: 190, restingHeartRate: 40, version: .v2
        )
        #expect(without == with)
        #expect(without.restingHeartRate == nil)
        #expect(without.award.basis == .percentOfMaximum)
    }

    @Test("Minutes split across Fitness's zones on the reserve scale")
    func bandMinutesOnReserve() throws {
        // Against 190 and a resting rate of 50 (reserve 140): 90 is 29 per
        // cent, below the floor; 100 is 36, band one; 145 is 68, band two;
        // 155 is 75, band three; 165 is 82, band four; 178 is 91, band five.
        let segments = [
            CardioXP.HeartRateSegment(beatsPerMinute: 90, duration: 60),
            CardioXP.HeartRateSegment(beatsPerMinute: 100, duration: 10 * 60),
            CardioXP.HeartRateSegment(beatsPerMinute: 145, duration: 10 * 60),
            CardioXP.HeartRateSegment(beatsPerMinute: 155, duration: 5 * 60),
            CardioXP.HeartRateSegment(beatsPerMinute: 165, duration: 3 * 60),
            CardioXP.HeartRateSegment(beatsPerMinute: 178, duration: 2 * 60)
        ]
        let against = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 50)
        let bands = try #require(CardioWorkoutScoring.bandMinutes(
            segments: segments, reference: against, constants: ScoringVersion.v4.cardio
        ))
        #expect(bands == CardioWorkoutScoring.BandMinutes(
            belowBands: 1, band1: 10, band2: 10, band3: 5, band4: 3, band5: 2
        ))
        // The points these minutes earn agree with the breakdown at
        // 2/3/4/5/6 a minute.
        let points = try CardioXP.mepTotal(
            segments: segments, reference: against, constants: ScoringVersion.v4.cardio
        )
        #expect(abs(points - (20 + 30 + 20 + 15 + 12)) < 0.001)
        // An unusable reference gives no breakdown rather than a wrong one.
        #expect(CardioWorkoutScoring.bandMinutes(
            segments: segments, reference: .init(maximumHeartRate: 190, restingHeartRate: 200),
            constants: ScoringVersion.v4.cardio
        ) == nil)
    }

    @Test("A kilocalorie award carries no basis and no resting rate")
    func kilocalorieAwardHasNoScale() throws {
        let session = workout(minutes: 30, samples: [], kilocalories: 240)
        let score = try CardioWorkoutScoring.score(
            session, bodyMassKilograms: 80, maximumHeartRate: 190, restingHeartRate: 50, version: .v4
        )
        #expect(score.award.path == .metMinutes)
        #expect(score.award.basis == nil)
        #expect(score.restingHeartRate == nil)
        #expect(score.medianIntensityPercent == nil)
    }
}

@Suite("Recorded workouts to awards")
struct CardioWorkoutScoringTests {

    @Test("A steady ride scores endurance at 50 a point under v2")
    func steadyRideIsEndurance() throws {
        // Thirty minutes at 120 bpm against a 190 maximum: 63%, band 2,
        // 2 points a minute, 60 points, 3,000 XP.
        let session = workout(minutes: 30, samples: steady(120, minutes: 30), kilocalories: 250)
        let score = try CardioWorkoutScoring.score(
            session, bodyMassKilograms: 80, maximumHeartRate: maxHR, version: .v2
        )
        #expect(score.skill == .endurance)
        #expect(score.source.id == "healthkit.workout.endurance")
        #expect(score.award.path == .myZoneEffortPoints)
        #expect(abs(score.award.mepTotal - 60) < 0.001)
        #expect(abs(score.award.xp - 3_000) < 0.001)
        #expect(abs(score.scoredMinutes - 30) < 0.001)
        #expect(score.medianIntensityPercent.map { abs($0 - 63.16) < 0.01 } == true)
    }

    @Test("Hard intervals score conditioning")
    func hardIntervalsAreConditioning() throws {
        // Twenty minutes at 165 (87%, band 4) and five at 110 (58%, band 1):
        // the median sits in band 4, so this is conditioning.
        let session = workout(minutes: 25, samples:
            steady(165, minutes: 20) + steady(110, minutes: 5, from: start.addingTimeInterval(20 * 60)))
        let score = try CardioWorkoutScoring.score(
            session, bodyMassKilograms: 80, maximumHeartRate: maxHR, version: .v2
        )
        #expect(score.skill == .conditioning)
        #expect(score.source.id == "healthkit.workout.conditioning")
        #expect(abs(score.award.mepTotal - 85) < 0.001)
        #expect(abs(score.award.xp - 4_250) < 0.001)
    }

    @Test("A walk is endurance whatever its heart rate does")
    func walkIsAlwaysEndurance() throws {
        let session = workout(activity: .walking, minutes: 30, samples: steady(180, minutes: 30))
        let score = try CardioWorkoutScoring.score(
            session, bodyMassKilograms: 80, maximumHeartRate: maxHR, version: .v2
        )
        #expect(score.skill == .endurance)
        let hike = workout(activity: .hiking, minutes: 30, samples: steady(180, minutes: 30))
        #expect(try CardioWorkoutScoring.score(
            hike, bodyMassKilograms: 80, maximumHeartRate: maxHR, version: .v2
        ).skill == .endurance)
    }

    @Test("Kilocalories are the fallback for a workout with no heart rate, and land in endurance")
    func kilocalorieFallback() throws {
        let session = workout(minutes: 30, samples: [], kilocalories: 240)
        let score = try CardioWorkoutScoring.score(
            session, bodyMassKilograms: 80, maximumHeartRate: maxHR, version: .v2
        )
        #expect(score.award.path == .metMinutes)
        #expect(score.skill == .endurance)
        #expect(score.medianIntensityPercent == nil)
        #expect(abs(score.award.xp - 1_440) < 0.001)   // 60 × 240 / 80 = 180 MET-min × 8
        #expect(score.scoredMinutes == 0)
    }

    @Test("With heart rate present the kilocalorie figure is never consulted")
    func heartRateBeatsKilocalories() throws {
        // A gentle thirty minutes in band 1 with an implausible 3,000 kcal.
        let session = workout(minutes: 30, samples: steady(100, minutes: 30), kilocalories: 3_000)
        let score = try CardioWorkoutScoring.score(
            session, bodyMassKilograms: 80, maximumHeartRate: maxHR, version: .v2
        )
        #expect(score.award.path == .myZoneEffortPoints)
        #expect(abs(score.award.xp - 1_500) < 0.001)
    }

    @Test("No heart rate and no kilocalories is no evidence; kilocalories without body mass cannot score")
    func missingEvidence() {
        #expect(throws: CardioXP.Error.noEvidence) {
            try CardioWorkoutScoring.score(
                workout(minutes: 30, samples: []),
                bodyMassKilograms: 80, maximumHeartRate: maxHR
            )
        }
        #expect(throws: CardioXP.Error.invalidBodyMass) {
            try CardioWorkoutScoring.score(
                workout(minutes: 30, samples: [], kilocalories: 200),
                bodyMassKilograms: nil, maximumHeartRate: maxHR
            )
        }
    }

    @Test("Ambient readings alone cannot make a workout score on heart rate")
    func ambientReadingsAlone() throws {
        // Every reading falls outside the interval, so the heart-rate path
        // has nothing and the fallback pays on kilocalories instead.
        let ambient = steady(170, minutes: 60, from: start.addingTimeInterval(-3_600))
        let session = workout(minutes: 30, samples: ambient, kilocalories: 240)
        let score = try CardioWorkoutScoring.score(
            session, bodyMassKilograms: 80, maximumHeartRate: maxHR, version: .v2
        )
        #expect(score.award.path == .metMinutes)
    }

    @Test("A session below every band with heart rate present is a zero-XP award, not a skipped one")
    func zeroXPIsStillAnAward() throws {
        let session = workout(minutes: 30, samples: steady(85, minutes: 30), kilocalories: 200)
        let award = try CardioWorkoutScoring.award(
            for: session, bodyMassKilograms: 80, maximumHeartRate: maxHR, version: .v2
        )
        #expect(award.xp == 0)
        #expect(award.skill == .endurance)
        _ = try DerivedAwards.validate(award, now: session.end.addingTimeInterval(60))
    }

    @Test("The award is shaped for the route: stable id, the workout's end, the version that scored it")
    func awardShape() throws {
        let session = workout(minutes: 30, samples: steady(120, minutes: 30), kilocalories: 250)
        let award = try CardioWorkoutScoring.award(
            for: session, bodyMassKilograms: 80, maximumHeartRate: maxHR, version: .v2
        )
        #expect(award.awardID == "derived-" + workoutID)
        #expect(award.awardID == CardioWorkoutScoring.awardID(for: session))
        #expect(DerivedAwards.isDerivedAwardID(award.awardID))
        #expect(award.source == "healthkit.workout.endurance")
        #expect(award.skill == .endurance)
        #expect(award.xp == 3_000)
        #expect(award.occurredAt == session.end)
        #expect(award.formulaVersion == 2)
        let source = try DerivedAwards.validate(award, now: session.end.addingTimeInterval(60))
        #expect(source.id == "healthkit.workout.endurance")

        // Reading the same workout again mints the same id and the same body.
        let again = try CardioWorkoutScoring.award(
            for: session, bodyMassKilograms: 80, maximumHeartRate: maxHR, version: .v2
        )
        #expect(again == award)
    }

    @Test("The default version is the current one")
    func defaultVersionIsCurrent() throws {
        let session = workout(minutes: 30, samples: steady(120, minutes: 30))
        let award = try CardioWorkoutScoring.award(
            for: session, bodyMassKilograms: nil, maximumHeartRate: maxHR
        )
        #expect(award.formulaVersion == ScoringVersion.current.id)
    }

    @Test("XP is rounded to a hundredth so the encoded body is byte-stable")
    func xpIsRounded() throws {
        // 607 seconds at band 3: 30.35 points, 1,517.5 XP — exactly
        // representable, and a reading every 7 seconds makes the
        // fractional coverage land somewhere that needs rounding.
        let session = workout(minutes: 607.0 / 60, samples: steady(136, minutes: 607.0 / 60, everySeconds: 7))
        let award = try CardioWorkoutScoring.award(
            for: session, bodyMassKilograms: 80, maximumHeartRate: maxHR, version: .v2
        )
        #expect(award.xp == (award.xp * 100).rounded() / 100)
    }

    @Test("XP is clamped to the route's maximum so the server never refuses a minted award")
    func xpIsClamped() throws {
        let session = workout(minutes: 30, samples: steady(120, minutes: 30))
        let score = try CardioWorkoutScoring.score(
            session, bodyMassKilograms: 80, maximumHeartRate: maxHR, version: .v2,
            constants: CardioWorkoutScoring.Constants(maximumXPPerAward: 1_000)
        )
        #expect(score.award.xp == 1_000)
    }

    @Test("A false start and a malformed id are refused")
    func refusals() {
        #expect(throws: CardioWorkoutScoring.Error.tooShort) {
            try CardioWorkoutScoring.score(
                workout(minutes: 0.5, samples: steady(120, minutes: 0.5)),
                bodyMassKilograms: 80, maximumHeartRate: maxHR
            )
        }
        #expect(throws: CardioWorkoutScoring.Error.invalidWorkoutID) {
            try CardioWorkoutScoring.score(
                workout(minutes: 30, samples: steady(120, minutes: 30), id: workoutID.uppercased()),
                bodyMassKilograms: 80, maximumHeartRate: maxHR
            )
        }
        #expect(throws: CardioWorkoutScoring.Error.invalidWorkoutID) {
            try CardioWorkoutScoring.score(
                workout(minutes: 30, samples: steady(120, minutes: 30), id: workoutID + "\n"),
                bodyMassKilograms: 80, maximumHeartRate: maxHR
            )
        }
        #expect(throws: CardioWorkoutScoring.Error.invalidInterval) {
            try CardioWorkoutScoring.score(
                RecordedCardioWorkout(
                    id: workoutID, activity: .running, start: start, end: start,
                    heartRateSamples: [], activeEnergyKilocalories: 100
                ),
                bodyMassKilograms: 80, maximumHeartRate: maxHR
            )
        }
    }

    @Test("Every activity resolves to a classification kind, and only walks and hikes are fixed")
    func activityKinds() {
        for activity in CardioActivity.allCases {
            let fixed = activity == .walking || activity == .hiking
            #expect((activity.activityKind == .walkOrHike) == fixed, "\(activity)")
        }
    }

    @Test("The session that prompted this node: a ten-minute indoor cycle on 14 September 2026")
    func indoorCycleWorkedExample() throws {
        // 16:26 to 16:36, 10:07 of work time, average 136 bpm, 113 active
        // kilocalories. Against a 190 maximum that is 71.6%, band 3, three
        // points a minute: 30.35 points, 1,517.50 XP, and conditioning
        // because the median sits at or above zone 3.
        let seconds = 607.0
        let session = RecordedCardioWorkout(
            id: workoutID, activity: .cycling,
            start: start, end: start.addingTimeInterval(seconds),
            heartRateSamples: steady(136, minutes: seconds / 60),
            activeEnergyKilocalories: 113
        )
        let award = try CardioWorkoutScoring.award(
            for: session, bodyMassKilograms: 80, maximumHeartRate: 190, version: .v2
        )
        #expect(award.skill == .conditioning)
        #expect(award.xp == 1_517.5)
        #expect(award.source == "healthkit.workout.conditioning")
    }

    @Test("An indoor ride keeps the distance it recorded and scores without it")
    func indoorRideKeepsItsRecordedDistance() {
        func ride(_ type: ActivityType, indoor: Bool?) -> RecordedCardioWorkout {
            let end = start.addingTimeInterval(900)
            guard let indoor else {
                return RecordedCardioWorkout(
                    id: workoutID, activity: .cycling, start: start, end: end, heartRateSamples: [],
                    activeEnergyKilocalories: nil, distanceMetres: 7_500, activityType: type)
            }
            return RecordedCardioWorkout(
                id: workoutID, activity: .cycling, start: start, end: end, heartRateSamples: [],
                activeEnergyKilocalories: nil, distanceMetres: 7_500, activityType: type, isIndoor: indoor)
        }
        // A visitor's distance errand still reads what Health recorded.
        #expect(ride(.cycling, indoor: true).distanceMetres == 7_500)
        #expect(ride(.cycling, indoor: true).scoredDistanceMetres == nil)
        #expect(ride(.cycling, indoor: false).scoredDistanceMetres == 7_500)
        #expect(ride(.running, indoor: true).scoredDistanceMetres == 7_500)
        // Health says nothing about most outdoor rides: silence means outdoors.
        #expect(ride(.cycling, indoor: nil).scoredDistanceMetres == 7_500)
    }
}
