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

/// What a saved outing may claim. The server finishes a visit for the older
/// award (`derived-<uuid>`) and for the activity that replaced it
/// (`health-<uuid>`), and is asked under the award's id for both.
extension RandomEventHealthProof {
    /// Whether this answer pays this submission as an endurance outing. A
    /// pending one ("Same activity?") has paid nothing yet.
    public static func isAccepted(_ receipt: HealthActivityReceiptPayload, submissionID: String) -> Bool {
        receipt.submissionID == submissionID && receipt.linkState != .pending
            && receipt.baseXP.contains { $0.skill == Skill.endurance.rawValue && $0.xp > 0 }
    }

    /// The id a saved workout claims under, or nil when the saved id is not
    /// this workout's own.
    public static func claimID(savedAwardID: String?, workoutID: String) -> String? {
        guard CardioWorkoutScoring.isValidWorkoutID(workoutID) else { return nil }
        let claim = DerivedAwardConstants.awardIDPrefix + workoutID
        return [claim, ActivityAwards.healthRecordID(workoutUUID: workoutID)].contains(savedAwardID) ? claim : nil
    }

    /// The claim id of a saved workout the server has paid, or nil.
    ///
    /// The app that first sent activities saved no mark with them. Recorded
    /// with no note was its plain yes, and the server checks the claim again,
    /// so those count. The older award has always carried its mark.
    public static func acceptedClaimID(
        savedAwardID: String?, workoutID: String, isRecorded: Bool, accepted: Bool?, note: String?
    ) -> String? {
        guard isRecorded, let claim = claimID(savedAwardID: savedAwardID, workoutID: workoutID) else { return nil }
        return accepted ?? (note == nil && savedAwardID != claim) ? claim : nil
    }
}
