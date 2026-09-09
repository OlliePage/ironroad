import Foundation

/// `it-quests`: a generated micro-challenge, earned as an uncommon session
/// drop and judged automatically from later workouts' immutable traces.
/// Decision 20 removed its original seven-day expiry: an issued scroll now
/// lives until it is completed, never on a clock of its own. The spec's own
/// examples ("three sets above 85% on any horizontal push", "a hike with
/// 400 m of ascent") — the hike needs HealthKit and cardio XP, which do not
/// exist yet, so every template here is judgeable from `workout_set`,
/// `workout_set_xp` and `workout_log` alone (lifting only).
///
/// Where a clue scroll's row lives, and how it is issued, judged and read,
/// is `IronroadPersistence`'s (`SQLiteClueScrollStore`); everything here is
/// the pure rules that decide what a scroll asks for and whether a session
/// satisfies it.

/// Where a scroll came from: a session's winning roll, or a world event node
/// (`wd-nodes`'s seam, Decision 7). Both share one table and one cap.
public enum ClueScrollSource: String, Sendable, Equatable, Codable {
    case session
    case event
}

/// What happened when a session's winning roll tried to issue a scroll
/// (fixer pass L2) — reported by `IronroadPersistence`'s issue step, up
/// through `WorkoutScoreStore.commit`'s own return, so a capped win can be
/// logged rather than silently vanishing. `.lost` is the roll itself never
/// winning (the processor never even calls the issue step); `.capped` and
/// `.nothingEligible` are the issue step's own two ways of declining a
/// winning roll; `.issued` carries the `sourceRef` the scroll was issued
/// against.
public enum ClueScrollIssueOutcome: Sendable, Equatable {
    case issued(ref: String)
    case capped
    case nothingEligible
    case lost
}

/// The four generated challenges, in the fixed order `ClueScrollTemplates
/// .all` draws them and the plan's own table lists them.
public enum ClueScrollTemplateID: String, Sendable, Equatable, Codable, CaseIterable {
    case setsOnSkill = "sets_on_skill"
    case untrainedSkills = "untrained_skills"
    case volumeOnSkill = "volume_on_skill"
    /// Decision 20 deleted the clock, so there is no window to be "in".
    /// The count runs from the scroll's own `issuedAt` to now, unbounded.
    case sessionsSinceIssue = "sessions_since_issue"
}

/// Wire-facing constants for `GET /quests`, named so a reviewer finds the
/// bound here rather than inline. The odds and every generation number live
/// on `ClueScrollRules`.
public enum ClueScrollConstants {
    /// `GET /quests`'s `completed` list never reports more than this,
    /// newest first. `active` is not bounded here: it is already bounded
    /// structurally by `ClueScrollRules.maximumActiveScrolls`.
    public static let maximumListed = 50
    /// Seconds in a calendar day, for `historyDays` and `untrainedDays`.
    public static let secondsPerDay: Double = 86_400
}

/// Every number a clue scroll's generation or odds ever reads.
///
/// **Assumption**: every field below, per the plan's Decision 1 and 2 — the
/// spec fixes the shape ("uncommon", "7-day expiry", "collect enough of a
/// set"-style vagueness), not these figures. Ollie may want to tune any of
/// them.
public struct ClueScrollRules: Sendable, Equatable {
    /// The odds cap, reached at the same 1,250 base XP cap point as every
    /// other session-drop entry (uncommon).
    public var maximumChance: Double
    /// `chance = min(maximumChance, baseWorkoutXP / baseXPPerUnitChance)`.
    public var baseXPPerUnitChance: Double
    /// Decision 20: one scroll open at a time. No new scroll drops while one
    /// is live. The cap gates issuance only — a database that predates this
    /// change may hold more than one incomplete scroll, and those are left
    /// alone rather than cancelled.
    public var maximumActiveScrolls: Int
    /// The lifting history window `ClueScrollHistory` aggregates over: best
    /// single-session scored-set count and volume per skill, and session
    /// count.
    public var historyDays: Double
    /// The window `untrained_skills` and its own condition text read: a
    /// skill not trained in this many days counts as untrained.
    public var untrainedDays: Double
    /// `sets_on_skill`'s drawn set count.
    public var setsRange: ClosedRange<Int>
    /// `untrained_skills`'s drawn skill count, capped at the number of
    /// untrained lifting skills actually available.
    public var untrainedRange: ClosedRange<Int>
    /// `volume_on_skill`'s target multiplier over the skill's best session
    /// volume in the window.
    public var volumeTargetMultiplier: Double
    /// `volume_on_skill`'s target is rounded up to this many kg.
    public var volumeRounding: Double
    /// `sessions_since_issue`'s drawn session count.
    public var sessionsRange: ClosedRange<Int>
    /// How many fragments of the reward's chosen set a completed scroll
    /// pays out.
    public var rewardFragments: Int

