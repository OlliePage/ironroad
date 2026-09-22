import Foundation
import IronroadCore
import Testing
@testable import IronroadCalibration

private typealias Evidence = ActivityCandidate.Evidence

@Suite("Activity candidate scorer")
struct ActivityCandidateTests {
    private let anchorA = ActivityCandidate.Constants.anchorA
    private func anchorB() throws -> ActivityCandidate.Constants { try .anchorB() }

    private func row(activeSeconds: Double, distanceMetres: Double = 1000) -> Evidence {
        Evidence(activity: .rowing, source: .hevy, activeSeconds: activeSeconds, distanceMetres: distanceMetres)
    }

    // MARK: - Distance path invariants

    @Test func sameDistanceFasterNeverLosesXP() {
        let seconds: [Double] = [360, 300, 240, 200, 150]
        let baseXPs = seconds.map { ActivityCandidate.score(row(activeSeconds: $0), constants: anchorA).baseXP }
        for pair in zip(baseXPs, baseXPs.dropFirst()) {
            #expect(pair.1 >= pair.0, "faster pace must never pay less")
        }
        // 200s is already at the 1.5x speed-factor cap; 150s (faster still)
        // must plateau at exactly the same figure, not keep climbing.
        #expect(abs(baseXPs[3] - baseXPs[4]) < 0.0001)
        #expect(abs(baseXPs[1] - 875) < 0.0001, "the 19 September row itself: 5:00 at a 5:00 reference")
    }

    @Test func moreDistanceAtSamePaceEarnsMore() {
        let double = ActivityCandidate.score(row(activeSeconds: 600, distanceMetres: 2000), constants: anchorA)
        let single = ActivityCandidate.score(row(activeSeconds: 300, distanceMetres: 1000), constants: anchorA)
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
        let results = [noHeartRate, highHeartRate, lowHeartRate].map { ActivityCandidate.score($0, constants: anchorA) }
        for result in results {
            #expect(result.method == .performanceDistance)
            #expect(abs(result.baseXP - 875) < 0.0001)
        }
    }

    @Test func equalEvidenceAcrossSourcesScoresEqually() {
        let hevy = Evidence(activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: 1000)
        let health = Evidence(activity: .rowing, source: .health, activeSeconds: 300, distanceMetres: 1000)
        #expect(ActivityCandidate.score(hevy, constants: anchorA) == ActivityCandidate.score(health, constants: anchorA))
    }

