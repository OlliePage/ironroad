import Foundation
import Testing
@testable import IronroadCore

private let now = Date(timeIntervalSince1970: 1_758_300_000)
private let uuid = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

private func submission(
    id: String = "health-\(uuid)", start: Date = now.addingTimeInterval(-1800), end: Date = now.addingTimeInterval(-600),
    active: Double? = 1200, distance: Double? = 4000, method: ActivityScoreMethod = .performanceDistance,
    heartRate: Double? = nil, version: Int = 6, revision: Int = 1
) -> HealthActivitySubmission {
    HealthActivitySubmission(submissionID: id, workoutUUID: uuid, sourceRevision: revision, activity: .running,
                             startedAt: start, endedAt: end, activeSeconds: active, distanceMetres: distance,
                             averageWatts: nil, method: method, heartRateBaseXP: heartRate, formulaVersion: version)
}

@Suite("Health activity wire contract")
struct HealthActivitiesTests {

    @Test func aValidSummaryBecomesAnExactWindowRecord() throws {
        let record = try HealthActivities.validate(submission(), now: now)
        #expect(record.recordID == "health-\(uuid)" && record.source == .health)
        #expect(record.windowIsExact && record.occurredAt == now.addingTimeInterval(-600))
        #expect(record.elapsedSeconds == 1200 && record.activeSeconds == 1200 && record.distanceMetres == 4000)
    }

    @Test func refusals() {
        let cases: [(HealthActivitySubmission, HealthActivityValidationError)] = [
            (submission(id: "derived-\(uuid)"), .malformedID),
            (submission(id: "health-\(uuid.uppercased())"), .malformedID),
            (submission(start: now, end: now.addingTimeInterval(-1)), .invalidInterval),
            (submission(active: 5000), .invalidInterval),
            (submission(start: now, end: now.addingTimeInterval(301)), .occurredInTheFuture),
            (submission(distance: -1), .invalidMeasurement),
            (submission(heartRate: 100), .heartRateFigureWithoutHeartRateMethod),
            (submission(method: .heartRateFallback), .missingHeartRateFigure),
            (submission(version: 5), .unsupportedFormulaVersion),
            (submission(revision: 0), .unsupportedRevision),
        ]
        for (value, expected) in cases {
            #expect(throws: expected) { try HealthActivities.validate(value, now: now) }
        }
    }

    /// The wire keeps start and end to the millisecond and active time in
    /// full, so an outing with no pauses can read a fraction of a millisecond
    /// longer than its own window. Every one of them is a real outing.
    @Test func anUnpausedOutingSurvivesTheWiresMilliseconds() throws {
        var refused = 0
        for startStep in 0..<10 {
            for endStep in 0..<10 {
                let start = now.addingTimeInterval(-3_600 + Double(startStep) / 10_000)
                let end = now.addingTimeInterval(-1_800 + Double(endStep) / 10_000)
                let sent = submission(start: start, end: end, active: end.timeIntervalSince(start))
                let received = try APIJSONCoding.decode(HealthActivitySubmission.self, from: APIJSONCoding.encode(sent))
                guard let record = try? HealthActivities.validate(received, now: now) else { refused += 1; continue }
                let active = try #require(record.activeSeconds), elapsed = try #require(record.elapsedSeconds)
                #expect(active <= elapsed && abs(active - 1_800) < 0.002)
                #expect(try ActivityScoring.score(record.evidence(), version: .v6).method == .performanceDistance)
            }
        }
        #expect(refused == 0)
    }

    @Test func activeTimeUpToASecondOverIsCutBackToTheWindow() throws {
        func active(_ seconds: Double) throws -> Double? {
            try HealthActivities.validate(submission(active: seconds), now: now).activeSeconds
        }
        #expect(try active(900) == 900)
        #expect(try active(1_200) == 1_200)
        #expect(try active(1_200.0004) == 1_200)
        #expect(try active(1_201) == 1_200)
        for seconds in [1_201.001, 1_260, 5_000] {
            #expect(throws: HealthActivityValidationError.invalidInterval) { try active(seconds) }
        }
    }

    /// The allowance forgives a rounding; it never pays for time outside the
    /// window, by any method that reads active time.
    @Test func theExtraSecondNeverEarnsXP() throws {
        for (distance, method) in [(4_000.0, ActivityScoreMethod.performanceDistance), (nil, .durationEstimate)] {
            let scores = try [1_200.0, 1_201].map { active in
                try ActivityScoring.score(
                    HealthActivities.validate(submission(active: active, distance: distance, method: method), now: now).evidence(),
                    version: .v6)
            }
            #expect(scores[0].method == method && scores[0].baseXP > 0)
            #expect(scores[1] == scores[0])
        }
    }

    @Test func wireKeysAreExactlyTheD6Summary() throws {
        let object = try JSONSerialization.jsonObject(with: APIJSONCoding.encode(submission())) as! [String: Any]
        #expect(Set(object.keys) == Set(HealthActivities.keys))
        #expect(!HealthActivities.keys.contains { $0.lowercased().contains("sample") || $0.lowercased().contains("segment") })
    }
}
