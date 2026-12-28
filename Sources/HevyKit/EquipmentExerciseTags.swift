import Foundation
import IronroadCore

/// Which Hevy templates each equipment exercise tag covers. One rule for
/// live scoring (`ScoringWorkoutProcessor`) and the XP forecast, so an
/// equipped item boosts a planned session exactly as it would a real one. None
/// covers an exercise a player made, which is a barbell lift only by its name.
public enum EquipmentExerciseTags {
    public static func taggedExerciseIDs(templatesByID: [String: HevyExerciseTemplate]) -> [String: Set<String>] {
        let barbell = templatesByID.compactMap { templateID, template -> String? in
            guard template.isCustom == false, !OwnExerciseID.isOwn(templateID),
                  template.primaryMuscleGroup == .chest,
                  HevyExerciseType(rawValue: template.type) == .weightAndReps,
                  template.title?.localizedCaseInsensitiveContains("barbell") == true
            else { return nil }
            return templateID
        }
        return ["barbell": Set(barbell)]
    }
}