    public init(
        maximumChance: Double = 0.10,
        baseXPPerUnitChance: Double = 12_500,
        maximumActiveScrolls: Int = 1,
        historyDays: Double = 90,
        untrainedDays: Double = 30,
        setsRange: ClosedRange<Int> = 8...15,
        untrainedRange: ClosedRange<Int> = 2...4,
        volumeTargetMultiplier: Double = 1.10,
        volumeRounding: Double = 50,
        sessionsRange: ClosedRange<Int> = 3...4,
        rewardFragments: Int = 2
    ) {
        self.maximumChance = maximumChance
        self.baseXPPerUnitChance = baseXPPerUnitChance
        self.maximumActiveScrolls = maximumActiveScrolls
        self.historyDays = historyDays
        self.untrainedDays = untrainedDays
        self.setsRange = setsRange
        self.untrainedRange = untrainedRange
        self.volumeTargetMultiplier = volumeTargetMultiplier
        self.volumeRounding = volumeRounding
        self.sessionsRange = sessionsRange
        self.rewardFragments = rewardFragments
    }

    public static let `default` = ClueScrollRules()

    public enum ValidationError: Error, Sendable, Equatable {
        case invalidMaximumChance
        case invalidBaseXPPerUnitChance
        case invalidMaximumActiveScrolls
        case invalidHistoryDays
        case invalidUntrainedDays
        case invalidSetsRange
        case invalidUntrainedRange
        case invalidVolumeTargetMultiplier
        case invalidVolumeRounding
        case invalidSessionsRange
        case invalidRewardFragments
    }

    /// Refuses a rules value with a non-finite, zero, negative or
    /// out-of-shape field. Kept as a throwing method, not an `init`
    /// precondition, the same reason `ShopRules.validate()` gives.
    public func validate() throws(ValidationError) {
        guard maximumChance.isFinite, maximumChance > 0, maximumChance <= 1 else {
            throw .invalidMaximumChance
        }
        guard baseXPPerUnitChance.isFinite, baseXPPerUnitChance > 0 else {
            throw .invalidBaseXPPerUnitChance
        }
        guard maximumActiveScrolls > 0 else { throw .invalidMaximumActiveScrolls }
        guard historyDays.isFinite, historyDays > 0 else { throw .invalidHistoryDays }
        guard untrainedDays.isFinite, untrainedDays > 0 else { throw .invalidUntrainedDays }
        guard setsRange.lowerBound > 0 else { throw .invalidSetsRange }
        guard untrainedRange.lowerBound > 0 else { throw .invalidUntrainedRange }
        guard volumeTargetMultiplier.isFinite, volumeTargetMultiplier > 0 else {
            throw .invalidVolumeTargetMultiplier
        }
        // `>= 1`, not merely `> 0` (fixer pass L9): a fractional rounding
        // (e.g. 0.5) survives `validate()` but truncates to `Int(0)` in
        // `VolumeOnSkillTemplate.draw`'s `Int(rawTarget / volumeRounding)`
        // multiplication whenever that division rounds down to zero,
        // producing a `target` of 0 that violates `clue_scroll`'s own
        // `CHECK (target > 0)` and fails the whole score transaction, not
        // merely the scroll.
        guard volumeRounding.isFinite, volumeRounding >= 1 else { throw .invalidVolumeRounding }
        guard sessionsRange.lowerBound > 0 else { throw .invalidSessionsRange }
        guard rewardFragments > 0 else { throw .invalidRewardFragments }
    }

    /// `min(maximumChance, baseWorkoutXP / baseXPPerUnitChance)` — the same
    /// shape every other roll in the game uses. Equipment cannot improve
    /// this: callers always pass the unmodified `baseWorkoutXP`.
    public func chance(baseWorkoutXP: Double) -> Double {
        guard baseWorkoutXP.isFinite, baseWorkoutXP > 0 else { return 0 }
        return min(maximumChance, baseWorkoutXP / baseXPPerUnitChance)
    }
}

