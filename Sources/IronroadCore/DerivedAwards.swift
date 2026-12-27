import Foundation

/// `POST /awards/derived`: XP the phone computed on-device from Health data
/// for the four HealthKit skills, submitted so it joins the append-only
/// ledger the same way a scored Hevy workout does.
///
/// `ironroad-app-spec.md`, *Architecture*: "HealthKit XP is computed
/// on-device … then written up to the shared store" and "Any future
/// HealthKit-sourced XP follows the same pattern: compute on-device, retain
/// raw Health data on-device, and submit an idempotent derived award to the
/// server." No raw Health sample ever reaches the server — only the finished
/// XP figure and the four fields that make the append idempotent and
/// auditable.
///
/// Every rule here is pure: no I/O, no clock of its own (the caller supplies
/// `now`), so both the server route and its tests can exercise it without a
/// database.

/// Every calibrated number this route depends on, named so a reviewer can
/// find each one here and nowhere else.
public struct DerivedAwardConstants: Sendable, Equatable {
    /// The most XP a single award may carry. A full day of mindful minutes
    /// at the prayer formula's 60 XP/min is 86,400, so 100,000 admits any
    /// honest day while refusing a runaway or malicious client.
    /// **Decision**, per the plan: Ollie may want to tune it.
    public var maximumXPPerAward: Double
    /// How far into the future `occurredAt` may sit before it is rejected,
    /// to absorb ordinary clock drift between phone and server without
    /// accepting a fabricated future session.
    public var maximumFutureSkewSeconds: Double
    /// The largest request body accepted, read before the body is decoded.
    public var maximumBodyBytes: Int
    /// A lowercase UUID prefixed with `derived-`, so the id can never
    /// collide with a Hevy workout id (also a UUID, without the prefix) on
    /// the shared `(workout_id, kind)` award marker.
    ///
    /// Anchored with `\A`/`\z`, not `^`/`$`: under Foundation's ICU regex
    /// engine, `$` matches immediately before a trailing line terminator
    /// (`\n`, `\r\n`, U+2028 LINE SEPARATOR, U+0085 NEXT LINE), so
    /// `"derived-<uuid>\n"` would satisfy a `^…$` pattern while still being
    /// stored as a different string from the clean id — a second client
    /// retry with a trailing newline would then mint the same session
    /// twice. `\A` and `\z` match only the true start and end of the
    /// string, with no such exception.
    public var awardIDPattern: String

    public init(
        maximumXPPerAward: Double = 100_000,
        maximumFutureSkewSeconds: Double = 300,
        maximumBodyBytes: Int = 4_096,
        awardIDPattern: String = Self.defaultAwardIDPattern
    ) {
        self.maximumXPPerAward = maximumXPPerAward
        self.maximumFutureSkewSeconds = maximumFutureSkewSeconds
        self.maximumBodyBytes = maximumBodyBytes
        self.awardIDPattern = awardIDPattern
    }

    /// The prefix every derived award id carries. The pattern below is built
    /// from this constant, and `DerivedAwards.isDerivedAwardID` reads it too,
    /// so the prefix used to mint the id, validate it and recognise it later
    /// in the two stores' reconciliation bypass can never drift apart.
    public static let awardIDPrefix = "derived-"

    public static let defaultAwardIDPattern =
        #"\A"# + NSRegularExpression.escapedPattern(for: awardIDPrefix)
            + #"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z"#

    public static let `default` = DerivedAwardConstants()
}

/// One HealthKit origin the server will accept, and which skills it may
/// feed. A registry rather than free text: it is what lets the server
/// refuse a lifting skill outright and give the session a stable, honest
/// title, rather than trusting the client to supply one.
public struct DerivedAwardSource: Sendable, Equatable, Identifiable {
    public let id: String
    /// The `workout_log` title a recorded award of this source is given.
    /// UK English, and clear of the fight's banned-vocabulary word list
    /// (`FightSurfaceStyle.bannedWords`) even though nothing in the fight ever
    /// shows it — checked once here rather than left to chance. In
    /// particular, none of these titles names its own skill: "endurance",
    /// "conditioning", "flexibility" and "session" are all on that list.
    public let title: String
    public let skills: Set<Skill>

    public init(id: String, title: String, skills: Set<Skill>) {
        self.id = id
        self.title = title
        self.skills = skills
    }
}

/// The four HealthKit-sourced skills, and nothing else. Lifting is computed
/// server-side and only server-side (HANDOVER, *Settled*), so no source here
/// may ever name a lifting skill.
public enum DerivedAwardSources {
    public static let all: [DerivedAwardSource] = [
        DerivedAwardSource(
            id: "healthkit.workout.endurance",
            title: "Steady-state effort",
            skills: [.endurance]
        ),
        DerivedAwardSource(
            id: "healthkit.workout.conditioning",
            title: "Interval effort",
            skills: [.conditioning]
        ),
        DerivedAwardSource(
            id: "healthkit.mindful-minutes",
            title: "Mindful minutes",
            skills: [.prayer]
        ),
        DerivedAwardSource(
            id: "healthkit.flexibility",
            title: "Mobility work",
            skills: [.flexibility]
        )
    ]

