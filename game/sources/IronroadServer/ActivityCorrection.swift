import Foundation
import IronroadCore

/// Task 5 of the stage 5 plan: the one previewed, digest-checked correction
/// for the 19 September incident row. Pure — no database access — so the
/// preview and apply paths (`game/sources/IronroadPersistence/SQLiteActivityCorrection.swift`)
/// share exactly this digest computation and cannot drift apart.
public struct ActivityCorrectionEvidence: Sendable, Equatable, Encodable {
    public let activeSeconds: Double?
    public let distanceMetres: Double?

    public init(activeSeconds: Double?, distanceMetres: Double?) {
        self.activeSeconds = activeSeconds
        self.distanceMetres = distanceMetres
    }
}

public struct ActivityCorrectionPreview: Sendable, Equatable {
    public let workoutID: String
    public let exerciseIndex: Int
    public let templateID: String
    public let activity: ActivityType
    public let evidence: ActivityCorrectionEvidence
    public let rulesVersion: Int
    public let baseXPBySkill: [Skill: Double]
    /// What the correction itself credited, from an actual replay at its
    /// real, historical placement (review fix, findings 1(b)/4, PR #228, 28
    /// Sep 2026: previously read from today's levels, which is what apply
    /// actually credits only when nothing else has been trained since).
    /// Informational only: never part of the digest, which covers only the
    /// inputs that determine the correction, not a snapshot of current
    /// progress.
    public let creditedXPBySkill: [Skill: Double]
    /// Every other workout's own level-multiplier drift the backpay causes
    /// — real and expected under replay-based backpay (finding 1(b)), not
    /// a bug: crediting Back on 19 September raises the level multiplier
    /// (P) for every later session that also trains Back. Empty when the
    /// correction's skills never recur later. Also excluded from the
    /// digest for the same reason `creditedXPBySkill` is.
    public let knockOnXPBySkill: [Skill: Double]
    public let secondaryEffects: String
    public let digest: String

    public init(
        workoutID: String, exerciseIndex: Int, templateID: String, activity: ActivityType,
        evidence: ActivityCorrectionEvidence, rulesVersion: Int, baseXPBySkill: [Skill: Double],
        creditedXPBySkill: [Skill: Double], knockOnXPBySkill: [Skill: Double] = [:], secondaryEffects: String
    ) {
        self.workoutID = workoutID
        self.exerciseIndex = exerciseIndex
        self.templateID = templateID
        self.activity = activity
        self.evidence = evidence
        self.rulesVersion = rulesVersion
        self.baseXPBySkill = baseXPBySkill
        self.creditedXPBySkill = creditedXPBySkill
        self.knockOnXPBySkill = knockOnXPBySkill
        self.secondaryEffects = secondaryEffects
        self.digest = Self.digest(
            workoutID: workoutID, exerciseIndex: exerciseIndex, templateID: templateID,
            evidence: evidence, rulesVersion: rulesVersion, baseXPBySkill: baseXPBySkill
        )
    }

    private struct CanonicalPayload: Encodable {
        let workoutID: String
        let exerciseIndex: Int
        let templateID: String
        let evidence: ActivityCorrectionEvidence
        let rulesVersion: Int
        let baseXPBySkill: [String: Double]
    }

    /// SHA-256 of the canonical (sorted-key) JSON of exactly the six
    /// immutable inputs that determine the correction. Never
    /// `creditedXPBySkill`: that reads live levels, and letting it into the
    /// digest would make an unrelated skill-up between preview and apply
    /// look like a changed row.
    public static func digest(
        workoutID: String, exerciseIndex: Int, templateID: String, evidence: ActivityCorrectionEvidence,
        rulesVersion: Int, baseXPBySkill: [Skill: Double]
    ) -> String {
        let payload = CanonicalPayload(
            workoutID: workoutID, exerciseIndex: exerciseIndex, templateID: templateID, evidence: evidence,
            rulesVersion: rulesVersion,
            baseXPBySkill: Dictionary(uniqueKeysWithValues: baseXPBySkill.map { ($0.key.rawValue, $0.value) })
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = (try? encoder.encode(payload)) ?? Data()
        return SHA256.hexDigest(Array(data))
    }

    /// The JSON `activity-correction preview` prints, for the operator to
    /// read before deciding whether to apply it.
    public func printableJSON() throws -> Data {
        struct Printable: Encodable {
            let workoutID: String
            let exerciseIndex: Int
            let templateID: String
            let activity: String
            let evidence: ActivityCorrectionEvidence
            let rulesVersion: Int
            let baseXPBySkill: [String: Double]
            let creditedXPBySkill: [String: Double]
            let knockOnXPBySkill: [String: Double]
            let secondaryEffects: String
            let digest: String
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes, .prettyPrinted]
        return try encoder.encode(Printable(
            workoutID: workoutID, exerciseIndex: exerciseIndex, templateID: templateID, activity: activity.rawValue,
            evidence: evidence, rulesVersion: rulesVersion,
            baseXPBySkill: Dictionary(uniqueKeysWithValues: baseXPBySkill.map { ($0.key.rawValue, $0.value) }),
            creditedXPBySkill: Dictionary(uniqueKeysWithValues: creditedXPBySkill.map { ($0.key.rawValue, $0.value) }),
            knockOnXPBySkill: Dictionary(uniqueKeysWithValues: knockOnXPBySkill.map { ($0.key.rawValue, $0.value) }),
            secondaryEffects: secondaryEffects, digest: digest
        ))
    }
}
