import Foundation
import IronroadCore
import Testing
@testable import IronroadCalibration

/// The report Ollie signed off on 22 September 2026 was produced by the
/// calibration candidate. Core's scorer is what will ship. This suite
/// fails if the two ever disagree on a fixture from that report.
@Suite("Core activity scoring matches the signed-off calibration")
struct ActivityScoringMatchesSignOffTests {

    private struct Fixture {
        let name: String
        let activity: ActivityType
        let active: Double?
        let elapsed: Double?
        let distance: Double?
        let watts: Double?
        let segments: [CardioXP.HeartRateSegment]?
        let reference: CardioXP.HeartRateReference?

        init(
            _ name: String, _ activity: ActivityType, active: Double? = nil, elapsed: Double? = nil,
            distance: Double? = nil, watts: Double? = nil,
            segments: [CardioXP.HeartRateSegment]? = nil, reference: CardioXP.HeartRateReference? = nil
        ) {
            self.name = name
            self.activity = activity
            self.active = active
            self.elapsed = elapsed
            self.distance = distance
            self.watts = watts
            self.segments = segments
            self.reference = reference
        }
    }

    private static let heartRate = [CardioXP.HeartRateSegment(beatsPerMinute: 150, duration: 3600)]
    private static let reference = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 60)

    private static let fixtures: [Fixture] = [
        Fixture("row 1,000 m 6:00", .rowing, active: 360, distance: 1000),
        Fixture("row 1,000 m 5:00", .rowing, active: 300, distance: 1000),
        Fixture("row 1,000 m 4:00", .rowing, active: 240, distance: 1000),
        Fixture("row 1,000 m 3:20", .rowing, active: 200, distance: 1000),
        Fixture("row 1,000 m 2:30", .rowing, active: 150, distance: 1000),
        Fixture("row 2,000 m 10:00", .rowing, active: 600, distance: 2000),
        Fixture("run 5 km 30:00", .running, active: 1800, distance: 5000),
        Fixture("run 5 km 25:00", .running, active: 1500, distance: 5000),
        Fixture("swim 1 km 20:00", .swimming, active: 1200, distance: 1000),
        Fixture("swim 1 km 16:40", .swimming, active: 1000, distance: 1000),
        Fixture("walk 5 km 53:34", .walking, active: 3214, distance: 5000),
        Fixture("hike 10 km 2:00:00", .hiking, active: 7200, distance: 10000),
        Fixture("ride 40 min 150 W", .cycling, active: 2400, watts: 150),
        Fixture("ride 40 min 225 W", .cycling, active: 2400, watts: 225),
        Fixture("tennis 60 min heart rate", .tennis, active: 3600, segments: heartRate, reference: reference),
        Fixture("tennis 60 min duration only", .tennis, elapsed: 3600),
        Fixture("badminton 90 min elapsed", .badminton, elapsed: 5400),
        Fixture("golf 4 h elapsed", .golf, elapsed: 14400),
        Fixture("elliptical 45 min", .elliptical, elapsed: 2700),
        Fixture("HIIT 30 min", .intervals, elapsed: 1800),
        Fixture("yoga 45 min", .yoga, active: 2700),
        Fixture("Pilates 60 min", .pilates, active: 3600),
        Fixture("stretching 6 min", .stretching, active: 360),
        Fixture("negative distance", .rowing, active: 300, distance: -1),
    ]

    private static func candidateType(_ type: ActivityType) -> ActivityCandidate.ActivityType {
        switch type {
        case .rowing: .rowing
        case .running: .running
        case .walking: .walking
        case .hiking: .hiking
        case .swimming: .swimming
        case .cycling: .cycling
        case .elliptical: .elliptical
        case .stairClimbing: .stairClimbing
        case .intervals: .intervals
        case .crossTraining: .crossTraining
        case .mixedCardio: .mixedCardio
        case .jumpRope: .jumpRope
        case .tennis: .tennis
        case .badminton: .badminton
        case .golf: .golf
        case .pilates: .pilates
        // It is paid as yoga is, and the sign-off has no name for it.
        case .yoga, .stretching: .yoga
        }
    }

    private static func coreMethod(_ method: ActivityCandidate.Method) -> ActivityScoreMethod? {
        switch method {
        case .performanceDistance: .performanceDistance
        case .performancePower: .performancePower
        case .heartRateFallback: .heartRateFallback
        case .durationEstimate: .durationEstimate
        case .flexibilityMinutes: .flexibilityMinutes
        case .insufficientEvidence: .insufficientEvidence
        case .invalid: .invalid
        case .unsupported: nil
        }
    }

    @Test(arguments: fixtures.indices)
    func coreMatchesCandidate(index: Int) throws {
        let fixture = Self.fixtures[index]
        let core = try ActivityScoring.score(
            ActivityEvidence(
                activity: fixture.activity, source: .health,
                activeSeconds: fixture.active, elapsedSeconds: fixture.elapsed,
                distanceMetres: fixture.distance, averageWatts: fixture.watts,
                heartRateSegments: fixture.segments, heartRateReference: fixture.reference
            ),
            version: .v6
        )
        let candidate = ActivityCandidate.score(
            ActivityCandidate.Evidence(
                activity: Self.candidateType(fixture.activity), source: .health,
                activeSeconds: fixture.active, elapsedSeconds: fixture.elapsed,
                distanceMetres: fixture.distance, averageWatts: fixture.watts,
                heartRateSegments: fixture.segments, heartRateReference: fixture.reference
            ),
            constants: .candidate
        )
        #expect(core.method == Self.coreMethod(candidate.method), "\(fixture.name): method")
        #expect(abs(core.baseXP - candidate.baseXP) < 1e-9, "\(fixture.name): \(core.baseXP) vs \(candidate.baseXP)")
        #expect(Set(core.skillShares.keys) == Set(candidate.skillShares.keys), "\(fixture.name): skills")
        for (skill, share) in candidate.skillShares {
            #expect(abs((core.skillShares[skill] ?? .nan) - share) < 1e-9, "\(fixture.name): \(skill)")
        }
    }
}