    private static let byID: [String: DerivedAwardSource] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.id, $0) }
    )

    public static func source(id: String) -> DerivedAwardSource? {
        byID[id]
    }
}

/// The wire request. Plain Codable, with no custom `Date` handling of its
/// own: whichever decoder the route applies decides how `occurredAt` is
/// read, exactly as `RecoveryEnergyXPAttestationPayload.computedAt` and the
/// Energy routes already do — this type does not invent a second
/// convention.
public struct DerivedAwardRequest: Codable, Sendable, Equatable {
    public let awardID: String
    public let source: String
    public let skill: Skill
    public let xp: Double
    public let occurredAt: Date
    public let formulaVersion: Int
    /// The mindful sitting behind the award, so that a player's devices are
    /// paid for it once between them: when it began, the minutes of it that
    /// earned, and the day the device counted it towards
    /// (`PrayerCredit.dayKey`). All three or none. An app from before them
    /// sends none, and its requests keep their exact bytes.
    public let startedAt: Date?
    public let creditedMinutes: Double?
    public let localDay: String?

    public init(
        awardID: String,
        source: String,
        skill: Skill,
        xp: Double,
        occurredAt: Date,
        formulaVersion: Int,
        startedAt: Date? = nil,
        creditedMinutes: Double? = nil,
        localDay: String? = nil
    ) {
        self.awardID = awardID
        self.source = source
        self.skill = skill
        self.xp = xp
        self.occurredAt = occurredAt
        self.formulaVersion = formulaVersion
        self.startedAt = startedAt
        self.creditedMinutes = creditedMinutes
        self.localDay = localDay
    }
}

/// Why a request was refused. Each case names exactly one failing field, or
/// the three that describe a sitting together, so the route can report it in
/// the `reason` field of a `derived_award_invalid` response.
public enum DerivedAwardValidationError: Error, Equatable {
    case malformedAwardID
    case unknownSource
    case skillNotFedBySource
    /// A lifting skill is never accepted, regardless of source: lifting XP
    /// is computed server-side and only server-side. Checked ahead of
    /// `skillNotFedBySource` so the blanket rule is never reported as a mere
    /// registry mismatch.
    case liftingSkill
    case invalidXP
    case xpAboveMaximum
    case occurredInTheFuture
    case invalidFormulaVersion
    /// A `healthkit.mindful-minutes` award whose `xp` exceeds a full day's
    /// ceiling under the stamped scoring version:
    /// `prayerXPPerMinute × (prayerDailyMinuteCap + prayerHalfRateMinutes /
    /// 2)`. A single session cannot legitimately exceed what a whole day of
    /// decision 8's curve pays (`docs/superpowers/specs/2026-09-15-prayer-xp-design.md`).
    case xpAboveSourceMaximum
    /// `startedAt`, `creditedMinutes` and `localDay` do not describe a mindful
    /// sitting: one is missing, the award is for something else, or the
    /// figures cannot be true together.
    case invalidSitting
}

/// Pure validation and copy for a derived award. No I/O, no stored clock.
public enum DerivedAwards {
    /// Every rule in the plan's Decisions 2, 4 and 5, except the
    /// future-skew check's clock, which the caller supplies so this stays
    /// dependency-free and the route's own clock is the only one ever
    /// consulted.
    ///
    /// Returns the resolved source on success, so the caller need not look
    /// it up a second time to price the session's title.
    public static func validate(
        _ request: DerivedAwardRequest,
        now: Date,
        constants: DerivedAwardConstants = .default
    ) throws(DerivedAwardValidationError) -> DerivedAwardSource {
        // Belt and braces on top of the `\A…\z` anchors: require the match to
        // span the entire string, not merely satisfy the pattern somewhere
        // within it. `range(of:options:.regularExpression)` finds the first
        // match, which `\A…\z` already constrains to the whole string, but
        // this second check costs nothing and survives a future edit to the
        // pattern that reintroduces `^`/`$` by mistake.
        guard let match = request.awardID.range(
            of: constants.awardIDPattern, options: .regularExpression
        ), match == request.awardID.startIndex..<request.awardID.endIndex else {
            throw .malformedAwardID
        }
        guard let source = DerivedAwardSources.source(id: request.source) else {
            throw .unknownSource
        }
        guard !request.skill.isLifting else {
            throw .liftingSkill
        }
        guard source.skills.contains(request.skill) else {
            throw .skillNotFedBySource
        }
        guard request.xp.isFinite, request.xp >= 0 else {
            throw .invalidXP
        }
        guard request.xp <= constants.maximumXPPerAward else {
            throw .xpAboveMaximum
        }
        let skewSeconds = request.occurredAt.timeIntervalSince(now)
        guard skewSeconds <= constants.maximumFutureSkewSeconds else {
            throw .occurredInTheFuture
        }
        guard request.formulaVersion > 0 else {
            throw .invalidFormulaVersion
        }
        if source.id == "healthkit.mindful-minutes" {
            guard let version = ScoringVersion.supported(id: request.formulaVersion) else {
                throw .invalidFormulaVersion
            }
            let cardio = version.cardio
            let ceiling = cardio.prayerXPPerMinute
                * (cardio.prayerDailyMinuteCap + cardio.prayerHalfRateMinutes / 2)
            guard request.xp <= ceiling else {
                throw .xpAboveSourceMaximum
            }
        }
        if request.startedAt != nil || request.creditedMinutes != nil || request.localDay != nil {
            guard source.id == "healthkit.mindful-minutes", describesSitting(request) else {
                throw .invalidSitting
            }
        }
        return source
    }

