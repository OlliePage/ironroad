import Foundation
import IronroadCore
import Testing
@testable import IronroadCalibration

private typealias Evidence = ActivityCandidate.Evidence

@Suite("Activity candidate scorer")
struct ActivityCandidateTests {
    private let candidate = ActivityCandidate.Constants.candidate

    private func row(activeSeconds: Double, distanceMetres: Double = 1000) -> Evidence {
        Evidence(activity: .rowing, source: .hevy, activeSeconds: activeSeconds, distanceMetres: distanceMetres)
    }

    // MARK: - Distance path invariants

    @Test func sameDistanceFasterNeverLosesXP() {
        let seconds: [Double] = [360, 300, 240, 200, 150]
        let baseXPs = seconds.map { ActivityCandidate.score(row(activeSeconds: $0), constants: candidate).baseXP }
        for pair in zip(baseXPs, baseXPs.dropFirst()) {
            #expect(pair.1 >= pair.0, "faster pace must never pay less")
        }
        // 200s is already at the 1.5x speed-factor cap; 150s (faster still)
        // must plateau at exactly the same figure, not keep climbing.
        #expect(abs(baseXPs[3] - baseXPs[4]) < 0.0001)
        // Rowing's rate is 140 (MET 7.5 -> band 3 -> 4 points x 35); the 19
        // September row is exactly 5 reference minutes: 140 x 5 = 700.
        #expect(abs(baseXPs[1] - 700) < 0.0001, "the 19 September row itself: 5:00 at a 5:00 reference")
    }

    @Test func moreDistanceAtSamePaceEarnsMore() {
        let double = ActivityCandidate.score(row(activeSeconds: 600, distanceMetres: 2000), constants: candidate)
        let single = ActivityCandidate.score(row(activeSeconds: 300, distanceMetres: 1000), constants: candidate)
        #expect(abs(double.baseXP - single.baseXP * 2) < 0.0001)
    }

