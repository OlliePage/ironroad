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

// MARK: - The visitors who ask for minutes

extension RandomEventHealthProof {
    /// One sitting, class or outing as a visitor who asks for minutes sees it:
    /// how long it was and what it was for. Nothing of the reading behind it.
    public struct Sitting: Sendable, Equatable {
        /// The ID it is claimed under, `derived-<uuid>`.
        public let awardID: String
        public let skill: Skill
        public let start: Date
        public let end: Date
        /// An outing's active time, or the part of a mindful sitting that was
        /// spent awake and not in another sitting already counted.
        public let seconds: Double

        public init(awardID: String, skill: Skill, start: Date, end: Date, seconds: Double) {
            self.awardID = awardID
            self.skill = skill
            self.start = start
            self.end = end
            self.seconds = seconds
        }
    }

    /// What the server has said of an outing or sitting. A paid one stands
    /// above one on its way, and that above one answered without pay.
    public enum Standing: Int, Sendable {
        case answeredWithoutPay, onItsWay, paid
    }

    public struct MinutesResult: Sendable, Equatable {
        public let awardID: String
        /// The longest single sitting so far. Two short ones never add up.
        public let bestMinutes: Int
        public let satisfied: Bool
    }

    /// The minutes' counterpart to `evaluate(...workout:...)`: one sitting of
    /// the visitor's own skill, begun after the arrival and over before the
    /// departure, judged by the rule the server will judge it by again. Nil
    /// when it is not this visitor's at all.
    public static func evaluate(
        templateID: RandomEventTemplateID, params: RandomEventParameters,
        arrivedAt: Date, departsAt: Date?, sitting: Sitting, now: Date, previousBestMinutes: Int
    ) -> MinutesResult? {
        guard [.mindfulSitting, .conditioningOuting, .flexibilityOuting].contains(templateID),
              params.skill == sitting.skill, params.target > 0,
              DerivedAwards.isDerivedAwardID(sitting.awardID),
              sitting.start >= arrivedAt, sitting.end > sitting.start, sitting.end <= now,
              departsAt.map({ sitting.end < $0 }) ?? true,
              sitting.seconds.isFinite, sitting.seconds > 0,
              sitting.seconds <= sitting.end.timeIntervalSince(sitting.start) + 1
        else { return nil }
        let judgement = RandomEventJudge.evaluate(
            templateID: templateID, params: params,
            outing: RandomEventOuting(skill: sitting.skill, seconds: sitting.seconds))
        return MinutesResult(awardID: sitting.awardID, bestMinutes: max(previousBestMinutes, judgement.progress),
                             satisfied: judgement.satisfied)
    }

    /// The one skill this answer's outing counts for with such a visitor, or
    /// nil while it has paid nothing.
    public static func paidSkill(_ receipt: HealthActivityReceiptPayload, submissionID: String) -> Skill? {
        guard receipt.submissionID == submissionID, receipt.linkState != .pending else { return nil }
        var paid: [Skill: Double] = [:]
        for share in receipt.baseXP {
            if let skill = Skill(rawValue: share.skill) { paid[skill, default: 0] += share.xp }
        }
        return RandomEventOuting.mainSkill(paying: paid)
    }
}
