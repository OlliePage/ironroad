import Foundation
import GRDB
import IronroadCore

/// How many seconds apart two devices' copies of one outing may start, and may
/// end. This is the one place the 2 seconds are written. Anything that has to
/// know an outing by its times asks `sameOuting` or `withinSameOutingSeconds`.
let sameOutingSeconds: Double = 2

/// Whether two starts, or two ends, are near enough to be one outing's.
func withinSameOutingSeconds(_ one: Date, _ other: Date) -> Bool {
    abs(one.timeIntervalSince(other)) <= sameOutingSeconds
}

/// The ID this player's outing is already recorded under, when what a device
/// sends may be another copy of it. Apple does not promise that a run saved on
/// the Watch has the same ID on the iPhone, so a copy under an ID the server
/// does not know is recognised by its kind, its times and its distance.
///
/// - The distance is there for corrections: 50 km typed into Health, deleted
///   and typed again as 5 km with the same times, is a new outing. A copy that
///   Health itself made carries the same distance. One with none could be either.
/// - An outing deleted from the Log is found too, so that another device's copy
///   does not bring it back.
/// - If several match, one still in the Log comes first, then the first to
///   arrive.
///
/// Shared across this module: recording and the visitor ask it, and
/// achievements need the same answer (`SQLiteDiaryStore`).
func sameOuting(activity: ActivityType, start: Date, end: Date, distanceMetres: Double?,
                for user: UserID, in db: Database) throws -> String? {
    let start = start.timeIntervalSince1970, end = end.timeIntervalSince1970
    return try Row.fetchAll(db, sql: """
        SELECT record.record_id, record.distance_metres FROM activity_record record
        WHERE record.user_id = ? AND record.activity_type = ? AND record.source = ?
          AND record.window_start BETWEEN ? AND ? AND record.window_end BETWEEN ? AND ?
        ORDER BY \(activityIsDeletedSQL("record")), record.recorded_at, record.record_id
        """, arguments: [user.rawValue, activity.rawValue, ActivitySource.health.rawValue,
                         start - sameOutingSeconds, start + sameOutingSeconds,
                         end - sameOutingSeconds, end + sameOutingSeconds])
        .first { distancesAgree($0["distance_metres"], distanceMetres) }?["record_id"]
}

/// The 5 per cent that also matches Hevy's record of an outing with Health's
/// (D4). A distance of nothing is no distance, as it is there.
private func distancesAgree(_ one: Double?, _ other: Double?) -> Bool {
    guard let one, let other, one > 0, other > 0 else { return true }
    return abs(one - other) <= ActivityMatching.Rules.v1.figureTolerance * max(one, other)
}
