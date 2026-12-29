import Foundation
import IronroadCore

/// Which Hevy templates each equipment exercise tag covers. One rule for
/// live scoring (`ScoringWorkoutProcessor`) and the XP forecast, so an
/// equipped item boosts a planned session exactly as it would a real one. None
/// covers an exercise a player made, which is a barbell lift only by its name.
public enum EquipmentExerciseTags {
    public static func taggedExerciseIDs(templatesByID: [String: HevyExerciseTemplate]) -> [String: Set<String>] {
        let lifts = templatesByID.filter { templateID, template in
            template.isCustom == false && !OwnExerciseID.isOwn(templateID)
                && HevyExerciseType(rawValue: template.type) == .weightAndReps
                && template.title?.localizedCaseInsensitiveContains("barbell") == true
        }
        return [
            // The Ironbound Barbell's own rule: only the lifts that work the
            // chest first. Wider, it would pay more than it was released with.
            "barbell": Set(lifts.filter { $0.value.primaryMuscleGroup == .chest }.keys),
            Barbells.exerciseTag: Set(lifts.keys)
        ]
    }
}
