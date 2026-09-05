import Foundation

/// Pure per-skill XP decay maths. No I/O, no clock reads, no state: every
/// entry point takes the dates and totals it needs and returns a number.
///
/// `ironroad-app-spec.md`'s *Atrophy* section: "Unlike RuneScape, levels
/// fall. Standing still requires work, which is the whole point." The rate
/// differs by system because detraining does — strength is sticky, aerobic
/// capacity is not — so the spec gives four calibrated rows rather than one
/// constant, and every number from that table lives in `Rules` and nowhere
/// else in this file.
public enum SkillDecay {

    /// One row of the spec's table: how long a skill can go unfed, how fast
    /// it falls once decay starts, and how far it can fall.
    public struct GroupRules: Sendable, Equatable {
        /// Days a skill can go unfed before decay starts.
        public var graceDays: Double
        /// Days for the XP above the floor to halve, once past grace.
        public var halfLifeDays: Double
        /// How many levels below peak the skill can fall, at most.
        public var floorLevelsBelowPeak: Int

        public init(graceDays: Double, halfLifeDays: Double, floorLevelsBelowPeak: Int) {
            self.graceDays = graceDays
            self.halfLifeDays = halfLifeDays
            self.floorLevelsBelowPeak = floorLevelsBelowPeak
        }
    }

    /// The spec's *Atrophy* table, one `GroupRules` per row.
    ///
    /// Lifting's eleven skills share one row. Endurance and conditioning
    /// share `cardio`. Flexibility and prayer are both `Skill.Category
    /// .passive` — `Skill` has no finer-grained category — but the spec
    /// gives them different numbers, so each keeps its own named field
    /// rather than being folded into one "passive" row that would average
    /// them incorrectly.
    public struct Rules: Sendable, Equatable {
        public var lifting: GroupRules
        public var cardio: GroupRules
        public var flexibility: GroupRules
        public var prayer: GroupRules

        public init(
            lifting: GroupRules = GroupRules(
                graceDays: 21, halfLifeDays: 28, floorLevelsBelowPeak: 12
            ),
            cardio: GroupRules = GroupRules(
                graceDays: 7, halfLifeDays: 28, floorLevelsBelowPeak: 25
            ),
            flexibility: GroupRules = GroupRules(
                graceDays: 7, halfLifeDays: 42, floorLevelsBelowPeak: 20
            ),
            prayer: GroupRules = GroupRules(
                graceDays: 14, halfLifeDays: 56, floorLevelsBelowPeak: 15
            )
        ) {
            self.lifting = lifting
            self.cardio = cardio
            self.flexibility = flexibility
            self.prayer = prayer
        }

        public static let `default` = Rules()

        /// Which row governs `skill`. Exhaustive over `Skill`, not
        /// `Skill.Category`, precisely because the category alone cannot
        /// distinguish flexibility from prayer.
        public func group(for skill: Skill) -> GroupRules {
            switch skill {
            case .flexibility: return flexibility
            case .prayer: return prayer
            case .endurance, .conditioning: return cardio
            case .chest, .back, .shoulders, .biceps, .triceps, .forearms,
                 .quads, .hamstrings, .glutes, .calves, .core:
                return lifting
            }
        }
    }

    private static let secondsPerDay: Double = 86_400

    /// The XP `skill` should hold at `evaluatedAt`, given its all-time peak
    /// (`earned + granted` — decay never lowers it) and when it was last fed
    /// by a real session.
    ///
    /// Unchanged inside grace, because nothing decays there — the formula
    /// only ever runs on `peakXP` itself, never on some separately-tracked
    /// "value at grace end", because nothing can have changed `peakXP`
    /// between a session and the moment its own grace ends without also
    /// pushing `lastFedAt` forward and restarting grace. Past grace:
    ///
    /// ```
    /// floor + (peakXP − floor) × 0.5^(daysPastGrace / halfLife)
    /// ```
    ///
    /// `floor` is the XP for `peakLevel − floorLevelsBelowPeak` (clamped to
    /// level 1). Monotonic in elapsed time by construction — `0.5^x` only
    /// shrinks as `x` grows — so the projection is path-independent:
    /// evaluating once at day 30 or once a day for 30 days lands on the same
    /// target, which is what makes a restart or a long QA clock advance safe
    /// to catch up in one go.
    public static func projection(
        peakXP: Double,
        lastFedAt: Date,
        evaluatedAt: Date,
        rules: GroupRules
    ) -> Double {
        guard peakXP.isFinite, peakXP > 0 else { return 0 }

        let elapsedSeconds = evaluatedAt.timeIntervalSince(lastFedAt)
        let elapsedDays = max(0, elapsedSeconds / secondsPerDay)
        guard elapsedDays > rules.graceDays else { return peakXP }

        let peakLevel = level(forXP: peakXP)
        let floorLevel = max(LevelCurve.minimumLevel, peakLevel - rules.floorLevelsBelowPeak)
        let floorXP = Double(LevelCurve.xp(forLevel: floorLevel))
        guard peakXP > floorXP else { return floorXP }

        let daysPastGrace = elapsedDays - rules.graceDays
        // The half-life base is the definition of "half-life", not a
        // spec-calibrated figure — it is the same `0.5` for every skill, so
        // it is not a field of `Rules`; only `halfLifeDays` (how many days
        // per halving) varies by group and lives there.
        let ratio = pow(0.5, daysPastGrace / rules.halfLifeDays)
        return floorXP + (peakXP - floorXP) * ratio
    }

    /// How much XP `skill` should lose between now and `evaluatedAt`: the
    /// gap between its current total and the projection, never negative.
    ///
    /// A session that raised `peakXP` since the last evaluation already
    /// restores the gap on its own — `currentTotal` is `peakXP` minus
    /// whatever decay has already been appended, and `peakXP` only grows —
    /// so this function needs no separate "decayed so far" input to avoid
    /// double-counting; the caller's `currentTotal` already reflects it.
    public static func amountToRemove(
        currentTotal: Double,
        peakXP: Double,
        lastFedAt: Date,
        evaluatedAt: Date,
        rules: GroupRules
    ) -> Double {
        let target = projection(
            peakXP: peakXP, lastFedAt: lastFedAt, evaluatedAt: evaluatedAt, rules: rules
        )
        return max(0, currentTotal - target)
    }

    /// `LevelCurve.level(forXP:)` takes `Int`; a huge-but-finite peak (a
    /// generous grant, a fuzz value) must clamp rather than trap the
    /// `Double` -> `Int` conversion. Mirrors `SkillPayload.init(totals:)`'s
    /// identical guard at the display boundary.
    private static func level(forXP xp: Double) -> Int {
        let maximumLevelXP = Double(LevelCurve.xp(forLevel: LevelCurve.maximumLevel))
        if xp >= maximumLevelXP { return LevelCurve.maximumLevel }
        guard xp.isFinite, xp > 0 else { return LevelCurve.minimumLevel }
        return LevelCurve.level(forXP: Int(xp.rounded(.down)))
    }
}