    @Test func performanceCreditSurvivesLowerHeartRate() {
        let reference = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 60)
        let noHeartRate = row(activeSeconds: 300)
        let highHeartRate = Evidence(
            activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: 1000,
            heartRateSegments: [CardioXP.HeartRateSegment(beatsPerMinute: 180, duration: 300)],
            heartRateReference: reference
        )
        let lowHeartRate = Evidence(
            activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: 1000,
            heartRateSegments: [CardioXP.HeartRateSegment(beatsPerMinute: 100, duration: 300)],
            heartRateReference: reference
        )
        let results = [noHeartRate, highHeartRate, lowHeartRate].map { ActivityCandidate.score($0, constants: candidate) }
        for result in results {
            #expect(result.method == .performanceDistance)
            #expect(abs(result.baseXP - 700) < 0.0001)
        }
    }

    @Test func equalEvidenceAcrossSourcesScoresEqually() {
        let hevy = Evidence(activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: 1000)
        let health = Evidence(activity: .rowing, source: .health, activeSeconds: 300, distanceMetres: 1000)
        #expect(ActivityCandidate.score(hevy, constants: candidate) == ActivityCandidate.score(health, constants: candidate))
    }

    @Test func embeddedCardioUsesItsOwnEvidence() {
        let withoutEnclosingDuration = row(activeSeconds: 300)
        #expect(withoutEnclosingDuration.elapsedSeconds == nil)

        let withNinetyMinuteElapsed = Evidence(
            activity: .rowing, source: .hevy, activeSeconds: 300, elapsedSeconds: 90 * 60, distanceMetres: 1000
        )
        let a = ActivityCandidate.score(withoutEnclosingDuration, constants: candidate)
        let b = ActivityCandidate.score(withNinetyMinuteElapsed, constants: candidate)
        #expect(a.baseXP == b.baseXP)
        #expect(a.method == b.method)
    }

    // MARK: - Validation

    @Test func invalidRecordsNeverScore() {
        let cases: [Evidence] = [
            Evidence(activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: -100),
            Evidence(activity: .rowing, source: .hevy, activeSeconds: .nan, distanceMetres: 1000),
            Evidence(activity: .rowing, source: .hevy, activeSeconds: 0, distanceMetres: 1000),
            Evidence(activity: .rowing, source: .hevy, distanceMetres: 1000),
            Evidence(activity: .rowing, source: .hevy, activeSeconds: 400, elapsedSeconds: 300, distanceMetres: 1000)
        ]
        for evidence in cases {
            let result = ActivityCandidate.score(evidence, constants: candidate)
            #expect(result.method == .invalid)
            #expect(result.baseXP == 0)
            #expect(result.skillShares.isEmpty)
        }
    }

    // MARK: - Duration estimate

    @Test func durationOnlyHasAnExplicitPolicy() {
        let tennis = Evidence(activity: .tennis, source: .health, elapsedSeconds: 3600)
        let tennisResult = ActivityCandidate.score(tennis, constants: candidate)
        #expect(tennisResult.method == .durationEstimate)
        // All 60 elapsed minutes count, with no playing-time share; MET 8.0
        // sits in v5's band 3 (4 points); 4 x 35 x 60 x 0.5 discount = 4200.
        #expect(abs(tennisResult.baseXP - 4200) < 0.001)
        #expect(abs((tennisResult.skillShares[.conditioning] ?? 0) - 4200) < 0.001)

        let elliptical = Evidence(activity: .elliptical, source: .health, elapsedSeconds: 45 * 60)
        let ellipticalResult = ActivityCandidate.score(elliptical, constants: candidate)
        #expect(ellipticalResult.method == .durationEstimate)
        // No active share for elliptical: all 45 elapsed minutes count. MET
        // 5.0 sits in band 1 (2 points); 2 x 35 x 45 x 0.5 discount = 1575.
        #expect(abs(ellipticalResult.baseXP - 1575) < 0.001)
        // 2700 scored seconds (45 min) exceeds the 600s conditioning ceiling.
        #expect(abs((ellipticalResult.skillShares[.endurance] ?? 0) - 1575) < 0.001)

        let noDuration = Evidence(activity: .tennis, source: .health)
        let noDurationResult = ActivityCandidate.score(noDuration, constants: candidate)
        #expect(noDurationResult.method == .insufficientEvidence)
        #expect(noDurationResult.baseXP == 0)
    }

    // MARK: - Speed factor floor and cap

    @Test func slowPaceFloor() {
        let twentyMinutes = row(activeSeconds: 1200)
        let fortyMinutes = row(activeSeconds: 2400)
        let a = ActivityCandidate.score(twentyMinutes, constants: candidate)
        let b = ActivityCandidate.score(fortyMinutes, constants: candidate)
        #expect(a.speedFactor == 0.4)
        #expect(b.speedFactor == 0.4)
        // Both plateau at the floor: rowing's rate (140) x 5 reference
        // minutes x 0.4 = 280.
        #expect(abs(a.baseXP - 280) < 0.0001)
        #expect(abs(a.baseXP - b.baseXP) < 0.0001)
    }

    // MARK: - Skill split

    @Test func conditioningBoundaryAtTenMinutes() {
        let vRef = 500.0 / 150.0
        let sixHundred = ActivityCandidate.score(row(activeSeconds: 600, distanceMetres: vRef * 600), constants: candidate)
        let sixOhOne = ActivityCandidate.score(row(activeSeconds: 601, distanceMetres: vRef * 601), constants: candidate)
        #expect(sixHundred.skillShares[.conditioning] != nil)
        #expect(sixHundred.skillShares[.endurance] == nil)
        #expect(sixOhOne.skillShares[.endurance] != nil)
        #expect(sixOhOne.skillShares[.conditioning] == nil)
    }

    @Test func walksAndHikesAreAlwaysEndurance() {
        let walkVRef = 5.6 * 1000 / 3600
        let shortWalk = Evidence(activity: .walking, source: .health, activeSeconds: 60, distanceMetres: walkVRef * 60)
        let walkResult = ActivityCandidate.score(shortWalk, constants: candidate)
        #expect(walkResult.skillShares[.endurance] != nil)
        #expect(walkResult.skillShares[.conditioning] == nil)

        let hikeVRef = 5.0 * 1000 / 3600
        let shortHike = Evidence(activity: .hiking, source: .health, activeSeconds: 60, distanceMetres: hikeVRef * 60)
        let hikeResult = ActivityCandidate.score(shortHike, constants: candidate)
        #expect(hikeResult.skillShares[.endurance] != nil)
        #expect(hikeResult.skillShares[.conditioning] == nil)
    }

    // MARK: - Flexibility

    @Test func flexibilityCurve() {
        let minutes: [Double] = [30, 60, 75, 90, 120]
        let expected: [Double] = [2040, 4080, 4590, 5100, 5100]
        for (m, expectedXP) in zip(minutes, expected) {
            let evidence = Evidence(activity: .yoga, source: .health, activeSeconds: m * 60)
            let result = ActivityCandidate.score(evidence, constants: candidate)
            #expect(result.method == .flexibilityMinutes)
            #expect(abs(result.baseXP - expectedXP) < 0.0001, "\(m) minutes")
            #expect(abs((result.skillShares[.flexibility] ?? 0) - expectedXP) < 0.0001)
        }

        let pilates = Evidence(activity: .pilates, source: .health, activeSeconds: 60 * 60)
        let pilatesResult = ActivityCandidate.score(pilates, constants: candidate)
        #expect(abs((pilatesResult.skillShares[.core] ?? 0) - 2040) < 0.0001)
        #expect(abs((pilatesResult.skillShares[.flexibility] ?? 0) - 2040) < 0.0001)
    }

    // MARK: - Unknown and unsupported

    @Test func unknownActivityIsUnsupported() {
        let evidence = Evidence(activity: .unknown("paddleboarding"), source: .health, activeSeconds: 600)
        let result = ActivityCandidate.score(evidence, constants: candidate)
        #expect(result.method == .unsupported)
        #expect(result.baseXP == 0)
    }

    // MARK: - The 19 September row, intensity-weighted

    @Test func nineteenSeptemberRow() {
        // Rowing's MET at the reference pace is 7.5 (sources.md §7, code
        // 02072, "Rowing, stationary, 100 to 149 watts, vigorous effort"):
        // %HRR = (7.5 − 1) ÷ (10 − 1) × 100 = 72.22%, which sits in v5's
        // band 3 (70–79% of reserve, 4 points a minute); 4 × 35 = 140 base
        // XP a reference minute — rowing's rate. The 19 September row
        // (1,000 m in 5:00 at the 2:30/500 m reference) is exactly five
        // reference minutes: 140 × 5 = 700.
        let evidence = row(activeSeconds: 300)
        let result = ActivityCandidate.score(evidence, constants: candidate)
        #expect(result.method == .performanceDistance)
        #expect(abs(result.baseXP - 700) < 0.0001)
        #expect(abs((result.skillShares[.conditioning] ?? 0) - 700) < 0.0001)
        for muscle: Skill in [.back, .hamstrings, .core] {
            #expect(abs((result.skillShares[muscle] ?? 0) - 231.0) < 0.0001, "\(muscle)")
        }
    }

    // MARK: - Intensity weighting: the fix for the 22 September finding

    @Test func walkingEarnsLessThanRunningOverTheSameDistance() {
        // Walking's rate: MET 4.8 -> %HRR = 3.8/9*100 = 42.22% -> band 1 (2
        // points) -> 2 x 35 = 70 base XP a reference minute. 5 km at the
        // walking reference pace (5.6 km/h) takes exactly 5000 / (5.6*1000/
        // 3600) / 60 = 53.5714... reference minutes, so base XP = 70 x
        // 53.5714... = 3750.
        let walkVRef = 5.6 * 1000 / 3600
        let walk = Evidence(
            activity: .walking, source: .health, activeSeconds: 5000 / walkVRef, distanceMetres: 5000
        )
        let walkResult = ActivityCandidate.score(walk, constants: candidate)

        // Running's rate: MET 9.3 -> %HRR = 8.3/9*100 = 92.22% -> band 5 (6
        // points) -> 6 x 35 = 210 base XP a reference minute. 5 km at the
        // running reference pace (6:00/km) is exactly 30 reference minutes,
        // so base XP = 210 x 30 = 6300.
        let runVRef = 1000.0 / 360.0
        let run = Evidence(
            activity: .running, source: .health, activeSeconds: 5000 / runVRef, distanceMetres: 5000
        )
        let runResult = ActivityCandidate.score(run, constants: candidate)

        #expect(abs(walkResult.baseXP - 3750) < 0.001)
        #expect(abs(runResult.baseXP - 6300) < 0.001)
        #expect(walkResult.baseXP < runResult.baseXP, "a 5 km brisk walk must not out-earn a 5 km run any more")
    }

    @Test func referenceMinutePaysLikeTheHeartRatePathAtThatIntensity() throws {
        // For every distance/power activity, its reference-minute rate must
        // equal exactly what today's heart-rate scoring pays a minute at
        // that activity's own MET, converted through the same %HRR -> band
        // -> points path `CardioXP.pointsPerMinute` already uses. This is
        // the 22 September rule stated as an equality, not an inequality.
        func expectedRate(met: Double) -> Double {
            let percentHRR = min(max((met - 1) / (candidate.assumedMaximalMET - 1) * 100, 0), 100)
            let points = CardioXP.pointsPerMinute(atIntensityPercent: percentHRR, constants: candidate.hrPath)
            return points * candidate.hrPath.mepScale
        }

        let paceCases: [(ActivityCandidate.ActivityType, Double)] = [
            (.rowing, 7.5), (.running, 9.3), (.walking, 4.8), (.hiking, 6.0), (.swimming, 8.0), (.cycling, 10.0)
        ]
        for (type, met) in paceCases {
            let entry = try #require(candidate.registry[type])
            let rate = try #require(entry.referenceMinuteXP(constants: candidate))
            #expect(abs(rate - expectedRate(met: met)) < 0.0001, "\(type)")
        }

        let cyclingEntry = try #require(candidate.registry[.cycling])
        let cyclingPowerRate = try #require(cyclingEntry.referenceMinuteXPForPower(constants: candidate))
        #expect(abs(cyclingPowerRate - expectedRate(met: 8.0)) < 0.0001, "cycling power")
    }

    // MARK: - Decision 39's working set

    @Test func workingSetMatchesDecision39Definition() throws {
        let value = try ActivityCandidate.Constants.workingSetBaseXP()
        #expect(value > 0)
        // Decision 39's prose puts this working set at "about 885" XP. This
        // candidate computes it independently from the shipped v5 formula
        // (LiftingXP.calculate + WorkoutScoring's strength term) rather than
        // fitting the formula to that figure. It lands at roughly 946.6,
        // about 7% above the decision's illustrative number and inside the
        // 15% tolerance this test enforces — reported to the lead rather
        // than silently narrowed to match.
        let decision39Figure = 885.0
        let relativeDifference = abs(value - decision39Figure) / decision39Figure
        #expect(relativeDifference <= 0.15, "working set XP \(value) vs decision 39's ~885")
    }
}
