import Foundation

/// Decision 23's rolling week and the spec's 48-hour warning horizon.
/// The September 8 grace-window approximation is superseded by comparing
/// canonical projections at these two instants (September 16 continuation).
public enum DecayDigestConstants {
    public static let warningSeconds: TimeInterval = 172_800
    public static let minimumIntervalSeconds: TimeInterval = 604_800
}

/// Pure comparison of canonical projections. The caller supplies the same
/// account and stream at now and 48 hours ahead, respecting versioned rules
/// and effective pauses. This comparison never writes forecast XP.
public enum DecayDigest {
    public static func forecast(current: [Skill: SkillTotals], future: [Skill: SkillTotals]) throws -> [WorkoutOutcomeSkillProgression] {
        guard Set(current.keys) == Set(future.keys) else {
            throw WorkoutOutcomeValidationError.inconsistentTotals
        }
        // Validate every row before selecting drops, including rows whose
        // level would otherwise hide an invalid or increasing total.
        for snapshot in [current, future] {
            for (skill, totals) in snapshot {
                let components = [totals.earned, totals.granted, totals.decayed, totals.muscleMemory]
                let gross = totals.earned + totals.granted + totals.muscleMemory
                guard skill == totals.skill,
                      components.allSatisfy({ $0.isFinite && $0 >= 0 && $0 < Double(Int.max) }),
                      gross.isFinite, gross < Double(Int.max),
                      totals.total.isFinite, totals.total < Double(Int.max) else {
                    throw WorkoutOutcomeValidationError.invalidXP
                }
            }
        }
        for (skill, before) in current {
            guard let after = future[skill], after.total <= before.total else {
                throw WorkoutOutcomeValidationError.inconsistentTotals
            }
        }
        return Skill.allCases.compactMap { skill in
            guard let before = current[skill], let after = future[skill], after.level < before.level else { return nil }
            return WorkoutOutcomeSkillProgression(skill: skill, totalXPBefore: before.total, totalXPAfter: after.total,
                levelBefore: before.level, levelAfter: after.level)
        }
    }

    static func validTimestamp(_ date: Date) -> Bool {
        let seconds = date.timeIntervalSince1970
        // The API codec carries four-digit RFC 3339 years (0001...9999).
        return seconds.isFinite && seconds >= -62_135_596_800 && seconds < 253_402_300_800
    }

    static func validate(skills: [WorkoutOutcomeSkillProgression], allowsEmpty: Bool = false) throws {
        guard (allowsEmpty || !skills.isEmpty), skills.count <= Skill.allCases.count,
              skills.map(\.skill) == Skill.allCases.filter({ skill in skills.contains { $0.skill == skill } }) else {
            throw WorkoutOutcomeValidationError.invalidSkillOrder
        }
        for row in skills {
            guard row.totalXPBefore.isFinite, row.totalXPBefore >= 0, row.totalXPBefore < Double(Int.max),
                  row.totalXPAfter.isFinite, row.totalXPAfter >= 0, row.totalXPAfter < row.totalXPBefore,
                  row.levelBefore == LevelCurve.level(forXP: Int(row.totalXPBefore.rounded(.down))),
                  row.levelAfter == LevelCurve.level(forXP: Int(row.totalXPAfter.rounded(.down))),
                  row.levelAfter < row.levelBefore else {
                throw WorkoutOutcomeValidationError.inconsistentSkillAward
            }
        }
    }
}

/// Immutable forecast receipt. Skill detail belongs in the inbox; its push
/// presentation carries only the number of distinct skills at risk.
public struct DecayDigestOutcomePayload: Codable, Equatable, Sendable, Identifiable {
    public let schemaVersion: Int
    public let kind: ProgressionInboxKind
    public let id: String
    public let occurredAt: Date
    public let finalizedAt: Date
    public let forecastAt: Date
    public let skills: [WorkoutOutcomeSkillProgression]
    public let presentation: WorkoutOutcomePresentationPayload
    public let seenAt: Date?

    public init(schemaVersion: Int = 1, id: String, occurredAt: Date, finalizedAt: Date, forecastAt: Date,
                skills: [WorkoutOutcomeSkillProgression], presentation: WorkoutOutcomePresentationPayload, seenAt: Date?) {
        self.schemaVersion = schemaVersion
        self.kind = .decayDigest
        self.id = id
        self.occurredAt = occurredAt
        self.finalizedAt = finalizedAt
        self.forecastAt = forecastAt
        self.skills = skills
        self.presentation = presentation
        self.seenAt = seenAt
    }

    @discardableResult
    public func validated() throws -> Self {
        guard schemaVersion == 1, kind == .decayDigest else {
            throw WorkoutOutcomeValidationError.unsupportedSchemaVersion(schemaVersion)
        }
        guard WorkoutOutcomeIdentifiers.isValidEventID(id) else { throw WorkoutOutcomeValidationError.invalidEventID }
        guard DecayDigest.validTimestamp(occurredAt), DecayDigest.validTimestamp(finalizedAt), DecayDigest.validTimestamp(forecastAt),
              finalizedAt >= occurredAt,
              forecastAt.timeIntervalSince(occurredAt) == DecayDigestConstants.warningSeconds,
              seenAt.map({ DecayDigest.validTimestamp($0) && $0 >= finalizedAt }) ?? true else {
            throw WorkoutOutcomeValidationError.invalidTimestamp
        }
        try DecayDigest.validate(skills: skills)
        try presentation.validated()
        guard presentation == (try DecayDigestContentV1.make(skills: skills)) else {
            throw WorkoutOutcomeValidationError.inconsistentPresentation
        }
        return self
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, kind, id, occurredAt, finalizedAt, forecastAt, skills, presentation, seenAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        kind = try c.decode(ProgressionInboxKind.self, forKey: .kind)
        id = try c.decode(String.self, forKey: .id)
        occurredAt = try c.decode(Date.self, forKey: .occurredAt)
        finalizedAt = try c.decode(Date.self, forKey: .finalizedAt)
        forecastAt = try c.decode(Date.self, forKey: .forecastAt)
        skills = try c.decode([WorkoutOutcomeSkillProgression].self, forKey: .skills)
        presentation = try c.decode(WorkoutOutcomePresentationPayload.self, forKey: .presentation)
        seenAt = try c.decodeIfPresent(Date.self, forKey: .seenAt)
        try validated()
    }

    public func encode(to encoder: Encoder) throws {
        try validated()
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(kind, forKey: .kind)
        try c.encode(id, forKey: .id)
        try c.encode(occurredAt, forKey: .occurredAt)
        try c.encode(finalizedAt, forKey: .finalizedAt)
        try c.encode(forecastAt, forKey: .forecastAt)
        try c.encode(skills, forKey: .skills)
        try c.encode(presentation, forKey: .presentation)
        try c.encode(seenAt, forKey: .seenAt)
    }
}

public enum DecayDigestContentV1 {
    public static let forecastAssumption = "Projected over the next 48 hours, before any new XP."

    public static func make(skills: [WorkoutOutcomeSkillProgression]) throws -> WorkoutOutcomePresentationPayload {
        try DecayDigest.validate(skills: skills)
        let noun = skills.count == 1 ? "skill" : "skills"
        return try WorkoutOutcomePresentationPayload(contentVersion: 1, category: .decayWarning,
            categoryIdentifier: .decayWarning, title: "Your skills",
            body: "\(skills.count) \(noun) may drop a level in the next two days.",
            iconToken: .adventureLog, actionIdentifier: .viewSkill, actionTitle: "View skills", route: .workoutOutcome).validated()
    }
}
