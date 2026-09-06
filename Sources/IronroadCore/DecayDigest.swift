import Foundation

/// One skill's decay position at an instant, as the digest needs to see it.
/// Deliberately the minimum: the digest counts, so it must not be handed
/// anything it could accidentally name (decision 23).
public struct DecaySkillState: Sendable, Equatable {
    public let skill: Skill
    public let peakXP: Double
    public let currentXP: Double
    public let lastFedAt: Date

    public init(skill: Skill, peakXP: Double, currentXP: Double, lastFedAt: Date) {
        self.skill = skill
        self.peakXP = peakXP
        self.currentXP = currentXP
        self.lastFedAt = lastFedAt
    }
}

/// Every number decision 23 left open.
public struct DecayDigestConstants: Sendable, Equatable {
    /// How close to the end of grace a skill must be to count as at risk.
    /// **Assumption:** decision 23 fixes the cadence, not this threshold.
    public var warningDays: Double
    /// The rolling window the cadence rule enforces: at most one digest in
    /// any `minimumDaysBetweenDigests`. **Assumption on the boundary only** —
    /// decision 23 says "at most one push a week", and this is that week.
    public var minimumDaysBetweenDigests: Double

    public init(warningDays: Double = 3, minimumDaysBetweenDigests: Double = 7) {
        self.warningDays = warningDays
        self.minimumDaysBetweenDigests = minimumDaysBetweenDigests
    }

    public static let `default` = DecayDigestConstants()
}

/// What the digest says. No skill, no muscle, no movement: a count and a
/// gap. Decision 23 — the tile markers and the inbox carry the detail.
public struct DecayDigestFacts: Sendable, Equatable {
    public let skillsSlipping: Int
    public let skillsAtRisk: Int
    public let daysSinceMostRecentSession: Int

    public init(skillsSlipping: Int, skillsAtRisk: Int, daysSinceMostRecentSession: Int) {
        self.skillsSlipping = skillsSlipping
        self.skillsAtRisk = skillsAtRisk
        self.daysSinceMostRecentSession = daysSinceMostRecentSession
    }
}

public enum DecayDigest {
    /// `nil` when there is nothing to say. A skill counts as *slipping* when
    /// it is past its group's grace and its projection at `date` is strictly
    /// below its current total — a skill already resting on its floor has
    /// nowhere left to fall and is not news. It counts as *at risk* when it
    /// is inside grace but within `warningDays` of leaving it.
    public static func facts(
        states: [DecaySkillState],
        at date: Date,
        rules: SkillDecay.Rules,
        constants: DecayDigestConstants = .default
    ) -> DecayDigestFacts? {
        var slipping = 0
        var atRisk = 0
        var mostRecent: Date?

        for state in states {
            let group = rules.group(for: state.skill)
            let elapsedDays = max(0, date.timeIntervalSince(state.lastFedAt) / 86_400)
            if mostRecent == nil || state.lastFedAt > mostRecent! { mostRecent = state.lastFedAt }

            if elapsedDays > group.graceDays {
                let projected = SkillDecay.projection(
                    peakXP: state.peakXP,
                    lastFedAt: state.lastFedAt,
                    evaluatedAt: date,
                    rules: group
                )
                if projected < state.currentXP { slipping += 1 }
            } else if elapsedDays >= group.graceDays - constants.warningDays {
                atRisk += 1
            }
        }

        guard slipping > 0 || atRisk > 0 else { return nil }
        // Reaching here means at least one state tripped a branch, so
        // `mostRecent` was assigned on that iteration and the `?? 0` arm cannot
        // run. It is written rather than force-unwrapped because the compiler
        // cannot see that, and a zero gap is the harmless answer if the
        // reasoning above ever stops holding.
        //
        // The count truncates: 6.99 elapsed days is six, because the digest
        // reports days that have fully passed, not days rounded to.
        let gap = mostRecent.map { max(0, Int(date.timeIntervalSince($0) / 86_400)) } ?? 0
        return DecayDigestFacts(
            skillsSlipping: slipping, skillsAtRisk: atRisk, daysSinceMostRecentSession: gap
        )
    }
}
