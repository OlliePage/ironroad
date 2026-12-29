import IronroadCore

extension ExerciseLibrary {
    /// The list in the shape Hevy sends its own, which scoring knows.
    public static let templates: [HevyExerciseTemplate] = all.map { exercise in
        HevyExerciseTemplate(
            id: exercise.id, title: exercise.name, type: exercise.type,
            primaryMuscleGroup: HevyMuscleGroup(rawValue: exercise.mainMuscle),
            secondaryMuscleGroups: exercise.otherMuscles.map(HevyMuscleGroup.init(rawValue:)),
            isCustom: false)
    }
}
