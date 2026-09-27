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

    @Test func wireKeysAreExactlyTheD6Summary() throws {
        let object = try JSONSerialization.jsonObject(with: APIJSONCoding.encode(submission())) as! [String: Any]
        #expect(Set(object.keys) == Set(HealthActivities.keys))
        #expect(!HealthActivities.keys.contains { $0.lowercased().contains("sample") || $0.lowercased().contains("segment") })
    }
}
