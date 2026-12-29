import IronroadCore

extension OwnExercise {
    /// The exercise in the shape scoring knows. No attribution row names it, so
    /// its muscles decide: the main one is paid in full and the others 0.33.
    public var template: HevyExerciseTemplate {
        let type = switch counted {
        case .weightAndRepetitions: "weight_reps"
        case .repetitions: "reps_only"
        case .time: "duration"
        }
        return HevyExerciseTemplate(
            id: id, title: name, type: type, primaryMuscleGroup: MuscleGroupAttribution.group(for: main),
            secondaryMuscleGroups: others.compactMap(MuscleGroupAttribution.group),
            // Hevy's custom exercises are nobody's to vouch for, so only their
            // weighted sets pay. The player said what this one works.
            isCustom: false)
    }
}

extension MuscleGroupAttribution {
    /// The muscle group that feeds a lifting skill, the first of Hevy's four for
    /// the back. Nil for a skill no lift feeds.
    static func group(for skill: Skill) -> HevyMuscleGroup? {
        switch skill {
        case .chest: .chest
        case .back: .lats
        case .shoulders: .shoulders
        case .biceps: .biceps
        case .triceps: .triceps
        case .forearms: .forearms
        case .quads: .quadriceps
        case .hamstrings: .hamstrings
        case .glutes: .glutes
        case .calves: .calves
        case .core: .abdominals
        case .endurance, .conditioning, .flexibility, .prayer: nil
        }
    }
}
