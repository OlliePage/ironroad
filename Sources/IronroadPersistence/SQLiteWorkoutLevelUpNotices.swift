import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Called only from the terminal workout writer, after its canonical facts and
/// receipt exist, within that same transaction. No later retry reprices copy.
/// The `skill` column holds the notice subject: a skill, or `fitness`.
/// `bests` is what the best of each, Power's too, had been before the workout,
/// kept beside the words, so that the receipt always tells a level climbed back
/// to from a new one.
func insertWorkoutLevelUpNotices(_ notices: [LevelUpNotificationPreview], bests: [LevelUpSubject: Int], finalizedAt: Date,
                                deliveryCreationEnabled: Bool,
                                deliveryIDGenerator: @Sendable () -> String,
                                apnsIDGenerator: @Sendable () -> UUID,
                                in db: Database, for user: UserID) throws {
    let registrations = deliveryCreationEnabled ? try Row.fetchAll(db, sql: """
        SELECT installation_id, platform, revision FROM device_push_registration
        WHERE user_id = ? AND enabled = 1 ORDER BY installation_id, platform
        """, arguments: [user.rawValue]) : []
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    // What the same result lost is said in each: a device may be handed only one of them.
    let progression = try notices.first.flatMap { try readStoredWorkoutOutcome(eventID: $0.eventID, for: user, from: db) }?.progression
    let lost = WorkoutOutcomePresenter.levelsLost(progression?.levelFalls ?? [])
    let mixedTitle = WorkoutOutcomePresenter.mixedTitle(progression)
    for notice in notices {
        let presentation = try WorkoutOutcomePresentationPayload(contentVersion: LevelUpNotificationContent.contentVersion,
            category: .levelUp, categoryIdentifier: .levelUp, title: mixedTitle ?? notice.title, body: notice.body + lost,
            iconToken: notice.subject.iconToken, actionIdentifier: .viewLevels, actionTitle: "View levels",
            route: .workoutOutcome).validated()
        try db.execute(sql: """
            INSERT INTO workout_level_up_notice (user_id, notification_id, event_id, skill,
                final_level, content_version, presentation_json) VALUES (?, ?, ?, ?, ?, ?, ?)
            """, arguments: [user.rawValue, notice.notificationID, notice.eventID, notice.subject.rawValue,
                              notice.finalLevel, presentation.contentVersion,
                              String(decoding: try encoder.encode(StoredLevelUpNotice(
                                  presentation: presentation, bestLevelBefore: bests[notice.subject])), as: UTF8.self)])
        for registration in registrations {
            let deliveryID = deliveryIDGenerator()
            guard (1...64).contains(deliveryID.utf8.count) else {
                throw SQLiteWorkoutOutcomeFinalizerError.invalidDeliveryIdentity
            }
            try db.execute(sql: """
                INSERT INTO level_up_push_delivery (user_id, delivery_id, event_id, notification_id,
                    installation_id, platform, registration_revision, apns_id, collapse_id,
                    state, attempts, created_at, due_at, expires_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'pending', 0, ?, ?, ?)
                """, arguments: [user.rawValue, deliveryID, notice.eventID, notice.notificationID,
                                  registration["installation_id"] as String, registration["platform"] as String,
                                  registration["revision"] as Int, apnsIDGenerator().uuidString.lowercased(),
                                  notice.notificationID, finalizedAt.timeIntervalSince1970,
                                  finalizedAt.timeIntervalSince1970,
                                  finalizedAt.addingTimeInterval(86_400).timeIntervalSince1970])
        }
    }
}

/// The words as every reader decodes them, and one key more.
private struct StoredLevelUpNotice: Codable {
    let presentation: WorkoutOutcomePresentationPayload
    let bestLevelBefore: Int?
    private enum CodingKeys: String, CodingKey { case bestLevelBefore }

    init(presentation: WorkoutOutcomePresentationPayload, bestLevelBefore: Int?) {
        self.presentation = presentation
        self.bestLevelBefore = bestLevelBefore
    }

    init(from decoder: Decoder) throws {
        presentation = try WorkoutOutcomePresentationPayload(from: decoder)
        bestLevelBefore = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(Int.self, forKey: .bestLevelBefore)
    }

    func encode(to encoder: Encoder) throws {
        try presentation.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(bestLevelBefore, forKey: .bestLevelBefore)
    }
}

/// Empty for a receipt from before it was kept.
func readLevelBestsBefore(eventID: String, for user: UserID, from db: Database) throws -> [LevelUpSubject: Int] {
    try Row.fetchAll(db, sql: "SELECT skill, presentation_json FROM workout_level_up_notice WHERE user_id = ? AND event_id = ?",
                     arguments: [user.rawValue, eventID]).reduce(into: [:]) { bests, row in
        guard let subject = LevelUpSubject(rawValue: row["skill"] as String) else { return }
        bests[subject] = (try? JSONDecoder().decode(StoredLevelUpNotice.self, from: Data((row["presentation_json"] as String).utf8)))?.bestLevelBefore
    }
}