/// One session's aggregate, as later used to judge every active scroll
/// against it. "Scored set" is `workout_set.is_scored = 1`; a set's skill is
/// every `workout_set_xp.skill` row it has, so a set attributed to two
/// skills counts fully for each — the same rule XP attribution already
/// uses. Volume is `weight_kg × repetitions` over scored sets attributed to
/// the skill.
public struct ClueScrollSession: Sendable, Equatable {
    public let scoredSetCountBySkill: [Skill: Int]
    public let volumeBySkill: [Skill: Double]
    /// Every skill with at least one scored set this session, derived from
    /// `scoredSetCountBySkill` rather than duplicated by a caller.
    public let skillsTouched: Set<Skill>

    public init(scoredSetCountBySkill: [Skill: Int], volumeBySkill: [Skill: Double]) {
        self.scoredSetCountBySkill = scoredSetCountBySkill
        self.volumeBySkill = volumeBySkill
        self.skillsTouched = Set(scoredSetCountBySkill.filter { $0.value > 0 }.keys)
    }

    /// Derives one session's facts straight from the immutable workout trace
    /// the score commit already built for `writeWorkoutHistory` — no second
    /// read of `workout_set`/`workout_set_xp` is needed for the very workout
    /// judging its own active scrolls.
    public static func from(workout: WorkoutDetailPayload) -> ClueScrollSession {
        var counts: [Skill: Int] = [:]
        var volumes: [Skill: Double] = [:]
        for exercise in workout.exercises {
            for set in exercise.sets where set.isScored {
                let volume = (set.weightKilograms ?? 0) * (set.repetitions ?? 0)
                for attribution in set.attributions {
                    guard let skill = Skill(rawValue: attribution.skill) else { continue }
                    counts[skill, default: 0] += 1
                    volumes[skill, default: 0] += volume
                }
            }
        }
        return ClueScrollSession(scoredSetCountBySkill: counts, volumeBySkill: volumes)
    }
}

/// The user's recent lifting history, as a template's eligibility and
/// parameter draw read it. Computed over `ClueScrollRules.historyDays`,
/// excluding the very workout currently being scored (so a session cannot
/// bias the target it might itself be measured against).
public struct ClueScrollHistory: Sendable, Equatable {
    public struct SkillHistory: Sendable, Equatable {
        public let skill: Skill
        public let bestSessionSetCount: Int
        public let bestSessionVolume: Double

        public init(skill: Skill, bestSessionSetCount: Int, bestSessionVolume: Double) {
            self.skill = skill
            self.bestSessionSetCount = bestSessionSetCount
            self.bestSessionVolume = bestSessionVolume
        }
    }

    /// Lifting skills trained at least once in the window, each skill's best
    /// single-session scored-set count and best single-session volume.
    public let liftingSkills: [SkillHistory]
    /// Lifting skills trained at all within `untrainedDays`.
    public let trainedRecentlySkills: Set<Skill>
    /// How many sessions (scored workouts) fall in the window.
    public let sessionCount: Int

    public init(
        liftingSkills: [SkillHistory],
        trainedRecentlySkills: Set<Skill>,
        sessionCount: Int
    ) {
        self.liftingSkills = liftingSkills
        self.trainedRecentlySkills = trainedRecentlySkills
        self.sessionCount = sessionCount
    }
}

/// One instantiated template's drawn values. `skill` is set for the two
/// single-skill templates; `skills` for `untrained_skills`; `windowDays`
/// only feeds `untrained_skills`'s own condition text (so the day count
/// stays sourced from `ClueScrollRules.untrainedDays` at draw time, never
/// retyped as a bare literal in prose).
public struct ClueScrollParameters: Sendable, Equatable, Codable {
    public let skill: Skill?
    public let skills: [Skill]
    public let target: Int
    public let windowDays: Int

    public init(skill: Skill? = nil, skills: [Skill] = [], target: Int, windowDays: Int = 0) {
        self.skill = skill
        self.skills = skills
        self.target = target
        self.windowDays = windowDays
    }
}

/// A registered challenge shape: how to tell whether it can be drawn at all,
/// how to draw its concrete parameters, how to render its condition text,
/// and how to score one session against it once issued.
public protocol ClueScrollTemplate: Sendable {
    var id: ClueScrollTemplateID { get }

