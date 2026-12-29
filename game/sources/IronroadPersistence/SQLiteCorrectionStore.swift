import Foundation
import GRDB
import IronroadCore
import IronroadServer

func existingCorrectionRun(causeKey: String, cause: CorrectionCause, sourceWorkoutID: String?,
                           in db: Database, for user: UserID) throws -> Int64? {
    guard let row = try Row.fetchOne(db, sql: "SELECT cause, source_workout_id, projection_run_id FROM correction_event WHERE user_id = ? AND cause_key = ?",
                                    arguments: [user.rawValue, causeKey]) else { return nil }
    guard (row["cause"] as String) == cause.rawValue,
          (row["source_workout_id"] as String?) == sourceWorkoutID else { throw ProjectionOperationError.operationConflict }
    return row["projection_run_id"]
}

/// Called in the same writer transaction as the source revision, projection,
/// audit and applied marker. The original workout receipt is never updated.
func recordCorrection(cause: CorrectionCause, causeKey: String, sourceWorkoutID: String?,
                      occurredAt: Date, finalizedAt: Date, runID: Int64,
                      before: [SkillTotals], after: [SkillTotals], deliveryCreationEnabled: Bool,
                      in db: Database, for user: UserID) throws {
    let beforeBySkill = Dictionary(uniqueKeysWithValues: before.map { ($0.skill, $0) })
    let afterBySkill = Dictionary(uniqueKeysWithValues: after.map { ($0.skill, $0) })
    let changes = Skill.allCases.compactMap { skill -> WorkoutOutcomeSkillProgression? in
        let previous = beforeBySkill[skill] ?? .init(skill: skill, earned: 0, granted: 0)
        let current = afterBySkill[skill] ?? .init(skill: skill, earned: 0, granted: 0)
        guard previous.level != current.level else { return nil }
        return .init(skill: skill, totalXPBefore: previous.total, totalXPAfter: current.total,
                     levelBefore: previous.level, levelAfter: current.level)
    }
    guard !changes.isEmpty else { return }
    let presentation = try CorrectionContentV1.make(cause: cause, skills: changes)
    var eventID: String
    repeat {
        eventID = "evt_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    } while try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM game_event WHERE event_id = ?) OR EXISTS (SELECT 1 FROM correction_event WHERE event_id = ?)", arguments: [eventID, eventID]) ?? false
    _ = try CorrectionOutcomePayload(id: eventID, cause: cause, sourceWorkoutID: sourceWorkoutID,
        occurredAt: occurredAt, finalizedAt: finalizedAt, skills: changes, presentation: presentation, seenAt: nil).validated()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    try db.execute(sql: """
        INSERT INTO correction_event (user_id, event_id, schema_version, cause, cause_key, projection_run_id,
            source_workout_id, occurred_at, finalized_at, skills_json, presentation_json)
        VALUES (?, ?, 1, ?, ?, ?, ?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, eventID, cause.rawValue, causeKey, runID, sourceWorkoutID,
                          occurredAt.timeIntervalSince1970, finalizedAt.timeIntervalSince1970,
                          String(decoding: try encoder.encode(changes), as: UTF8.self),
                          String(decoding: try encoder.encode(presentation), as: UTF8.self)])
    // The inbox always records the correction. Existing level-notification
    // preferences and the release gate control alert intent creation only.
    let levelNotifications = try Bool.fetchOne(db, sql: "SELECT level_ups FROM notification_preference WHERE user_id = ? AND singleton_id = 1", arguments: [user.rawValue]) ?? NotificationPreferenceSet.defaults.levelUps
    guard deliveryCreationEnabled, levelNotifications else { return }
    let registrations = try Row.fetchAll(db, sql: "SELECT installation_id, platform, revision FROM device_push_registration WHERE user_id = ? AND enabled = 1 ORDER BY installation_id, platform", arguments: [user.rawValue])
    for registration in registrations {
        try db.execute(sql: """
            INSERT INTO correction_push_delivery (user_id, delivery_id, event_id, installation_id, platform,
                registration_revision, apns_id, collapse_id, state, attempts, created_at, due_at, expires_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pending', 0, ?, ?, ?)
            """, arguments: [user.rawValue, UUID().uuidString.lowercased(), eventID,
                              registration["installation_id"] as String, registration["platform"] as String,
                              registration["revision"] as Int, UUID().uuidString.lowercased(), eventID,
                              finalizedAt.timeIntervalSince1970, finalizedAt.timeIntervalSince1970,
                              finalizedAt.addingTimeInterval(86_400).timeIntervalSince1970])
    }
}

func readStoredCorrection(eventID: String, for user: UserID, from db: Database) throws -> CorrectionOutcomePayload? {
    guard let row = try Row.fetchOne(db, sql: "SELECT * FROM correction_event WHERE user_id = ? AND event_id = ?", arguments: [user.rawValue, eventID]) else { return nil }
    do {
        guard let cause = CorrectionCause(rawValue: row["cause"]) else { throw WorkoutOutcomeStoreError.corruption }
        let skillsJSON: String = row["skills_json"]
        let presentationJSON: String = row["presentation_json"]
        return try CorrectionOutcomePayload(schemaVersion: row["schema_version"], id: row["event_id"], cause: cause,
            sourceWorkoutID: row["source_workout_id"], occurredAt: Date(timeIntervalSince1970: row["occurred_at"]),
            finalizedAt: Date(timeIntervalSince1970: row["finalized_at"]),
            skills: JSONDecoder().decode([WorkoutOutcomeSkillProgression].self, from: Data(skillsJSON.utf8)),
            presentation: JSONDecoder().decode(WorkoutOutcomePresentationPayload.self, from: Data(presentationJSON.utf8)),
            seenAt: (row["seen_at"] as Double?).map(Date.init(timeIntervalSince1970:))).validated()
    } catch { throw WorkoutOutcomeStoreError.corruption }
}
