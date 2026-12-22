import Foundation
import Testing
@testable import IronroadCore

@Suite("Activity scoring under v6")
struct ActivityScoringTests {

    private func score(_ evidence: ActivityEvidence) throws -> ActivityScore {
        try ActivityScoring.score(evidence, version: .v6)
    }

    private func row(metres: Double, seconds: Double, source: ActivitySource = .hevy) -> ActivityEvidence {
        ActivityEvidence(activity: .rowing, source: source, activeSeconds: seconds, distanceMetres: metres)
    }

    // MARK: The 19 September row

    /// 1,000 m in 5:00 is exactly the 2:30/500 m reference: 5 reference
    /// minutes × 140 (rowing's MET 7.5 → 72.2 % reserve → band 3 → 4 points
    /// × 35). Conditioning takes it all (300 s ≤ 600 s); back, hamstrings
    /// and core take 0.33 each.
    @Test func nineteenSeptemberRow() throws {
        let result = try score(row(metres: 1000, seconds: 300))
        #expect(result.method == .performanceDistance)
        #expect(abs(result.baseXP - 700) < 1e-9)
        #expect(abs((result.skillShares[.conditioning] ?? 0) - 700) < 1e-9)
        for muscle in [Skill.back, .hamstrings, .core] {
            #expect(abs((result.skillShares[muscle] ?? 0) - 231) < 1e-9)
        }
        #expect(result.explanation == .scoredFromDistance)
        #expect(result.speedFactor == 1)
    }

    // MARK: Invariants from the plan

    @Test func sameDistanceFasterNeverLosesXP() throws {
        let times: [Double] = [360, 300, 240, 200, 150]
        let xp = try times.map { try score(row(metres: 1000, seconds: $0)).baseXP }
        for (slower, faster) in zip(xp, xp.dropFirst()) {
            #expect(faster >= slower)
        }
        // 200 s and 150 s are both past 1.5× the reference speed.
        #expect(abs(xp[3] - xp[4]) < 1e-9)
        #expect(abs(xp[4] - 1050) < 1e-9)
    }

    @Test func moreDistanceAtSamePaceEarnsMore() throws {
        let short = try score(row(metres: 1000, seconds: 300)).baseXP
        let long = try score(row(metres: 2000, seconds: 600)).baseXP
        #expect(abs(long - 2 * short) < 1e-9)
    }