/// The highest Power and each skill have been, or had been before one workout. Nothing keeps it: it is worked out from
/// the same entries the totals add up (`readTotals`), taken in the order they happened. The workout is left out, with
/// the runs, rides and rows inside it; one that still waits for its Energy counts for nothing, as it does there.
/// With `skills`, only their rows are read, and only their bests are true: Power needs every skill.
func readBestsHeld(of skills: [Skill]? = nil, beforeWorkout workoutID: String? = nil, for user: UserID,
                   from db: Database) throws -> HeadlineNumbers.BestsHeld {
    let named = skills.map { skills in skills.map { "'" + $0.rawValue + "'" }.joined(separator: ", ") }
    let only = named.map { "AND skill IN (\($0))" } ?? ""
    let changes = try Row.fetchAll(db, sql: """
        SELECT event.occurred_at AS happened_at, event.skill AS skill,
               event.xp * (\(recoveryEnergyXPProgressionProjectionSQL)) AS xp
        FROM (
            SELECT user_id, workout_id, skill, kind, xp, occurred_at FROM xp_event WHERE user_id = :user \(only)
            UNION ALL
            SELECT user_id, workout_id, skill, 'earned', xp_bonus, occurred_at FROM muscle_memory_event WHERE user_id = :user \(only)
        ) event
        LEFT JOIN recovery_energy_xp_outcome outcome ON \(activityAwareEnergyOutcomeJoinSQL())
        WHERE :workout IS NULL OR event.kind <> 'earned' OR (event.workout_id <> :workout AND NOT EXISTS (
            SELECT 1 FROM activity inside WHERE inside.user_id = event.user_id
              AND inside.activity_id = event.workout_id AND inside.energy_workout_id = :workout))
        UNION ALL
        SELECT occurred_at, skill, -xp_removed FROM skill_decay_event WHERE user_id = :user \(only)
        ORDER BY happened_at
        """, arguments: ["user": user.rawValue, "workout": workoutID])
    return HeadlineNumbers.bestsHeld(changes.compactMap { row in
        Skill(rawValue: row["skill"] as String).map {
            HeadlineNumbers.XPChange(at: Date(timeIntervalSince1970: row["happened_at"]), skill: $0, xp: row["xp"])
        }
    })
}

func readStoredWorkoutLevelUpNotice(eventID: String, notificationID: String, for user: UserID,
                                   from db: Database) throws -> (LevelUpNotificationPreview, WorkoutOutcomePresentationPayload)? {
    guard let row = try Row.fetchOne(db, sql: """
        SELECT notification_id, event_id, skill, final_level, content_version, presentation_json
        FROM workout_level_up_notice WHERE user_id = ? AND event_id = ? AND notification_id = ?
        """, arguments: [user.rawValue, eventID, notificationID]) else { return nil }
    do {
        let data = Data((row["presentation_json"] as String).utf8)
        let presentation = try JSONDecoder().decode(WorkoutOutcomePresentationPayload.self, from: data)
        let metadata: [AnyHashable: Any] = ["schema_version": 1, "level_up_version": 1,
            "route": presentation.route.rawValue, "event_id": eventID, "notification_id": notificationID,
            "icon_token": presentation.iconToken.rawValue, "final_level": row["final_level"] as Int]
        guard presentation.contentVersion == (row["content_version"] as Int),
              let notice = LevelUpNotificationPreview.parse(userInfo: metadata, title: presentation.title,
                  body: presentation.body, categoryIdentifier: presentation.categoryIdentifier.rawValue),
              notice.subject.rawValue == (row["skill"] as String) else { throw PushContractError.unavailable }
        return (notice, presentation)
    } catch { throw PushContractError.unavailable }
}

/// Every frozen notice of one event in delivery order: the skills in Stats
/// order, then Power. These only accompany a push, so one that cannot be read
/// is left out rather than holding back the push itself.
func readStoredWorkoutLevelUpNotices(eventID: String, for user: UserID,
                                    from db: Database) throws -> [LevelUpNotificationPreview] {
    let identifiers = try String.fetchAll(db, sql: """
        SELECT notification_id FROM workout_level_up_notice WHERE user_id = ? AND event_id = ?
        """, arguments: [user.rawValue, eventID])
    let notices = identifiers.compactMap { identifier in
        try? readStoredWorkoutLevelUpNotice(eventID: eventID, notificationID: identifier, for: user, from: db)?.0
    }
    return LevelUpSubject.allCases.compactMap { subject in notices.first { $0.subject == subject } }
}
