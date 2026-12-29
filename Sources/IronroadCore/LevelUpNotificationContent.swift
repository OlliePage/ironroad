import Foundation

/// One final-level congratulations from an already recorded level change: a
/// skill, or the derived Fitness level. This presentation helper never
/// calculates or grants XP.
public enum LevelUpNotificationContent {
    public static let contentVersion = 1

    /// `best` is given where the level was held before and lost: what its best
    /// is, or for Power the level itself.
    public static func make(eventID: String, subject: LevelUpSubject, finalLevel: Int, best: Int? = nil) throws -> LevelUpNotificationPreview {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID),
              (LevelCurve.minimumLevel...LevelCurve.maximumLevel).contains(finalLevel) else {
            throw WorkoutOutcomeContentError.invalidFacts
        }
        return LevelUpNotificationPreview(eventID: eventID,
            notificationID: identifier(eventID: eventID, subject: subject), subject: subject, finalLevel: finalLevel,
            title: best == nil ? "Congratulations!" : "Back to level \(finalLevel)",
            body: words(subject, finalLevel, best), isRegained: best != nil)
    }

    public static func make(eventID: String, skill: Skill, finalLevel: Int) throws -> LevelUpNotificationPreview {
        try make(eventID: eventID, subject: .skill(skill), finalLevel: finalLevel)
    }

    private static func words(_ subject: LevelUpSubject, _ level: Int, _ best: Int?) -> String {
        let name = "Your \(subject.displayName) level"
        guard let best else { return "\(name) is now \(level)." }
        if subject == .fitness { return "\(name) is \(level) again." }
        return best > level ? "\(name) was \(best) at its best." : "\(name) is at its best again."
    }

    /// One notice per raised skill in Stats order, then one for Fitness when
    /// the recorded progression raised it. Fitness needs the complete current
    /// Stats snapshot, so a schema-1 receipt never produces it. A level that was
    /// held before says so. Power has been there before if every skill that
    /// rose only climbed back.
    public static func notices(for outcome: WorkoutOutcomePayload) throws -> [LevelUpNotificationPreview] {
        try outcome.validated()
        let increases = outcome.progression?.levelIncreases ?? outcome.skillAwards.compactMap { award in
            award.levelAfter > award.levelBefore ? WorkoutOutcomeSkillProgression(skill: award.skill,
                totalXPBefore: award.totalXPBefore, totalXPAfter: award.totalXPAfter,
                levelBefore: award.levelBefore, levelAfter: award.levelAfter) : nil
        }
        var notices = try Skill.allCases.compactMap { skill -> LevelUpNotificationPreview? in
            guard let increase = increases.first(where: { $0.skill == skill }) else { return nil }
            let award = outcome.skillAwards.first { $0.skill == skill }
            return try make(eventID: outcome.id, subject: .skill(skill), finalLevel: increase.levelAfter,
                            best: award?.isRegained == true ? award?.bestLevelBefore : nil)
        }
        if let fitness = outcome.progression?.fitnessLevelIncrease {
            let isRegained = !notices.isEmpty && notices.allSatisfy(\.isRegained)
            notices.append(try make(eventID: outcome.id, subject: .fitness, finalLevel: fitness.after, best: isRegained ? fitness.after : nil))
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
