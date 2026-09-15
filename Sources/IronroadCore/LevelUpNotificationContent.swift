import Foundation

/// One final-level congratulations from an already recorded level change: a
/// skill, or the derived Fitness level. This presentation helper never
/// calculates or grants XP.
public enum LevelUpNotificationContent {
    public static let contentVersion = 1

    public static func make(eventID: String, subject: LevelUpSubject, finalLevel: Int) throws -> LevelUpNotificationPreview {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID),
              (LevelCurve.minimumLevel...LevelCurve.maximumLevel).contains(finalLevel) else {
            throw WorkoutOutcomeContentError.invalidFacts
        }
        return LevelUpNotificationPreview(eventID: eventID,
            notificationID: identifier(eventID: eventID, subject: subject), subject: subject, finalLevel: finalLevel,
            title: "Congratulations!", body: "Your \(subject.displayName) level is now \(finalLevel).")
    }

    public static func make(eventID: String, skill: Skill, finalLevel: Int) throws -> LevelUpNotificationPreview {
        try make(eventID: eventID, subject: .skill(skill), finalLevel: finalLevel)
    }

    /// One notice per raised skill in Stats order, then one for Fitness when
    /// the recorded progression raised it. Fitness needs the complete current
    /// Stats snapshot, so a schema-1 receipt never produces it.
    public static func notices(for outcome: WorkoutOutcomePayload) throws -> [LevelUpNotificationPreview] {
        try outcome.validated()
        let increases = outcome.progression?.levelIncreases ?? outcome.skillAwards.compactMap { award in
            award.levelAfter > award.levelBefore ? WorkoutOutcomeSkillProgression(skill: award.skill,
                totalXPBefore: award.totalXPBefore, totalXPAfter: award.totalXPAfter,
                levelBefore: award.levelBefore, levelAfter: award.levelAfter) : nil
        }
        var notices = try Skill.allCases.compactMap { skill -> LevelUpNotificationPreview? in
            guard let increase = increases.first(where: { $0.skill == skill }) else { return nil }
            return try make(eventID: outcome.id, subject: .skill(skill), finalLevel: increase.levelAfter)
        }
        if let fitness = outcome.progression?.fitnessLevelIncrease {
            notices.append(try make(eventID: outcome.id, subject: .fitness, finalLevel: fitness.after))
        }
        return notices
    }

    static func identifier(eventID: String, subject: LevelUpSubject) -> String {
        eventID + ".level." + subject.rawValue
    }

    static func identifier(eventID: String, skill: Skill) -> String {
        identifier(eventID: eventID, subject: .skill(skill))
    }
}