    @Test func performanceCreditSurvivesLowerHeartRate() throws {
        let reference = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 60)
        func withHeartRate(_ bpm: Double?) -> ActivityEvidence {
            ActivityEvidence(
                activity: .rowing, source: .health, activeSeconds: 300, distanceMetres: 1000,
                heartRateSegments: bpm.map { [CardioXP.HeartRateSegment(beatsPerMinute: $0, duration: 300)] },
                heartRateReference: bpm == nil ? nil : reference
            )
        }
        let high = try score(withHeartRate(175))
        let low = try score(withHeartRate(110))
        let none = try score(withHeartRate(nil))
        #expect(high == low)
        #expect(low == none)
        #expect(none.method == .performanceDistance)
    }

    @Test func equalEvidenceAcrossSourcesScoresEqually() throws {
        #expect(try score(row(metres: 1000, seconds: 300, source: .hevy)) == score(row(metres: 1000, seconds: 300, source: .health)))
    }

    @Test func embeddedCardioUsesItsOwnEvidence() throws {
        let alone = row(metres: 1000, seconds: 300)
        var inside = alone
        inside.elapsedSeconds = 90 * 60
        #expect(try score(alone) == score(inside))
    }

    @Test func walkingEarnsLessThanRunningOverTheSameDistance() throws {
        let walk = try score(ActivityEvidence(activity: .walking, source: .health, activeSeconds: 5000 / (5.6 / 3.6), distanceMetres: 5000))
        let run = try score(ActivityEvidence(activity: .running, source: .health, activeSeconds: 1800, distanceMetres: 5000))
        #expect(walk.baseXP < run.baseXP)
        #expect(abs(run.baseXP - 6300) < 1e-6)
    }

    @Test func powerPathMatchesPaceAtTheReference() throws {
        let ride = try score(ActivityEvidence(activity: .cycling, source: .health, activeSeconds: 2400, averageWatts: 150))
        #expect(ride.method == .performancePower)
        #expect(abs(ride.baseXP - 5600) < 1e-6)
    }

    // MARK: Validation

    @Test func invalidRecordsNeverScore() throws {
        let cases: [(ActivityEvidence, ActivityScoreCopy)] = [
            (ActivityEvidence(activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: -1), .invalidMeasurement),
            (ActivityEvidence(activity: .rowing, source: .hevy, activeSeconds: .nan, distanceMetres: 1000), .invalidMeasurement),
            (ActivityEvidence(activity: .rowing, source: .hevy, activeSeconds: 0, distanceMetres: 1000), .zeroActiveTime),
            (ActivityEvidence(activity: .rowing, source: .hevy, distanceMetres: 1000), .distanceWithoutActiveTime),
            (ActivityEvidence(activity: .rowing, source: .hevy, activeSeconds: 600, elapsedSeconds: 300, distanceMetres: 1000), .activeLongerThanElapsed),
        ]
        for (evidence, reason) in cases {
            let result = try score(evidence)
            #expect(result.method == .invalid)
            #expect(result.baseXP == 0)
            #expect(result.skillShares.isEmpty)
            #expect(result.explanation == reason)
        }
    }

    @Test func versionWithoutActivityRulesThrows() {
        #expect(throws: ActivityScoring.Error.versionHasNoActivityRules(versionID: 5)) {
            try ActivityScoring.score(row(metres: 1000, seconds: 300), version: .v5)
        }
    }

    // MARK: Duration estimate and heart rate

    @Test func durationOnlyHasAnExplicitPolicy() throws {
        // MET 8.0 → band 3 → 4 points × 35 × 60 minutes × 0.5 = 4,200.
        let tennis = try score(ActivityEvidence(activity: .tennis, source: .health, elapsedSeconds: 3600))
        #expect(tennis.method == .durationEstimate)
        #expect(abs(tennis.baseXP - 4200) < 1e-9)
        #expect(tennis.skillShares == [.conditioning: 4200])
        #expect(tennis.explanation == .estimatedFromDuration)

        let nothing = try score(ActivityEvidence(activity: .tennis, source: .health))
        #expect(nothing.method == .insufficientEvidence)
        #expect(nothing.explanation == .noEvidenceRecorded)
    }

    @Test func heartRateScoresOnlyWithoutPerformance() throws {
        // 150 bpm, max 190, rest 60 → 69.2 % reserve → band 2 → 3 points × 35 × 60.
        let tennis = try score(ActivityEvidence(
            activity: .tennis, source: .health, activeSeconds: 3600,
            heartRateSegments: [CardioXP.HeartRateSegment(beatsPerMinute: 150, duration: 3600)],
            heartRateReference: CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 60)
        ))
        #expect(tennis.method == .heartRateFallback)
        #expect(abs(tennis.baseXP - 6300) < 1e-6)
    }

    // MARK: Skill split

    @Test func conditioningBoundaryAtTenMinutes() throws {
        let tenMinutes = try score(row(metres: 2000, seconds: 600))
        let justOver = try score(row(metres: 2000, seconds: 601))
        #expect(tenMinutes.skillShares[.conditioning] != nil && tenMinutes.skillShares[.endurance] == nil)
        #expect(justOver.skillShares[.endurance] != nil && justOver.skillShares[.conditioning] == nil)
    }

    @Test func walksAndHikesAreAlwaysEndurance() throws {
        for activity in [ActivityType.walking, .hiking] {
            let short = try score(ActivityEvidence(activity: activity, source: .health, activeSeconds: 120, distanceMetres: 150))
            #expect(short.skillShares[.endurance] != nil)
            #expect(short.skillShares[.conditioning] == nil)
        }
    }

    @Test func runningAlsoCreditsTheOtherCardioSkill() throws {
        let run = try score(ActivityEvidence(activity: .running, source: .health, activeSeconds: 1800, distanceMetres: 5000))
        #expect(abs((run.skillShares[.endurance] ?? 0) - 6300) < 1e-6)
        #expect(abs((run.skillShares[.conditioning] ?? 0) - 2079) < 1e-6)
    }

    // MARK: Flexibility

    @Test func flexibilityFollowsTheDailyCurve() throws {
        func yoga(_ minutes: Double, earlier: Double = 0) throws -> Double {
            try score(ActivityEvidence(
                activity: .yoga, source: .health, activeSeconds: minutes * 60,
                flexibilityMinutesEarlierToday: earlier
            )).baseXP
        }
        #expect(abs(try yoga(45) - 3060) < 1e-9)
        #expect(abs(try yoga(60) - 4080) < 1e-9)
        #expect(abs(try yoga(90) - (60 + 15) * 68) < 1e-9)
        #expect(abs(try yoga(120) - (60 + 15) * 68) < 1e-9)
        // A second 30-minute session after 45 earlier: 15 full + 15 half.
        #expect(abs(try yoga(30, earlier: 45) - (15 + 7.5) * 68) < 1e-9)
    }

    @Test func pilatesSplitsCoreAndFlexibility() throws {
        let pilates = try score(ActivityEvidence(activity: .pilates, source: .health, activeSeconds: 3600))
        #expect(pilates.skillShares == [.core: 2040, .flexibility: 2040])
    }

    // MARK: Fix round 1

    // Ruling 1: a zero reading counts as not recorded, so the distance and
    // power paths require a positive measurement and fall through otherwise.

    @Test func zeroDistanceFallsThroughToDurationEstimate() throws {
        // 7.5 MET → band 3 → 4 points × 35 × 30 minutes × 0.5 = 2,100.
        let result = try score(ActivityEvidence(activity: .rowing, source: .health, activeSeconds: 1800, distanceMetres: 0))
        #expect(result.method == .durationEstimate)
        #expect(abs(result.baseXP - 2100) < 1e-9)
    }

    @Test func zeroWattsFallsThroughToDurationEstimate() throws {
        // 8.0 MET → band 3 → 4 points × 35 × 40 minutes × 0.5 = 2,800.
        let result = try score(ActivityEvidence(activity: .cycling, source: .health, activeSeconds: 2400, averageWatts: 0))
        #expect(result.method == .durationEstimate)
        #expect(abs(result.baseXP - 2800) < 1e-9)
    }

    // Ruling 2: heart-rate data is validated only on the heart-rate path;
    // elsewhere an unusable reference or segment is simply never consulted,
    // and on its own path it means "ignore heart rate", not "invalid".

    @Test func unusableHeartRateNeverBlocksTheDistancePath() throws {
        let badReference = try score(ActivityEvidence(
            activity: .rowing, source: .health, activeSeconds: 300, distanceMetres: 1000,
            heartRateSegments: [CardioXP.HeartRateSegment(beatsPerMinute: 150, duration: 300)],
            heartRateReference: CardioXP.HeartRateReference(maximumHeartRate: 0)
        ))
        #expect(badReference.method == .performanceDistance)
        #expect(abs(badReference.baseXP - 700) < 1e-9)

        let badSegment = try score(ActivityEvidence(
            activity: .rowing, source: .health, activeSeconds: 300, distanceMetres: 1000,
            heartRateSegments: [CardioXP.HeartRateSegment(beatsPerMinute: .nan, duration: 300)],
            heartRateReference: CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 60)
        ))
        #expect(badSegment.method == .performanceDistance)
        #expect(abs(badSegment.baseXP - 700) < 1e-9)
    }

    @Test func heartRateReferenceThatThrowsFallsThroughToDurationEstimate() throws {
        // Resting at or above maximum leaves no reserve to measure;
        // CardioXP itself throws, and the scorer treats that the same as an
        // unusable reference.
        let tennis = try score(ActivityEvidence(
            activity: .tennis, source: .health, elapsedSeconds: 3600,
            heartRateSegments: [CardioXP.HeartRateSegment(beatsPerMinute: 150, duration: 3600)],
            heartRateReference: CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 200)
        ))
        #expect(tennis.method == .durationEstimate)
        #expect(abs(tennis.baseXP - 4200) < 1e-9)
    }

    @Test func emptyHeartRateSegmentsFallThroughToDurationEstimate() throws {
        let tennis = try score(ActivityEvidence(
            activity: .tennis, source: .health, elapsedSeconds: 3600,
            heartRateSegments: [],
            heartRateReference: CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 60)
        ))
        #expect(tennis.method == .durationEstimate)
        #expect(abs(tennis.baseXP - 4200) < 1e-9)
    }

    // Ruling 3: implausible pace is refused outright, and any non-finite
    // baseXP is invalid rather than reported as infinity.

    @Test func implausiblyFastDistanceIsRefused() throws {
        let result = try score(row(metres: 100_000, seconds: 300))
        #expect(result.method == .invalid)
        #expect(result.baseXP == 0)
        #expect(result.explanation == .implausiblePace)
    }

    @Test func justUnderTheImplausibilityBoundStillScoresAtTheCap() throws {
        let result = try score(row(metres: 1000, seconds: 101))
        #expect(result.method == .performanceDistance)
        #expect(abs(result.baseXP - 1050) < 1e-6)
    }

    @Test func implausiblyHighPowerIsRefused() throws {
        // Reference 150 W; a cube-rooted factor over 3.0 needs watts above 150×3³ = 4,050.
        let result = try score(ActivityEvidence(activity: .cycling, source: .health, activeSeconds: 2400, averageWatts: 5000))
        #expect(result.method == .invalid)
        #expect(result.explanation == .implausiblePace)
    }

    @Test func nonFiniteBaseXPIsInvalidRatherThanInfinite() throws {
        let result = try score(ActivityEvidence(activity: .tennis, source: .health, elapsedSeconds: 1e308))
        #expect(result.method == .invalid)
        #expect(result.baseXP == 0)
        #expect(result.baseXP.isFinite)
    }

    // Ruling 4: distance recorded without an active time is only a missing
    // performance measurement for an activity the registry actually paces
    // by distance; golf's yardage is not.

    @Test func distanceWithoutActiveTimeIsIgnoredWhenTheActivityHasNoReferenceSpeed() throws {
        // 4.3 MET → band 1 → 2 points × 35 × 240 minutes × 0.5 = 8,400.
        let golf = try score(ActivityEvidence(activity: .golf, source: .health, elapsedSeconds: 14400, distanceMetres: 8000))
        #expect(golf.method == .durationEstimate)
        #expect(abs(golf.baseXP - 8400) < 1e-9)
    }

    // Ruling 5: the heart-rate path's Conditioning/Endurance split uses the
    // evidence's own active time when it has one, not the segments' summed
    // duration.

    @Test func heartRateSkillSplitUsesActiveSecondsWhenPresent() throws {
        // activeSeconds (720 s) exceeds conditioningMaxContinuousSeconds
        // (600 s), even though the heart-rate segments themselves cover
        // only 540 s.
        let session = try score(ActivityEvidence(
            activity: .rowing, source: .health, activeSeconds: 720,
            heartRateSegments: [CardioXP.HeartRateSegment(beatsPerMinute: 150, duration: 540)],
            heartRateReference: CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 60)
        ))
        #expect(session.method == .heartRateFallback)
        #expect(session.skillShares[.endurance] != nil)
        #expect(session.skillShares[.conditioning] == nil)
    }

    // Ruling 6: a zero duration is invalid whether it arrives as an
    // explicit zero active time or as no active time and a zero elapsed
    // time.

    @Test func zeroElapsedDurationIsInvalid() throws {
        let tennis = try score(ActivityEvidence(activity: .tennis, source: .health, elapsedSeconds: 0))
        #expect(tennis.method == .invalid)
        #expect(tennis.explanation == .zeroActiveTime)

        let yoga = try score(ActivityEvidence(activity: .yoga, source: .health, elapsedSeconds: 0))
        #expect(yoga.method == .invalid)
        #expect(yoga.explanation == .zeroActiveTime)
    }

    // Ruling 7: heart-rate segments that never reach band one pay nothing —
    // still the heart-rate method, at zero XP, never combined with another
    // method.

    @Test func heartRateBelowBandOnePaysNothing() throws {
        let tennis = try score(ActivityEvidence(
            activity: .tennis, source: .health, activeSeconds: 3600,
            heartRateSegments: [CardioXP.HeartRateSegment(beatsPerMinute: 60, duration: 3600)],
            heartRateReference: CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 60)
        ))
        #expect(tennis.method == .heartRateFallback)
        #expect(tennis.baseXP == 0)
    }

    // Stage 3, Task 1: heart-rate samples stay on the phone (decision 16), so
    // a Health summary carries only the heart-rate path's figure.

    @Test func attestedHeartRateScoresLikeTheSegmentsItCameFrom() throws {
        let reference = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 60)
        let onPhone = try score(ActivityEvidence(
            activity: .tennis, source: .health, activeSeconds: 3600,
            heartRateSegments: [CardioXP.HeartRateSegment(beatsPerMinute: 150, duration: 3600)],
            heartRateReference: reference))
        let onServer = try score(ActivityEvidence(
            activity: .tennis, source: .health, activeSeconds: 3600, attestedHeartRateBaseXP: onPhone.baseXP))
        #expect(onServer == onPhone)
    }

    @Test func attestedHeartRateNeverOutranksPerformance() throws {
        let row = try score(ActivityEvidence(activity: .rowing, source: .health, activeSeconds: 300,
                                             distanceMetres: 1000, attestedHeartRateBaseXP: 5000))
        #expect(row.method == .performanceDistance && abs(row.baseXP - 700) < 1e-9)
    }

    @Test func attestedHeartRateAboveTheBandCeilingIsRefused() throws {
        let cardio = ScoringVersion.v6.cardio
        let ceiling = (cardio.pointsPerMinuteByBand.max() ?? 0) * cardio.mepScale * 60
        let over = try score(ActivityEvidence(activity: .tennis, source: .health, activeSeconds: 3600,
                                              attestedHeartRateBaseXP: ceiling + 1))
        #expect(over.method == .invalid && over.explanation == .heartRateUnscoreable)
        let noTime = try score(ActivityEvidence(activity: .tennis, source: .health, attestedHeartRateBaseXP: 10))
        #expect(noTime.method == .invalid)
        let negative = try score(ActivityEvidence(activity: .tennis, source: .health, activeSeconds: 60,
                                                  attestedHeartRateBaseXP: -1))
        #expect(negative.method == .invalid && negative.explanation == .invalidMeasurement)
    }

    // MARK: Indoor rides (decision D1: 25 km/h outdoors or 150 W indoors)

    @Test("Only an indoor bike's own distance is left out of scoring")
    func indoorBikeDistanceIsNeverScored() {
        #expect(ActivityScoring.scoredDistance(15_300, activity: .cycling, isIndoor: true) == nil)
        #expect(ActivityScoring.scoredDistance(15_300, activity: .cycling, isIndoor: false) == 15_300)
        #expect(ActivityScoring.scoredDistance(nil, activity: .cycling, isIndoor: false) == nil)
        // A treadmill, a pool and a rower have one reference pace wherever they are.
        for activity in ActivityType.allCases where activity != .cycling {
            #expect(ActivityScoring.scoredDistance(5_000, activity: activity, isIndoor: true) == 5_000, "\(activity)")
        }
    }

    @Test("A 15-minute indoor ride earns what its effort earns, whatever distance the bike claims")
    func indoorRideScoresFromEffort() throws {
        let seconds = 900.0
        func ride(indoor: Bool, metres: Double?, watts: Double? = nil, heartRate: Double? = 145) throws -> ActivityScore {
            try score(ActivityEvidence(
                activity: .cycling, source: .health, activeSeconds: seconds, elapsedSeconds: seconds,
                distanceMetres: ActivityScoring.scoredDistance(metres, activity: .cycling, isIndoor: indoor),
                averageWatts: watts,
                heartRateSegments: heartRate.map { [.init(beatsPerMinute: $0, duration: seconds)] },
                heartRateReference: .init(maximumHeartRate: 190, restingHeartRate: 60)))
        }
        // The reported ride, 18 October 2026: 61 km/h priced as if on a road.
        #expect(try ride(indoor: false, metres: 15_300).baseXP > 11_000)
        let indoor = try ride(indoor: true, metres: 15_300)
        #expect(indoor.method == .heartRateFallback)
        #expect(try indoor == ride(indoor: true, metres: nil))
        #expect(indoor.baseXP < 3_000)
        // D1's own indoor reference: 150 W pays 140 a minute.
        let powered = try ride(indoor: true, metres: 15_300, watts: 150)
        #expect(powered.method == .performancePower && abs(powered.baseXP - 2_100) < 1e-9)
        #expect(try ride(indoor: true, metres: 15_300, heartRate: nil).method == .durationEstimate)
    }
}
