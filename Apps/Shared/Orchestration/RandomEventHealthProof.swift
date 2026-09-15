import Foundation
import IronroadCore

/// Phone-only evidence policy. A single completed Health workout is judged
/// against the server's actual parameters; distances never accumulate.
public enum RandomEventHealthProof {
    public struct Result: Sendable, Equatable {
        public let awardID: String
        public let bestMetres: Int
        public let satisfied: Bool
    }

    public static func evaluate(
        templateID: RandomEventTemplateID, params: RandomEventParameters,
        arrivedAt: Date, departsAt: Date?, workout: RecordedCardioWorkout,
        awardedSkill: Skill, now: Date, previousBestMetres: Int
    ) -> Result? {
        guard templateID == .distanceOuting || templateID == .pacedDistance,
              awardedSkill == .endurance, params.skill == .endurance, params.target > 0,
              CardioWorkoutScoring.isValidWorkoutID(workout.id),
              workout.start >= arrivedAt, workout.end > workout.start, workout.end <= now,
              departsAt.map({ workout.end < $0 }) ?? true,
              let metres = workout.distanceMetres, metres.isFinite, metres > 0,
              metres < Double(Int.max), workout.duration.isFinite
        else { return nil }
        let judgement = RandomEventJudge.evaluate(
            templateID: templateID, params: params,
            outing: .init(skill: awardedSkill, minutes: workout.duration / 60, distanceMetres: metres)
        )
        return Result(
            awardID: CardioWorkoutScoring.awardID(for: workout),
            bestMetres: max(previousBestMetres, judgement.progress), satisfied: judgement.satisfied
        )
    }
}
