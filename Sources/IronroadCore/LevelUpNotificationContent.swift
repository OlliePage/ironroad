import Foundation

/// One final-level congratulations from an already recorded skill change.
/// This presentation helper never calculates or grants XP.
public enum LevelUpNotificationContent {
    public static let contentVersion = 1

    public static func make(eventID: String, skill: Skill, finalLevel: Int) throws -> LevelUpNotificationPreview {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID),
              (LevelCurve.minimumLevel...LevelCurve.maximumLevel).contains(finalLevel) else {
            throw WorkoutOutcomeContentError.invalidFacts
        }
        return LevelUpNotificationPreview(eventID: eventID,
            notificationID: identifier(eventID: eventID, skill: skill), skill: skill, finalLevel: finalLevel,
            title: "Congratulations!", body: "Your \(skill.displayName) level is now \(finalLevel).")
    }

    public static func notices(for outcome: WorkoutOutcomePayload) throws -> [LevelUpNotificationPreview] {
        try outcome.validated()
        let increases = outcome.progression?.levelIncreases ?? outcome.skillAwards.compactMap { award in
            award.levelAfter > award.levelBefore ? WorkoutOutcomeSkillProgression(skill: award.skill,
                totalXPBefore: award.totalXPBefore, totalXPAfter: award.totalXPAfter,
                levelBefore: award.levelBefore, levelAfter: award.levelAfter) : nil
        }
        return try Skill.allCases.compactMap { skill in
            guard let increase = increases.first(where: { $0.skill == skill }) else { return nil }
            return try make(eventID: outcome.id, skill: skill, finalLevel: increase.levelAfter)
        }
    }

    static func identifier(eventID: String, skill: Skill) -> String {
        eventID + ".level." + skill.rawValue
    }
}
