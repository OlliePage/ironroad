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

/// Immutable forecast receipt. Full skill detail belongs in the inbox; its
/// push presentation names the skill(s) at risk (`nt-decay-warning-ux`, D1
/// and D2 — reverses decision 23's "counting rather than naming" rule): one
/// push per digest names up to two skills by name and a count of the rest
/// ("Prayer, Chest and 2 more are in atrophy"), never a bare number. Third
/// review, should-fix: this used to cite Ollie's answer (b), which is a
/// different decision — several *quiet-hours* notifications held overnight
/// being sent as themselves at 6am rather than merged, `nt-quiet-hours`'s
/// concern (PR #165), not this digest's.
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

    /// `forecastAt`'s weekday name in Europe/London ("Friday") — the push,
    /// the receipt and both the phone and Watch on-device headings all name
    /// their deadline by calling this one function, so every line on a
    /// receipt always names the same day (third review, should-fix: the
    /// Watch heading and `PhoneWorkoutOutcomeScreen`'s "NOW → …" heading
    /// previously disagreed with this text, one reading UTC and the other
    /// the device's own zone).
    ///
    /// D1 asks for the deadline "in the phone's local time"; per-device
    /// time zone is `nt-quiet-hours`'s plumbing to land (device
    /// registration carrying it, per that spec), not built on this branch.
    /// Europe/London is the fallback zone that spec already settled on, and
    /// using it here — rather than UTC — keeps this function both pure
    /// (`validated()` still recomputes identical copy on server and every
    /// client) and correct for the person actually using this app: British
    /// Summer Time is accounted for, so a digest made at 23:30 UTC on a
    /// September Saturday, which is already past midnight in London, reads
    /// "Sunday", not "Saturday". [ASSUMPTION] This is still not the true
    /// local day for a device physically in another time zone — that needs
    /// `nt-quiet-hours`'s device-timezone plumbing — but it is the fixed,
    /// single zone every surface agrees on until then, which is the D1
    /// property that actually matters: no two lines on the same receipt may
    /// name different days.
    public static func deadlineText(_ date: Date) -> String {
        // Fourth review, nit: a silent GMT fallback here would roll a receipt's
        // named weekday during British Summer Time without anyone noticing —
        // the very disagreement this function exists to prevent, and one every
        // client's `validated()` would then reject as `inconsistentPresentation`.
        // Europe/London is a standard IANA zone bundled with every Swift/Foundation
        // platform this app ships on, so failing loudly here catches a broken
        // platform's tz database rather than quietly mis-naming the deadline.
        guard let londonTimeZone = TimeZone(identifier: "Europe/London") else {
            preconditionFailure("Europe/London failed to resolve; refusing to fall back to GMT and silently mis-name the decay deadline.")
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = londonTimeZone
        calendar.locale = Locale(identifier: "en_US_POSIX")
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date)
    }

    /// One true line naming exactly what resets `skill`'s grace
    /// (`SQLiteSkillDecayStore.evaluate` takes `MAX(occurred_at)` from
    /// `xp_event` for that one skill, and only that skill). Named per skill,
    /// not per `Category` (should-fix, second review): a category-level claim
    /// is false for some of its members — "Any lifting effort holds it."
    /// is wrong for Chest, since a leg-only workout earns Chest no XP, and
    /// "Any cardio effort holds it." is wrong for Conditioning, since
    /// `CardioXP` gives a below-band effort to Endurance only. "Any effort
    /// that earns `skill` XP" is true for every skill without exception, so
    /// it needs no per-skill table and never goes stale as skills are added.
    /// Never says "workout", "session" or "train": all three are in
    /// `DisplayCopyPolicy.Banned.schedules`, which applies to this copy the
    /// same as everywhere else in the app.
    static func practiceHint(for skill: Skill) -> String {
        switch skill {
        case .prayer: "A few mindful minutes holds it."
        default: "Any effort that earns \(skill.displayName) XP holds it."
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
            title = "\(names[0]) is in atrophy"
            let row = skills[0]
            body = "Level \(row.levelBefore) drops to \(row.levelAfter) by \(deadline). \(practiceHint(for: row.skill))"
        case 2:
            title = "\(names[0]) and \(names[1]) are in atrophy"
            // Never "a level": a skill can drop more than one
            // (should-fix, second review) — "are due to drop" states the
            // fact without claiming a magnitude the digest hasn't checked.
            // Never "set"/"sets" either: both are in
            // `DisplayCopyPolicy.Banned.counts`.
            body = "Both are due to drop by \(deadline) unless you practise them."
        default:
            title = "\(names[0]), \(names[1]) and \(names.count - 2) more are in atrophy"
            body = "All \(names.count) are due to drop by \(deadline) unless you practise them."
        }
        return try WorkoutOutcomePresentationPayload(contentVersion: 1, category: .decayWarning,
            categoryIdentifier: .decayWarning, title: title, body: body,
            // The first at-risk skill's own artwork, not the generic book
            // (D2, blocker-adjacent fix, second review): `NotificationArtworkPreview`
            // now carries a decay warning's `icon_token` through to the same
            // notification-thumbnail attachment path `nt-level-up-art-payload`
            // built, without the level-up-only rich content layout, which
            // stays out of scope (item (d), deferred).
            iconToken: .skill(skills[0].skill), actionIdentifier: .viewSkill, actionTitle: "View skills",
            route: .workoutOutcome).validated()
    }
}