    /// Whether at least one valid parameter draw exists for this user's
    /// history. A template that fails this is skipped entirely.
    func eligible(history: ClueScrollHistory, rules: ClueScrollRules) -> Bool

    /// Draws this template's concrete parameters, consuming the caller's
    /// stream. `nil` only as a defensive fallback when `eligible` was true
    /// but no valid draw actually exists — the caller treats that exactly
    /// like "no scroll issued", never by trying another template.
    func draw(
        stream: inout SeededStream,
        history: ClueScrollHistory,
        rules: ClueScrollRules
    ) -> ClueScrollParameters?

    /// UK English, never naming a skill outside its `displayName`.
    func conditionText(params: ClueScrollParameters) -> String

    /// This session's progress towards `params.target`. Completion is
    /// `progress >= params.target`, decided by the caller.
    func progress(
        params: ClueScrollParameters,
        session: ClueScrollSession,
        sessionsInWindow: Int
    ) -> Int
}

/// "Log {n} scored efforts for {skill} in one sitting" — `n` from
/// `setsRange`, skill drawn from the eligible lifting skills. Worded
/// "efforts", not "sets" (fixer pass M1): a deliberate style choice, not
/// one any scan currently enforces. `ClueScrollsTests
/// .conditionTextPassesBannedWordScan` runs this text through
/// `FightSurfaceStyle`, whose `bannedWords` bans "set" but not "sets"
/// (`FightSurfaceStyleTests.stemmingWasRevertedBecauseAnExistingRegistryStringWouldFail`
/// asserts `violations(in: "Three sets of ten").isEmpty`); and under
/// `DisplayCopyPolicy`, `clueScrolls` is a `.quest` context, exempt from
/// `counts` (`set`/`sets`/`rep`/`reps`) entirely. Either scan would let
/// "sets" straight through — this wording is chosen, not caught.
struct SetsOnSkillTemplate: ClueScrollTemplate {
    let id: ClueScrollTemplateID = .setsOnSkill

    func eligible(history: ClueScrollHistory, rules: ClueScrollRules) -> Bool {
        !history.liftingSkills.isEmpty
    }

    func draw(
        stream: inout SeededStream,
        history: ClueScrollHistory,
        rules: ClueScrollRules
    ) -> ClueScrollParameters? {
        guard !history.liftingSkills.isEmpty else { return nil }
        let skill = history.liftingSkills[stream.draw(0, history.liftingSkills.count - 1)].skill
        let target = stream.draw(rules.setsRange.lowerBound, rules.setsRange.upperBound)
        return ClueScrollParameters(skill: skill, target: target)
    }

    func conditionText(params: ClueScrollParameters) -> String {
        "Log \(params.target) scored efforts for \(params.skill?.displayName ?? "") in one sitting"
    }

    func progress(
        params: ClueScrollParameters, session: ClueScrollSession, sessionsInWindow: Int
    ) -> Int {
        guard let skill = params.skill else { return 0 }
        return session.scoredSetCountBySkill[skill] ?? 0
    }
}

/// "One sitting reaching {k} of these skills you have left alone for {days}
/// days" — `k` from `untrainedRange`, capped at the number of untrained
/// lifting skills. `params.skills` carries the FULL candidate set (every
/// untrained lifting skill at issue, not merely `k` of them, fixer pass H2):
/// the condition names a count, not a fixed list, so any `k` of the
/// candidates satisfy it, and counting only an arbitrarily pre-chosen subset
/// made the printed condition false. Ineligible for a brand-new account with
/// no lifting history at all (fixer pass L6): "skills you have left alone"
/// presumes skills that were once touched.
struct UntrainedSkillsTemplate: ClueScrollTemplate {
    let id: ClueScrollTemplateID = .untrainedSkills

    private func candidates(history: ClueScrollHistory) -> [Skill] {
        Skill.lifting.filter { !history.trainedRecentlySkills.contains($0) }
    }

    func eligible(history: ClueScrollHistory, rules: ClueScrollRules) -> Bool {
        !history.liftingSkills.isEmpty
            && candidates(history: history).count >= rules.untrainedRange.lowerBound
    }

