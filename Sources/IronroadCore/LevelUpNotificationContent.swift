import Foundation

/// One final-level congratulations from an already recorded level change: a
/// skill, or the derived Fitness level. This presentation helper never
/// calculates or grants XP.
public enum LevelUpNotificationContent {
    public static let contentVersion = 1

    /// `isRegained` is for a level held before and lost, and `best` is what the
    /// best had been, where it is known.
    public static func make(eventID: String, subject: LevelUpSubject, finalLevel: Int,
                            isRegained: Bool = false, best: Int? = nil) throws -> LevelUpNotificationPreview {
        guard WorkoutOutcomeIdentifiers.isValidEventID(eventID),
              (LevelCurve.minimumLevel...LevelCurve.maximumLevel).contains(finalLevel) else {
            throw WorkoutOutcomeContentError.invalidFacts
        }
        return LevelUpNotificationPreview(eventID: eventID,
            notificationID: identifier(eventID: eventID, subject: subject), subject: subject, finalLevel: finalLevel,
            title: isRegained ? "Back to level \(finalLevel)" : "Congratulations!",
            body: words(subject, finalLevel, isRegained: isRegained, best), isRegained: isRegained)
    }

    public static func make(eventID: String, skill: Skill, finalLevel: Int) throws -> LevelUpNotificationPreview {
        try make(eventID: eventID, subject: .skill(skill), finalLevel: finalLevel)
    }

    private static func words(_ subject: LevelUpSubject, _ level: Int, isRegained: Bool, _ best: Int?) -> String {
        let name = "Your \(subject.displayName) level"
        guard isRegained else { return "\(name) is now \(level)." }
        guard let best else { return "\(name) is \(level) again." }
        return best > level ? "\(name) was \(best) at its best." : "\(name) is at its best again."
    }

    /// One notice per raised skill in Stats order, then one for Fitness when
    /// the recorded progression raised it. Fitness needs the complete current
    /// Stats snapshot, so a schema-1 receipt never produces it. A level that was
    /// held before says so. A receipt from before Power's best was kept keeps
    /// what it said: back where every skill that rose only climbed back.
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
                            isRegained: award?.isRegained == true, best: award?.bestLevelBefore)
        }
        if let fitness = outcome.progression?.fitnessLevelIncrease {
            let best = outcome.progression?.bestPowerBefore
            let isRegained = best.map { fitness.after <= $0 } ?? (!notices.isEmpty && notices.allSatisfy(\.isRegained))
            notices.append(try make(eventID: outcome.id, subject: .fitness, finalLevel: fitness.after, isRegained: isRegained, best: best))
        }
        return notices
    }

    /// What stands over a result's levels in the list of notices: congratulations only where one of them
    /// was never held before and none was lost, and otherwise the result's own title.
    public static func heading(for outcome: WorkoutOutcomePayload) -> String {
        guard outcome.progression?.levelFalls.isEmpty != false, let told = try? notices(for: outcome),
              let new = told.first(where: { !$0.isRegained }) else { return outcome.presentation.title }
        return new.title
    }

    static func identifier(eventID: String, subject: LevelUpSubject) -> String {
        eventID + ".level." + subject.rawValue
    }

    static func identifier(eventID: String, skill: Skill) -> String {
        identifier(eventID: eventID, subject: .skill(skill))
    }
}