    @Test func embeddedCardioUsesItsOwnEvidence() {
        let withoutEnclosingDuration = row(activeSeconds: 300)
        #expect(withoutEnclosingDuration.elapsedSeconds == nil)

        let withNinetyMinuteElapsed = Evidence(
            activity: .rowing, source: .hevy, activeSeconds: 300, elapsedSeconds: 90 * 60, distanceMetres: 1000
        )
        let a = ActivityCandidate.score(withoutEnclosingDuration, constants: anchorA)
        let b = ActivityCandidate.score(withNinetyMinuteElapsed, constants: anchorA)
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
            let result = ActivityCandidate.score(evidence, constants: anchorA)
            #expect(result.method == .invalid)
            #expect(result.baseXP == 0)
            #expect(result.skillShares.isEmpty)
        }
    }

    // MARK: - Duration estimate

    @Test func durationOnlyHasAnExplicitPolicy() {
        let tennis = Evidence(activity: .tennis, source: .health, elapsedSeconds: 3600)
        let tennisResult = ActivityCandidate.score(tennis, constants: anchorA)
        #expect(tennisResult.method == .durationEstimate)
        // 60 elapsed minutes x 0.28 active share = 16.8 minutes; MET 8.0 sits
        // in v5's band 3 (4 points); 4 x 35 x 16.8 x 0.5 discount = 1176.
        #expect(abs(tennisResult.baseXP - 1176) < 0.001)
        #expect(abs((tennisResult.skillShares[.conditioning] ?? 0) - 1176) < 0.001)

        let elliptical = Evidence(activity: .elliptical, source: .health, elapsedSeconds: 45 * 60)
        let ellipticalResult = ActivityCandidate.score(elliptical, constants: anchorA)
        #expect(ellipticalResult.method == .durationEstimate)
        // No active share for elliptical: all 45 elapsed minutes count. MET
        // 5.0 sits in band 1 (2 points); 2 x 35 x 45 x 0.5 discount = 1575.
        #expect(abs(ellipticalResult.baseXP - 1575) < 0.001)
        // 2700 scored seconds (45 min) exceeds the 600s conditioning ceiling.
        #expect(abs((ellipticalResult.skillShares[.endurance] ?? 0) - 1575) < 0.001)

        let noDuration = Evidence(activity: .tennis, source: .health)
        let noDurationResult = ActivityCandidate.score(noDuration, constants: anchorA)
        #expect(noDurationResult.method == .insufficientEvidence)
        #expect(noDurationResult.baseXP == 0)
    }

    // MARK: - Speed factor floor and cap

    @Test func slowPaceFloor() {
        let twentyMinutes = row(activeSeconds: 1200)
        let fortyMinutes = row(activeSeconds: 2400)
        let a = ActivityCandidate.score(twentyMinutes, constants: anchorA)
        let b = ActivityCandidate.score(fortyMinutes, constants: anchorA)
        #expect(a.speedFactor == 0.4)
        #expect(b.speedFactor == 0.4)
        // Both plateau at the floor: rate x 5 reference minutes x 0.4.
        #expect(abs(a.baseXP - 350) < 0.0001)
        #expect(abs(a.baseXP - b.baseXP) < 0.0001)
    }

    // MARK: - Skill split

    @Test func conditioningBoundaryAtTenMinutes() {
        let vRef = 500.0 / 150.0
        let sixHundred = ActivityCandidate.score(row(activeSeconds: 600, distanceMetres: vRef * 600), constants: anchorA)
        let sixOhOne = ActivityCandidate.score(row(activeSeconds: 601, distanceMetres: vRef * 601), constants: anchorA)
        #expect(sixHundred.skillShares[.conditioning] != nil)
        #expect(sixHundred.skillShares[.endurance] == nil)
        #expect(sixOhOne.skillShares[.endurance] != nil)
        #expect(sixOhOne.skillShares[.conditioning] == nil)
    }

    @Test func walksAndHikesAreAlwaysEndurance() {
        let walkVRef = 5.6 * 1000 / 3600
        let shortWalk = Evidence(activity: .walking, source: .health, activeSeconds: 60, distanceMetres: walkVRef * 60)
        let walkResult = ActivityCandidate.score(shortWalk, constants: anchorA)
        #expect(walkResult.skillShares[.endurance] != nil)
        #expect(walkResult.skillShares[.conditioning] == nil)

        let hikeVRef = 5.0 * 1000 / 3600
        let shortHike = Evidence(activity: .hiking, source: .health, activeSeconds: 60, distanceMetres: hikeVRef * 60)
        let hikeResult = ActivityCandidate.score(shortHike, constants: anchorA)
        #expect(hikeResult.skillShares[.endurance] != nil)
        #expect(hikeResult.skillShares[.conditioning] == nil)
    }

    // MARK: - Flexibility

    @Test func flexibilityCurve() {
        let minutes: [Double] = [30, 60, 75, 90, 120]
        let expected: [Double] = [2040, 4080, 4590, 5100, 5100]
        for (m, expectedXP) in zip(minutes, expected) {
            let evidence = Evidence(activity: .yoga, source: .health, activeSeconds: m * 60)
            let result = ActivityCandidate.score(evidence, constants: anchorA)
            #expect(result.method == .flexibilityMinutes)
            #expect(abs(result.baseXP - expectedXP) < 0.0001, "\(m) minutes")
            #expect(abs((result.skillShares[.flexibility] ?? 0) - expectedXP) < 0.0001)
        }

        let pilates = Evidence(activity: .pilates, source: .health, activeSeconds: 60 * 60)
        let pilatesResult = ActivityCandidate.score(pilates, constants: anchorA)
        #expect(abs((pilatesResult.skillShares[.core] ?? 0) - 2040) < 0.0001)
        #expect(abs((pilatesResult.skillShares[.flexibility] ?? 0) - 2040) < 0.0001)
    }

    // MARK: - Unknown and unsupported

    @Test func unknownActivityIsUnsupported() {
        let evidence = Evidence(activity: .unknown("paddleboarding"), source: .health, activeSeconds: 600)
        let result = ActivityCandidate.score(evidence, constants: anchorA)
        #expect(result.method == .unsupported)
        #expect(result.baseXP == 0)
    }

    // MARK: - The 19 September row under both anchors

    @Test func nineteenSeptemberRow() throws {
        let evidence = row(activeSeconds: 300)
        let underA = ActivityCandidate.score(evidence, constants: anchorA)
        #expect(underA.method == .performanceDistance)
        #expect(abs(underA.baseXP - 875) < 0.0001)
        #expect(abs((underA.skillShares[.conditioning] ?? 0) - 875) < 0.0001)
        for muscle: Skill in [.back, .hamstrings, .core] {
            #expect(abs((underA.skillShares[muscle] ?? 0) - 288.75) < 0.0001, "\(muscle)")
        }

        let constantsB = try anchorB()
        let underB = ActivityCandidate.score(evidence, constants: constantsB)
        #expect(underB.method == .performanceDistance)
        #expect(abs(underB.baseXP - constantsB.referenceMinuteBaseXP * 5) < 0.0001)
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