    /// The most a single sitting may last.
    private static let longestSittingSeconds: Double = 86_400
    /// How far the credited minutes may pass the sitting's own length, for
    /// dates that reach the server rounded to the millisecond.
    private static let creditedSlackSeconds: Double = 1

    private static func describesSitting(_ request: DerivedAwardRequest) -> Bool {
        guard let startedAt = request.startedAt, let minutes = request.creditedMinutes, let day = request.localDay
        else { return false }
        let seconds = request.occurredAt.timeIntervalSince(startedAt)
        return seconds > 0 && seconds <= longestSittingSeconds
            && minutes >= 0 && minutes * 60 <= seconds + creditedSlackSeconds
            && day.range(of: #"\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z"#, options: .regularExpression) != nil
    }

    /// The `workout_log` title a recorded award of this source is given.
    public static func sessionTitle(for source: DerivedAwardSource) -> String {
        source.title
    }

    /// Whether `id` is shaped like a derived award's `workout_id` — that is,
    /// whether it carries `DerivedAwardConstants.awardIDPrefix`. This is the
    /// one thing the persistence layer is allowed to infer from an id alone:
    /// it decides whether a workout's missing exercise trace is an
    /// intentional derived award (Decision 1: no `workout_set_xp` rows by
    /// design) or corruption in an otherwise-traced Hevy workout, which must
    /// still throw `attributionMismatch`. It does not re-validate the full
    /// UUID shape — a validated award's id always passed `validate` first —
    /// so it is safe to call on ids that were never validated too.
    public static func isDerivedAwardID(_ id: String) -> Bool {
        id.hasPrefix(DerivedAwardConstants.awardIDPrefix)
    }

    /// What a Health award was, for the history screens, or nil for a Hevy
    /// workout. The server stores no source beside the award, but every
    /// source credits its own skills, so the skills it paid identify it: a
    /// meditation must never be shown as a workout (Ollie, 22 September).
    /// Anything that is not solely mindfulness or mobility is a recorded
    /// workout, which keeps cardio attributed to lifting skills correct too.
    public static func healthAwardKind(awardID: String, skills: some Sequence<Skill>) -> HealthAwardKind? {
        guard isDerivedAwardID(awardID) else { return nil }
        let sources = Set(skills.flatMap { skill in
            DerivedAwardSources.all.filter { $0.skills.contains(skill) }.map(\.id)
        })
        switch sources {
        case ["healthkit.mindful-minutes"]: return .mindfulSession
        case ["healthkit.flexibility"]: return .mobilitySession
        default: return .recordedWorkout
        }
    }
}

public enum HealthAwardKind: Sendable, Equatable {
    case mindfulSession
    case mobilitySession
    case recordedWorkout
}

/// The response to a successful `POST /awards/derived`, whether this call
/// recorded the award or merely replayed an identical earlier one. `xp` is what
/// was paid, which for a mindful sitting can be less than the device asked: 0
/// when another device's award already covers it. The rest is as it was sent.
public struct DerivedAwardReceiptPayload: Codable, Sendable, Equatable {
    public let awardID: String
    public let source: String
    public let skill: Skill
    public let xp: Double
    public let occurredAt: Date
    public let formulaVersion: Int
    public let duplicate: Bool
    public let skillAfter: SkillPayload

    public init(
        awardID: String,
        source: String,
        skill: Skill,
        xp: Double,
        occurredAt: Date,
        formulaVersion: Int,
        duplicate: Bool,
        skillAfter: SkillPayload
    ) {
        self.awardID = awardID
        self.source = source
        self.skill = skill
        self.xp = xp
        self.occurredAt = occurredAt
        self.formulaVersion = formulaVersion
        self.duplicate = duplicate
        self.skillAfter = skillAfter
    }
}
