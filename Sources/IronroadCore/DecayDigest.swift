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
        guard presentation == (try DecayDigestContentV1.make(skills: skills, forecastAt: forecastAt)) else {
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

/// The named, definite decay-warning copy (`nt-decay-warning-ux`, decisions
/// D1 and D2 — Ollie's canvas review, 22 and 24 September 2026). Reverses
/// decision 23 and the spec's "counting rather than naming" rule: the push
/// and the receipt now name the skill(s) at risk, and every sentence states
/// the outcome and its condition rather than hedging with "may"/"might"/
/// "could".
public enum DecayDigestContentV1 {
    /// The receipt's forecast intro, keyed to the same deadline the title
    /// and body state — computed, not stored, because `validated()` derives
    /// `presentation` from `skills` and `forecastAt` alone.
    public static func forecastAssumption(forecastAt: Date) -> String {
        "Unless you practise, by \(deadlineText(forecastAt)):"
    }

    /// `forecastAt`'s weekday name in UTC ("Friday"). D1 asks for the
    /// deadline "in the phone's local time"; the device's time zone is
    /// `nt-quiet-hours`' plumbing to land (device registration carrying it,
    /// per that spec), not built on this branch, so this reads a day name
    /// only — true in every time zone — rather than guess at an hour that
    /// could read wrong. [ASSUMPTION] Once device time zone is available,
    /// this can grow the exact local time D1's table illustrates
    /// ("Friday, 4am").
    public static func deadlineText(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date)
    }

    /// One line holding it, when a session that trains `skill` resets its
    /// grace and the wording is settled — `nil` for Flexibility, whose XP
    /// rate D2 says to wait for before writing one. Never says "session" or
    /// "train": both are in `DisplayCopyPolicy.Banned.schedules`, which
    /// applies to this copy the same as everywhere else in the app.
    static func practiceHint(for skill: Skill) -> String? {
        switch skill {
        case .prayer: "A few mindful minutes holds it."
        case .flexibility: nil
        default:
            switch skill.category {
            case .cardio: "Any cardio effort holds it."
            case .lifting: "Any lifting effort holds it."
            case .passive: nil
            }
        }
    }

    public static func make(
        skills: [WorkoutOutcomeSkillProgression],
        forecastAt: Date
    ) throws -> WorkoutOutcomePresentationPayload {
        try DecayDigest.validate(skills: skills)
        let deadline = deadlineText(forecastAt)
        let names = skills.map { $0.skill.displayName }
        let title: String
        let body: String
        switch skills.count {
        case 1:
            title = "\(names[0]) is fading"
            let row = skills[0]
            let hint = practiceHint(for: row.skill) ?? "unless you practise."
            body = "Level \(row.levelBefore) drops to \(row.levelAfter) by \(deadline). \(hint)"
        case 2:
            title = "\(names[0]) and \(names[1]) are fading"
            body = "Both drop a level by \(deadline) unless you practise them."
        default:
            title = "\(names[0]), \(names[1]) and \(names.count - 2) more are fading"
            body = "All \(names.count) drop a level by \(deadline) unless you practise them."
        }
        return try WorkoutOutcomePresentationPayload(contentVersion: 1, category: .decayWarning,
            categoryIdentifier: .decayWarning, title: title, body: body,
            // The first at-risk skill's own artwork, not the generic book
            // (D2). `nt-level-up-art-payload`'s notification-thumbnail
            // attachment is level-up-specific (`LevelUpNotificationPreview
            // .parse` hard-requires the level-up category and a final-level
            // field decay has no equivalent of) and is not reused here
            // in this pass; recorded as a follow-up in the PR body.
            // [ASSUMPTION]
            iconToken: .skill(skills[0].skill), actionIdentifier: .viewSkill, actionTitle: "View skills",
            route: .workoutOutcome).validated()
    }
}