    func draw(
        stream: inout SeededStream,
        history: ClueScrollHistory,
        rules: ClueScrollRules
    ) -> ClueScrollParameters? {
        guard !history.liftingSkills.isEmpty else { return nil }
        let pool = candidates(history: history)
        guard pool.count >= rules.untrainedRange.lowerBound else { return nil }
        let effectiveUpper = min(rules.untrainedRange.upperBound, pool.count)
        let target = stream.draw(rules.untrainedRange.lowerBound, effectiveUpper)
        return ClueScrollParameters(
            skills: pool, target: target, windowDays: Int(rules.untrainedDays)
        )
    }

    func conditionText(params: ClueScrollParameters) -> String {
        "One sitting reaching \(params.target) of these skills you have left alone for " +
            "\(params.windowDays) days"
    }

    /// Any `target` of the FULL candidate set counts — not merely the
    /// specific skills a fixed random subset once happened to name.
    func progress(
        params: ClueScrollParameters, session: ClueScrollSession, sessionsInWindow: Int
    ) -> Int {
        params.skills.filter { session.skillsTouched.contains($0) }.count
    }
}

/// "Move {v} kg for {skill} in one sitting" — `v` is `volumeTargetMultiplier`
/// times the skill's best session volume in the window, rounded up to
/// `volumeRounding` kg; ineligible without any skill carrying volume
/// history. `kg` is fine here even though it is a banned load word:
/// clue scrolls are `DisplayCopyPolicy.ContextTier.quest`
/// (`DisplayCopyRegistry.swift`'s "clueScrolls", listed in
/// `DisplayCopyPolicy.Contexts.quest`) — coordinator ruling on this task's
/// report — which is exempt from `loads` and `counts`: a quest may name a
/// skill and a numeric target, it just may never name the movement to use.
struct VolumeOnSkillTemplate: ClueScrollTemplate {
    let id: ClueScrollTemplateID = .volumeOnSkill

    private func candidates(history: ClueScrollHistory) -> [ClueScrollHistory.SkillHistory] {
        history.liftingSkills.filter { $0.bestSessionVolume > 0 }
    }

    func eligible(history: ClueScrollHistory, rules: ClueScrollRules) -> Bool {
        !candidates(history: history).isEmpty
    }

    func draw(
        stream: inout SeededStream,
        history: ClueScrollHistory,
        rules: ClueScrollRules
    ) -> ClueScrollParameters? {
        let pool = candidates(history: history)
        guard !pool.isEmpty else { return nil }
        let entry = pool[stream.draw(0, pool.count - 1)]
        let rawTarget = entry.bestSessionVolume * rules.volumeTargetMultiplier
        let target = Int((rawTarget / rules.volumeRounding).rounded(.up)) * Int(rules.volumeRounding)
        return ClueScrollParameters(skill: entry.skill, target: target)
    }

    func conditionText(params: ClueScrollParameters) -> String {
        "Move \(params.target) kg for \(params.skill?.displayName ?? "") in one sitting"
    }

    func progress(
        params: ClueScrollParameters, session: ClueScrollSession, sessionsInWindow: Int
    ) -> Int {
        guard let skill = params.skill else { return 0 }
        return Int((session.volumeBySkill[skill] ?? 0).rounded(.down))
    }
}

/// "Log {n} sittings" — `n` from `sessionsRange`. Always eligible: a
/// brand-new account can still take this one. Worded "sittings", not
/// "sessions" (fixer pass M1, same stemming reason as `SetsOnSkillTemplate`'s
/// own comment above). Decision 20 deleted the scroll's own clock, so the
/// old condition text ("...before this scroll perishes") would no longer be
/// true; the count now simply runs from issue to completion, unbounded.
struct SessionsInWindowTemplate: ClueScrollTemplate {
    let id: ClueScrollTemplateID = .sessionsSinceIssue

    func eligible(history: ClueScrollHistory, rules: ClueScrollRules) -> Bool { true }

    func draw(
        stream: inout SeededStream,
        history: ClueScrollHistory,
        rules: ClueScrollRules
    ) -> ClueScrollParameters? {
        ClueScrollParameters(
            target: stream.draw(rules.sessionsRange.lowerBound, rules.sessionsRange.upperBound)
        )
    }

    func conditionText(params: ClueScrollParameters) -> String {
        "Log \(params.target) sittings"
    }

    func progress(
        params: ClueScrollParameters, session: ClueScrollSession, sessionsInWindow: Int
    ) -> Int {
        sessionsInWindow
    }
}

