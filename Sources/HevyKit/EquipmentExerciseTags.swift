import Foundation
import IronroadCore

/// Which Hevy templates each equipment exercise tag covers. One rule for
/// live scoring (`ScoringWorkoutProcessor`) and the XP forecast, so an
/// equipped item boosts a planned session exactly as it would a real one.
public enum EquipmentExerciseTags {
    /// What worn gear multiplies each exercise's XP by, per skill: equipment
    /// boosts on the exercises they name, and the outfit on every lifting skill.
    public static func modifiers(boosts: [EquipmentXPBoost], outfit: [WornOutfitPiece],
                                 templatesByID: [String: HevyExerciseTemplate]) -> [String: [Skill: Double]] {
        OutfitAtIngest.modifiers(
            worn: outfit,
            skillsByExerciseID: templatesByID.mapValues { Set(MuscleGroupAttribution.attribution(for: $0).shares.map(\.skill)) },
            over: EquipmentXPModifier.modifiers(boosts: boosts, taggedExerciseIDs: taggedExerciseIDs(templatesByID: templatesByID)))
    }

    /// Hevy exposes no equipment field. Its standard template title is the
    /// narrowest honest signal for "barbell", so the item refuses to guess when
    /// that word, a Chest primary group, or weighted-repetition type is absent.
    public static func taggedExerciseIDs(templatesByID: [String: HevyExerciseTemplate]) -> [String: Set<String>] {
        let barbell = templatesByID.compactMap { templateID, template -> String? in
            guard template.isCustom == false,
                  template.primaryMuscleGroup == .chest,
                  HevyExerciseType(rawValue: template.type) == .weightAndReps,
                  template.title?.localizedCaseInsensitiveContains("barbell") == true
            else { return nil }
            return templateID
        }
        return ["barbell": Set(barbell)]
    }
}
