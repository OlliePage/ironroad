import Foundation
import HevyKit
import IronroadCore

/// An exercise a player may use, with every set of it in the newest workout
/// that had it, from the Log or from the counted history. Nil if there is none.
public struct TrainKnownExercise: Sendable {
    public let template: HevyExerciseTemplate
    public let last: TrainLastSets?
    /// Set on one the player made in Ironroad.
    public let own: KeptOwnExercise?

    public init(template: HevyExerciseTemplate, last: TrainLastSets?) {
        self.template = template
        self.last = last
        own = nil
    }

    public init(own: KeptOwnExercise, last: TrainLastSets?) {
        template = own.exercise.template
        self.last = last
        self.own = own
    }
}

public protocol TrainExerciseStore: Sendable {
    func exercises(historyEnabled: Bool, for user: UserID) async throws -> [TrainKnownExercise]
    /// Whether this one of the shared list's is among those a player may see: not
    /// one that somebody else made up in Hevy.
    func mayShow(_ templateID: String, to user: UserID) async throws -> Bool
}

extension TrainExerciseListing {
    init?(_ known: TrainKnownExercise) {
        let last = known.last.map { Last(at: $0.doneAt, sets: $0.sets) }
        if let own = known.own {
            self.init(own.exercise, madeAt: own.madeAt, last: last)
            return
        }
        guard let id = known.template.id else { return nil }
        let title = (known.template.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = HevyExerciseType(rawValue: known.template.type).entryKind ?? .weighted
        let movement = CanonicalLiftMovements.entry(for: id)?.movement
            ?? (title.isEmpty ? nil : LiftMovement.parse(title: title, templateType: known.template.type))
        // The table first, as scoring has it, and Hevy's own muscles for one it does not hold.
        var roles = ExerciseAttributionTable.builtIn.roles(for: id) ?? [:]
        if ExerciseAttributionTable.builtIn.roles(for: id) == nil {
            for skill in (known.template.secondaryMuscleGroups ?? []).compactMap(MuscleGroupAttribution.skill) { roles[skill] = .supporting }
            if let skill = known.template.primaryMuscleGroup.flatMap(MuscleGroupAttribution.skill) { roles[skill] = .main }
        }
        self.init(id: id, title: title.isEmpty ? id : title, shortName: movement?.name, movement: movement?.key, mark: movement?.mark,
                  entryKind: kind, mainSkills: Skill.allCases.filter { roles[$0] == .main },
                  otherSkills: Skill.allCases.filter { roles[$0] == .supporting },
                  last: last)
    }
}
