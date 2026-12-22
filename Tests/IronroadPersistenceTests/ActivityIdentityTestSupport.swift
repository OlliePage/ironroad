import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

/// Shared fixtures for `ActivityIdentityTests`, `ActivitySettlementTests` and
/// `ActivityAnswerRouteTests` (stages 4's Tasks 3–7): one Hevy row and one
/// Health workout, close enough in time and figures to be a sure match under
/// `ActivityMatching.Rules.v1`.
let t0 = Date(timeIntervalSince1970: 86_400 * 20_350 + 9.5 * 3600)

func hevyRow(_ index: Int = 4, activity: ActivityType = .rowing, active: Double? = 300, metres: Double? = 1000) -> ActivityAwardRequest {
    ActivityAwardRequest(record: ActivityRecord(
        recordID: "hevy-w-\(index)", source: .hevy, sourceWorkoutID: "w", activity: activity,
        windowStart: t0, windowEnd: t0.addingTimeInterval(5400), windowIsExact: false, occurredAt: t0.addingTimeInterval(5400),
        activeSeconds: active, elapsedSeconds: nil, distanceMetres: metres, averageWatts: nil), rulesVersion: 6)
}

func healthRow(_ id: String = "health-a", activity: ActivityType = .rowing, start: Double = 3000, active: Double? = 305, metres: Double? = 990,
              watts: Double? = nil, sourceWorkoutID: String? = nil, duration: Double = 320) -> ActivityAwardRequest {
    ActivityAwardRequest(record: ActivityRecord(
        recordID: id, source: .health, sourceWorkoutID: sourceWorkoutID ?? id, activity: activity,
        windowStart: t0.addingTimeInterval(start), windowEnd: t0.addingTimeInterval(start + duration), windowIsExact: true,
        occurredAt: t0.addingTimeInterval(start + duration), activeSeconds: active, elapsedSeconds: duration,
        distanceMetres: metres, averageWatts: watts), rulesVersion: 6)
}

@discardableResult
func arrive(_ request: ActivityAwardRequest, _ database: IronroadDatabase, randomEvents: RandomEventRules? = nil,
           mixingEnabled: Bool = false,
           bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil }) throws -> ActivityResolution {
    let settlementRules = HealthSessionRewardRules(
        clueScrollRules: .default,
        randomEventsEnabled: randomEvents != nil,
        randomEventRules: randomEvents ?? .default,
        mixingEnabled: mixingEnabled
    )
    return try database.writer.write { db in
        let resolution = try resolveActivity(request, causeKey: "test:\(request.record.recordID)",
                                             recordedAt: request.record.occurredAt, settlementRules: settlementRules,
                                             bodyMassResolver: bodyMassResolver, in: db, for: .owner)
        if let anchor = resolution.replayAnchor {
            try performReplay(anchor: anchor, reason: .activityRevision, now: t0.addingTimeInterval(86_400), in: db, for: .owner,
                              bodyMassResolver: bodyMassResolver)
        }
        return resolution
    }
}

func state(_ database: IronroadDatabase) throws -> (activities: Int, paidIDs: Set<String>, base: [String: Double]) {
    try database.writer.read { db in
        (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!,
         Set(try String.fetchAll(db, sql: "SELECT DISTINCT workout_id FROM xp_event WHERE workout_id LIKE 'activity-%'")),
         try Row.fetchAll(db, sql: "SELECT skill, SUM(base_xp) AS b FROM activity_award_skill GROUP BY skill")
            .reduce(into: [:]) { $0[$1["skill"] as String] = $1["b"] as Double })
    }
}