/// The registry, in the plan's own table order — also the order
/// `ClueScrollGenerator` considers them.
public enum ClueScrollTemplates {
    public static let all: [any ClueScrollTemplate] = [
        SetsOnSkillTemplate(),
        UntrainedSkillsTemplate(),
        VolumeOnSkillTemplate(),
        SessionsInWindowTemplate()
    ]

    /// Safe by construction: every `ClueScrollTemplateID` case has exactly
    /// one entry in `all`.
    public static func template(for id: ClueScrollTemplateID) -> any ClueScrollTemplate {
        // swiftlint:disable:next force_unwrapping
        all.first { $0.id == id }!
    }
}

/// One generated scroll, before it is stamped with an id or dates —
/// `SQLiteClueScrollStore.issue`/`grant` add those.
public struct GeneratedClueScroll: Sendable, Equatable {
    public let templateID: ClueScrollTemplateID
    public let conditionText: String
    public let params: ClueScrollParameters
    public let target: Int
    public let rewardItemID: ItemID
    public let rewardQuantity: Int
}

/// Deterministic generation from the workout (or event) that issues a
/// scroll: a retried ingest, or the same event leg walked twice, generates
/// the identical scroll, and `UNIQUE (user_id, source, source_ref)` makes a
/// second write a no-op regardless.
public enum ClueScrollGenerator {
    /// Draws from `SeededStream(seed:, name: "clue:<sourceRef>")` — one
    /// draw to pick among the eligible templates (equal odds, the
    /// `FragmentSets` precedent), then that template's own draws, then one
    /// more to pick the reward's fragment set. `seed` is
    /// `FNV1a64.hash(user.rawValue.utf8)`, the caller's job to supply.
    public static func generate(
        seed: UInt64,
        sourceRef: String,
        history: ClueScrollHistory,
        rules: ClueScrollRules = .default
    ) -> GeneratedClueScroll? {
        var stream = SeededStream(seed: seed, name: "clue:\(sourceRef)")
        let eligible = ClueScrollTemplates.all.filter { $0.eligible(history: history, rules: rules) }
        guard !eligible.isEmpty else { return nil }
        let template = eligible[stream.draw(0, eligible.count - 1)]
        guard let params = template.draw(stream: &stream, history: history, rules: rules) else {
            return nil
        }

        let sets = FragmentSets.all
        let rewardSet = sets[stream.draw(0, sets.count - 1)]
        return GeneratedClueScroll(
            templateID: template.id,
            conditionText: template.conditionText(params: params),
            params: params,
            target: params.target,
            rewardItemID: rewardSet.itemID,
            rewardQuantity: rules.rewardFragments
        )
    }
}

/// A persisted scroll, as the commit path and `GET /quests` both read it.
public struct ClueScrollRecord: Sendable, Equatable {
    public let id: Int64
    public let source: ClueScrollSource
    public let sourceRef: String
    public let templateID: ClueScrollTemplateID
    public let params: ClueScrollParameters
    public let conditionText: String
    public let target: Int
    public let issuedAt: Date
    public let completedAt: Date?
    public let completedWorkoutID: String?
    public let rewardItemID: ItemID
    public let rewardQuantity: Int

    public init(
        id: Int64,
        source: ClueScrollSource,
        sourceRef: String,
        templateID: ClueScrollTemplateID,
        params: ClueScrollParameters,
        conditionText: String,
        target: Int,
        issuedAt: Date,
        completedAt: Date?,
        completedWorkoutID: String?,
        rewardItemID: ItemID,
        rewardQuantity: Int
    ) {
        self.id = id
        self.source = source
        self.sourceRef = sourceRef
        self.templateID = templateID
        self.params = params
        self.conditionText = conditionText
        self.target = target
        self.issuedAt = issuedAt
        self.completedAt = completedAt
        self.completedWorkoutID = completedWorkoutID
        self.rewardItemID = rewardItemID
        self.rewardQuantity = rewardQuantity
    }
}

/// Scores one session against one active scroll. Completion is decided by
/// the caller (`progress >= scroll.target`), never here.
public enum ClueScrollJudge {
    public static func evaluate(
        scroll: ClueScrollRecord,
        session: ClueScrollSession,
        sessionsInWindow: Int
    ) -> Int {
        ClueScrollTemplates.template(for: scroll.templateID).progress(
            params: scroll.params, session: session, sessionsInWindow: sessionsInWindow
        )
    }
}
