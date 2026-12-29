import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Logging

/// Records a HealthKit-derived award exactly the way a scored Hevy workout
/// is recorded — an `xp_award` marker, a `workout_log` row and one `earned`
/// `xp_event` row, in one write transaction — so every existing projection
/// (`/skills` totals, the Adventure Log, Atrophy's grace, muscle memory) is
/// already correct for it with no new query of its own (the plan's Decision
/// 1). The one genuinely new state is `derived_award` (migration
/// `v15-derived-awards`), which answers the idempotency question a retried
/// `POST /awards/derived` asks: same body, or a changed one under the same
/// id. Since `v93-mindful-sitting` it also says which mindful minutes are
/// paid for already, whichever device sent them. Decision B (stage 1): a new,
/// non-duplicate post also opens and finishes that award's result in the same
/// transaction — the same per-skill level-up congratulations and pushes a
/// Hevy workout gets, under the same preference switches
/// (`openAndFinishHealthOutcome`).
public struct SQLiteDerivedAwardStore: DerivedAwardStore {
    private let database: IronroadDatabase
    private let randomEventsEnabled: Bool
    private let healthVisitorsEnabled: Bool
    private let randomEventRules: RandomEventRules
    private let bodyMassResolver: ProjectionBodyMassResolver
    /// The muscle-memory rule an earned append pays under, exactly as
    /// `SQLiteSkillXPStore` and `SQLiteWorkoutScoreStore` take it.
    private let muscleMemoryRules: MuscleMemory.Rules
    private let outcomeFinalizer: SQLiteWorkoutOutcomeFinalizer
    private let eventIDGenerator: @Sendable () -> String
    /// Decision A (22 September 2026): a Health session rolls every reward a
    /// Hevy workout rolls, on the same odds — `clueScrollRules` is the same
    /// value `SQLiteStoreSet` threads into `workoutScores` and `clueScrolls`,
    /// so the cap and generation numbers never diverge by source; `dropRoll`
    /// is the same shape `ScoringWorkoutProcessor` promises every roll.
    private let clueScrollRules: ClueScrollRules
    /// Whether the mixing ingredients roll beside the weapons.
    private let mixingEnabled: Bool
    private let dropRoll: @Sendable () -> Double
    private let gearRoll: @Sendable (ItemID) -> Double
    private let pilotDropRoll: @Sendable () -> Double

    public init(
        database: IronroadDatabase,
        bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil },
        muscleMemoryRules: MuscleMemory.Rules = .default,
        randomEventsEnabled: Bool = false,
        randomEventRules: RandomEventRules = .default,
        healthVisitorsEnabled: Bool = false,
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false,
        clueScrollRules: ClueScrollRules = .default,
        mixingEnabled: Bool = false,
        dropRoll: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) },
        gearRoll: @escaping @Sendable (ItemID) -> Double = { _ in Double.random(in: 0..<1) },
        pilotDropRoll: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) }
    ) {
        self.init(
            database: database, bodyMassResolver: bodyMassResolver, muscleMemoryRules: muscleMemoryRules,
            randomEventsEnabled: randomEventsEnabled, randomEventRules: randomEventRules,
            healthVisitorsEnabled: healthVisitorsEnabled, content: content, deliveryCreationEnabled: deliveryCreationEnabled,
            clueScrollRules: clueScrollRules, mixingEnabled: mixingEnabled,
            dropRoll: dropRoll, gearRoll: gearRoll, pilotDropRoll: pilotDropRoll,
            eventIDGenerator: makeWorkoutOutcomeEventID
        )
    }

    init(
        database: IronroadDatabase,
        bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil },
        muscleMemoryRules: MuscleMemory.Rules = .default,
        randomEventsEnabled: Bool = false,
        randomEventRules: RandomEventRules = .default,
        healthVisitorsEnabled: Bool = false,
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false,
        clueScrollRules: ClueScrollRules = .default,
        mixingEnabled: Bool = false,
        dropRoll: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) },
        gearRoll: @escaping @Sendable (ItemID) -> Double = { _ in Double.random(in: 0..<1) },
        pilotDropRoll: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) },
        eventIDGenerator: @escaping @Sendable () -> String,
        deliveryIDGenerator: @escaping @Sendable () -> String = {
            "delivery_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        },
        apnsIDGenerator: @escaping @Sendable () -> UUID = UUID.init,
        terminalOutcomeFailpoint: SQLiteTerminalOutcomeFailpoint = .none
    ) {
        self.database = database
        self.randomEventsEnabled = randomEventsEnabled
        self.healthVisitorsEnabled = healthVisitorsEnabled
        self.randomEventRules = randomEventRules
        self.bodyMassResolver = bodyMassResolver
        self.muscleMemoryRules = muscleMemoryRules
        self.clueScrollRules = clueScrollRules
        self.mixingEnabled = mixingEnabled
        self.dropRoll = dropRoll
        self.gearRoll = gearRoll
        self.pilotDropRoll = pilotDropRoll
        self.eventIDGenerator = eventIDGenerator
        self.outcomeFinalizer = SQLiteWorkoutOutcomeFinalizer(
            content: content, deliveryCreationEnabled: deliveryCreationEnabled,
            deliveryIDGenerator: deliveryIDGenerator, apnsIDGenerator: apnsIDGenerator,
            failpoint: terminalOutcomeFailpoint
        )
    }

    /// Source-compatible shim for every caller predating
    /// `v23-scoring-version` (every existing test double implementing this
    /// protocol): stamps the current scoring version, exactly as the
    /// production route now does explicitly below.
    public func record(
        _ request: DerivedAwardRequest,
        source: DerivedAwardSource,
        receivedAt: Date,
        for user: UserID
    ) async throws -> DerivedAwardRecordResult {
        try await record(
            request, source: source, receivedAt: receivedAt,
            scoringVersion: ScoringVersion.current.id, for: user
        )
    }

    /// `v23-scoring-version`: stamps `derived_award.scoring_version` and
    /// `workout_log.scoring_version` with `scoringVersion`, so a later
    /// replay (S1) can score this award under exactly the rules it was
    /// recorded under.
    public func record(
        _ submitted: DerivedAwardRequest,
        source: DerivedAwardSource,
        receivedAt: Date,
        scoringVersion: Int,
        for user: UserID
    ) async throws -> DerivedAwardRecordResult {
        try validate(occurredAt: submitted.occurredAt)
        guard let version = ScoringVersion.supported(id: scoringVersion) else {
            throw Projection.Error.unsupportedScoringVersion(scoringVersion)
        }
        try validateXPForAppend([submitted.skill: submitted.xp])
        guard receivedAt.timeIntervalSince1970.isFinite else {
            throw SQLiteStoreValidationError.invalidOccurrenceDate
        }

        return try await database.writer.write { db in
            // One the player deleted from this server is worth nothing, and the
            // phone is told so in place of a refusal, which it would send again.
            let sample = String(submitted.awardID.dropFirst(DerivedAwardConstants.awardIDPrefix.count))
            // The older way of sending a workout does not say what it was.
            let sitting = source.id == mindfulSource
                ? EndedSession(kind: DiaryOutingKind.mindful.session, endedAt: submitted.occurredAt.timeIntervalSince1970) : nil
            if try isLeftOut(sample, session: sitting, kind: sitting == nil ? .healthWorkouts : .mindfulness, in: db, for: user) {
                return .duplicate(try totals(for: submitted.skill, in: db, for: user), xp: 0)
            }
            if let existing = try Row.fetchOne(
                db,
                sql: """
                    SELECT source, skill, xp, occurred_at, formula_version
                    FROM derived_award
                    WHERE user_id = ? AND award_id = ?
                    """,
                arguments: [user.rawValue, submitted.awardID]
            ) {
                let sameSkill = (existing["source"] as String) == source.id
                    && (existing["skill"] as String) == submitted.skill.rawValue
                let sameBody = sameSkill && (existing["xp"] as Double) == submitted.xp
                    && (existing["occurred_at"] as Double)
                        == submitted.occurredAt.timeIntervalSince1970
                    && (existing["formula_version"] as Int) == submitted.formulaVersion
                // Two devices price one sitting by what each has read that day.
                // The first figure stands, and the answer says what it was.
                let sameSitting = sameSkill && submitted.startedAt != nil
                    && abs((existing["occurred_at"] as Double) - submitted.occurredAt.timeIntervalSince1970)
                        <= sameOutingSeconds
                guard sameBody || sameSitting else { return .conflict }
                return .duplicate(try totals(for: submitted.skill, in: db, for: user), xp: existing["xp"])
            }
            // After the repeats, so what was paid before this rule stays paid.
            guard try !isFromBeforeJoiningDay(submitted.occurredAt, in: db, for: user) else {
                return .duplicate(try totals(for: submitted.skill, in: db, for: user), xp: 0)
            }
            // From here on `request` holds what is paid, not what was asked.
            guard let request = try countedOnce(submitted, in: db, for: user) else {
                return .duplicate(try totals(for: submitted.skill, in: db, for: user), xp: 0)
            }
            guard try !anotherPlayerSent(healthSample: String(request.awardID.dropFirst(DerivedAwardConstants.awardIDPrefix.count)),
                                         than: user, in: db) else { return .conflict }
            try stampBonusWeekend(workoutID: request.awardID, startedAt: nil, occurredAt: request.occurredAt, receivedAt: receivedAt, in: db, for: user)
            let beforeTotals = try readTotals(in: db, for: user)
            let share = try undrawnShare(of: request, in: db, for: user)

            var wornGear = try WornGearHistory(in: db, for: user)
            let worn = try wornGear.worn(at: receivedAt)
            let entry = ProjectionEntry.derivedAward(DerivedAwardEntry(id: request.awardID,
                occurredAt: request.occurredAt, scoringVersion: scoringVersion,
                xpBySkill: [request.skill: request.xp], source: source.id, worn: worn))
            let prefix = try projectionState(before: entry, at: request.occurredAt, in: db, for: user,
                                             bodyMassResolver: bodyMassResolver)
            let graded = try WorkoutScoring.grade(baseXPBySkill: [request.skill: request.xp],
                                                   version: version, totalsBefore: prefix.totals,
                                                   gear: version.gearMultipliers(worn: worn, activity: nil, totalsBefore: prefix.totals))
            // Claim first, exactly as every other score commit does: a
            // failure past this point rolls the marker back too, so a
            // corrected retry is never blocked by a half-written award.
            // Under the `derived-` prefix a Hevy workout id can never
            // collide here, so `DuplicateXPAppend` is unreachable in
            // practice — the `derived_award` lookup above is what actually
            // answers "have we seen this award before".
            try claimAward(
                workoutID: request.awardID,
                kind: .earned,
                occurredAt: request.occurredAt,
                in: db,
                for: user
            )
            try writeWorkoutHistory(
                WorkoutDetailPayload(
                    id: request.awardID,
                    title: DerivedAwards.sessionTitle(for: source),
                    startedAt: request.occurredAt,
                    endedAt: request.occurredAt,
                    attributions: [],
                    exercises: [],
                    detailsAvailable: true,
                    detailMessage: nil
                ),
                scoringVersion: scoringVersion,
                to: db,
                for: user
            )
            try writeEquipmentPilotRolls(workoutID: request.awardID,
                baseWorkoutXP: request.xp, acquiredAt: request.occurredAt,
                pilotDropRoll: pilotDropRoll, in: db, for: user)
            try writeAward(
                xpBySkill: graded.progressionBeforeEnergy,
                workoutID: request.awardID,
                kind: .earned,
                occurredAt: request.occurredAt,
                muscleMemoryRules: muscleMemoryRules,
                rawBonusBySkill: graded.rawMuscleMemoryBonus,
                energyHistoryOccurredAt: receivedAt,
                to: db,
                for: user
            )
            try db.execute(
                sql: """
                    INSERT INTO derived_award
                        (user_id, award_id, source, skill, xp, occurred_at,
                         formula_version, received_at, scoring_version,
                         started_at, credited_minutes, local_day)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    user.rawValue,
                    request.awardID,
                    source.id,
                    request.skill.rawValue,
                    request.xp,
                    request.occurredAt.timeIntervalSince1970,
                    request.formulaVersion,
                    receivedAt.timeIntervalSince1970,
                    scoringVersion,
                    request.startedAt?.timeIntervalSince1970,
                    request.creditedMinutes,
                    request.localDay
                ]
            )
            // Decision A: the workout's draws, order and odds. Base is the
            // award as scored on the phone, before P: the unmodified figure
            // every Hevy roll reads.
            let draws = SessionRewardDraws.draw(
                baseXPBySkill: [request.skill: request.xp], share: share,
                occurredAt: request.occurredAt, clueScrollRules: clueScrollRules, mixingEnabled: mixingEnabled,
                dropRoll: dropRoll, gearRoll: gearRoll
            )
            // Stage 3, Task 4: a legacy Health award arrives the Roadwarden
            // only from an endurance-workout source, exactly as before —
            // `issueRoadwardenAfterDerivedAward` still holds that guard, now
            // as a thin wrapper over the generalised arrival function.
            let roadwarden: (proofID: String, enduranceBaseXP: Double)? =
                (request.skill == .endurance && request.source == "healthkit.workout.endurance")
                    ? (proofID: request.awardID, enduranceBaseXP: request.xp) : nil
            let context = SessionRewardContext(
                awardID: request.awardID, title: DerivedAwards.sessionTitle(for: source),
                occurredAt: request.occurredAt, receivedAt: receivedAt, beforeTotals: beforeTotals,
                baseXPBySkill: [request.skill: request.xp], draws: draws,
                roadwarden: roadwarden, healthSession: (proofID: request.awardID, skills: [request.skill]),
                opensOutcome: true, eventID: eventIDGenerator()
            )
            if let skillGear = version.skillGear {
                try wearGear(skillGear.used(worn: worn, levelsBySkill: peakLevels(beforeTotals),
                                            inSessionEarning: [request.skill: request.xp], activity: nil),
                             by: .workout, id: request.awardID, at: receivedAt, in: db, for: user)
            }
            try recordSessionRewards(
                context,
                rules: HealthSessionRewardRules(clueScrollRules: clueScrollRules,
                    randomEventsEnabled: randomEventsEnabled, randomEventRules: randomEventRules,
                    mixingEnabled: mixingEnabled, healthVisitorsEnabled: healthVisitorsEnabled),
                finalizer: outcomeFinalizer,
                replay: {
                    try performReplay(anchor: request.occurredAt, reason: .derivedAward, now: receivedAt,
                                      in: db, for: user, bodyMassResolver: bodyMassResolver)
                },
                in: db, for: user
            )
            return .recorded(try totals(for: request.skill, in: db, for: user), xp: request.xp)
        }
    }
}

/// The award as it is paid beside every other device's sittings, or nil when
/// nothing is left to pay (`PrayerCredit.payable`). One that does not describe
/// a mindful sitting is paid what it asks.
private func countedOnce(_ request: DerivedAwardRequest, in db: Database, for user: UserID) throws -> DerivedAwardRequest? {
    guard request.source == mindfulSource, let startedAt = request.startedAt,
          let creditedMinutes = request.creditedMinutes, let localDay = request.localDay else { return request }
    guard let version = ScoringVersion.supported(id: request.formulaVersion) else {
        throw Projection.Error.unsupportedScoringVersion(request.formulaVersion)
    }
    // No sitting lasts more than a day, and no clock is two days from another.
    let margin: Double = 2 * 86_400
    let from = startedAt.timeIntervalSince1970, until = request.occurredAt.timeIntervalSince1970
    let paid = try Row.fetchAll(db, sql: """
        SELECT award.xp, award.occurred_at, award.formula_version,
               award.started_at, award.credited_minutes, award.local_day,
               EXISTS (SELECT 1 FROM workout_log log
                       WHERE log.user_id = award.user_id AND log.workout_id = award.award_id
                         AND log.deleted_at IS NOT NULL) AS is_deleted
        FROM derived_award award
        WHERE award.user_id = ? AND award.source = ? AND award.occurred_at BETWEEN ? AND ?
        """, arguments: [user.rawValue, mindfulSource, from - margin, until + margin]
    ).compactMap { row -> PrayerCredit.Paid? in
        guard let rate = ScoringVersion.supported(id: row["formula_version"])?.cardio.prayerXPPerMinute, rate > 0
        else { return nil }
        let end: Double = row["occurred_at"]
        let fullRateMinutes = (row["xp"] as Double) / rate
        // An award that kept no start covers at least the minutes it paid. When
        // it ends with this sitting it is this sitting, sleep and half rate too.
        let known = end - fullRateMinutes * 60
        let start = (row["started_at"] as Double?) ?? (abs(end - until) <= sameOutingSeconds ? min(from, known) : known)
        // A deleted sitting is not paid again, and uses up none of the day.
        let counts = (row["local_day"] as String?) == localDay && !(row["is_deleted"] as Bool)
        return PrayerCredit.Paid(
            interval: DateInterval(start: Date(timeIntervalSince1970: start), end: Date(timeIntervalSince1970: end)),
            dayMinutes: counts ? (row["credited_minutes"] as Double?) ?? fullRateMinutes : 0,
            dayFullRateMinutes: counts ? fullRateMinutes : 0)
    }
    let payable = try PrayerCredit.payable(
        asked: request.xp, creditedMinutes: creditedMinutes, startedAt: startedAt, endedAt: request.occurredAt,
        paid: paid, constants: version.cardio)
    guard payable.xp > 0 else { return nil }
    return DerivedAwardRequest(
        awardID: request.awardID, source: request.source, skill: request.skill, xp: payable.xp,
        occurredAt: request.occurredAt, formulaVersion: request.formulaVersion,
        startedAt: startedAt, creditedMinutes: payable.minutes, localDay: localDay)
}

/// How much of its London day's finds a sitting still draws for; all of them
/// for any other award. A sitting deleted from the Log still counts, because it
/// was drawn for: deleting one never buys another draw.
private func undrawnShare(of request: DerivedAwardRequest, in db: Database, for user: UserID) throws -> Double {
    guard request.source == mindfulSource else { return 1 }
    let day = ActivityDay.bounds(containing: request.occurredAt)
    let drawnXP = try Double.fetchOne(db, sql: """
        SELECT TOTAL(xp) FROM derived_award
        WHERE user_id = ? AND source = ? AND occurred_at >= ? AND occurred_at < ?
        """, arguments: [user.rawValue, mindfulSource, day.start.timeIntervalSince1970, day.end.timeIntervalSince1970]) ?? 0
    return PrayerCredit.undrawnShare(ofSittingXP: request.xp, afterDrawing: drawnXP)
}

let mindfulSource = "healthkit.mindful-minutes"
private let healthVisitorLogger = Logger(label: "ironroad.random-events")

/// The rules `recordSessionRewards` needs beyond the context itself,
/// bundled so a caller passes one value rather than three: `clueScrollRules`
/// is the same value `SQLiteStoreSet` threads into `workoutScores` and
/// `clueScrolls`, so the cap and generation numbers never diverge by source.
/// `mixingEnabled` is read when an activity's loot is drawn.
public struct HealthSessionRewardRules: Sendable {
    public let clueScrollRules: ClueScrollRules
    public let randomEventsEnabled: Bool
    public let randomEventRules: RandomEventRules
    public let mixingEnabled: Bool
    /// The Floating Llama, the Stoker and the Willow. The Roadwarden's own
    /// switch is `randomEventsEnabled`.
    public let healthVisitorsEnabled: Bool

    public init(clueScrollRules: ClueScrollRules, randomEventsEnabled: Bool, randomEventRules: RandomEventRules,
                mixingEnabled: Bool = false, healthVisitorsEnabled: Bool = false) {
        self.clueScrollRules = clueScrollRules
        self.randomEventsEnabled = randomEventsEnabled
        self.healthVisitorsEnabled = healthVisitorsEnabled
        self.randomEventRules = randomEventRules
        self.mixingEnabled = mixingEnabled
    }
}

/// Everything one session's one-off reward roll needs, whichever store is
/// recording it: the legacy `/awards/derived` path today, stage 4's
/// settlement tomorrow.
public struct SessionRewardContext: Sendable {
    public let awardID: String
    public let title: String
    public let occurredAt: Date
    public let receivedAt: Date
    public let beforeTotals: [SkillTotals]
    public let baseXPBySkill: [Skill: Double]
    /// Already drawn: the caller rolls (random for the legacy path, seeded
    /// for stage 4's settlement) before building this context, so this
    /// function itself never touches randomness.
    public let draws: SessionRewardDraws
    /// Non-nil only for a session that can arrive the Roadwarden: an
    /// Endurance session from a HealthKit endurance source, whichever store
    /// recorded it.
    public let roadwarden: (proofID: String, enduranceBaseXP: Double)?
    /// The Health session these rewards are for, by the award ID a phone would
    /// claim it under, and the skills it paid. Read only when the other Health
    /// visitors are switched on.
    public let healthSession: (proofID: String, skills: Set<Skill>)?
    /// False when the caller opens and finishes the workout outcome itself
    /// (stage 4 settles many activities inside one workout's outcome).
    public let opensOutcome: Bool
    public let eventID: String

    public init(awardID: String, title: String, occurredAt: Date, receivedAt: Date, beforeTotals: [SkillTotals],
                baseXPBySkill: [Skill: Double], draws: SessionRewardDraws,
                roadwarden: (proofID: String, enduranceBaseXP: Double)?,
                healthSession: (proofID: String, skills: Set<Skill>)? = nil, opensOutcome: Bool, eventID: String) {
        self.awardID = awardID
        self.title = title
        self.occurredAt = occurredAt
        self.receivedAt = receivedAt
        self.beforeTotals = beforeTotals
        self.baseXPBySkill = baseXPBySkill
        self.draws = draws
        self.roadwarden = roadwarden
        self.healthSession = healthSession
        self.opensOutcome = opensOutcome
        self.eventID = eventID
    }
}

/// The reward sequence every recorded session runs, once its XP is
/// committed and replay has folded it: equipment drops, Kinetics, skill
/// pets, clue scrolls, the Roadwarden's arrival, Whetstones, then the
/// workout outcome.
/// Extracted from `SQLiteDerivedAwardStore.record` (stage 3, Task 3) without
/// changing its behaviour, so stage 4's settlement can call it a second way
/// — with seeded draws and no random reward at founding (owner decision 2,
/// 27 September 2026) — while the legacy route keeps calling it exactly as
/// today. `replay` runs where `performReplay` ran in the original, inline
/// sequence, so the caller supplies its own anchor and reason.
func recordSessionRewards(_ context: SessionRewardContext, rules: HealthSessionRewardRules,
                          finalizer: SQLiteWorkoutOutcomeFinalizer, replay: () throws -> Void,
                          in db: Database, for user: UserID) throws {
    try validate(unitRolls: context.draws.unitRolls)
    try validate(petRolls: context.draws.petRolls)
    try validate(sessionDrops: context.draws.sessionDrops)
    try validate(gearRolls: context.draws.gearRolls)
    try validate(clueScrollRoll: context.draws.clueScrollRoll, clueScrollChance: context.draws.clueScrollChance)
    // Replay (below) materialises unopened drops, gear wins included, from
    // these exact rolls.
    try writeSessionDropRolls(context.draws.unitRolls, workoutID: context.awardID, to: db, for: user)
    try writeGearDropRolls(context.draws.gearRolls, workoutID: context.awardID, to: db, for: user)
    try replay()
    try forgeKinetics(workoutID: context.awardID,
        xp: kineticsEligibleXP(workoutID: context.awardID, in: db, for: user),
        occurredAt: context.occurredAt, in: db, for: user)
    let committedXP: [Skill: Double] = try Row.fetchAll(db, sql: """
        SELECT skill, xp FROM xp_event WHERE user_id = ? AND workout_id = ? AND kind = 'earned'
        """, arguments: [user.rawValue, context.awardID]).reduce(into: [:]) { result, row in
        guard let skill = Skill(rawValue: row["skill"] as String) else { throw WorkoutScoring.Error.invalidProgression }
        result[skill] = row["xp"] as Double
    }
    for drop in context.draws.equipmentDrops {
        try writeEquipmentDrop(drop, workoutID: context.awardID, to: db, for: user)
    }
    _ = try writeSkillPetDrops(context.draws.petRolls, xpBySkill: committedXP, workoutID: context.awardID,
                               acquiredAt: context.occurredAt, to: db, for: user)
    // Scrolls ask for evidence, never for the source: no scored sets, so
    // set and volume scrolls find nothing; it is still a sitting.
    try judgeClueScrolls(db: db, workoutID: context.awardID, occurredAt: context.occurredAt,
                         session: ClueScrollSession(scoredSetCountBySkill: [:], volumeBySkill: [:]), for: user)
    if let roll = context.draws.clueScrollRoll {
        _ = try issueClueScroll(db: db, user: user, at: context.occurredAt, source: .session,
                                sourceRef: context.awardID, rules: rules.clueScrollRules,
                                roll: roll, chance: context.draws.clueScrollChance)
    }
    if rules.healthVisitorsEnabled, let session = context.healthSession {
        // A visitor is a bonus on the session, never a condition of it, as in
        // the lifting visitors' own step: a failure undoes only the visit.
        do {
            try db.inSavepoint {
                try issueHealthVisitorAfterHealthSession(proofID: session.proofID, skills: session.skills,
                                                         occurredAt: context.occurredAt, receivedAt: context.receivedAt,
                                                         rules: rules, in: db, for: user)
                return .commit
            }
        } catch {
            healthVisitorLogger.error("Health visitors skipped; the session was paid without them", metadata: [
                "awardID": .string(context.awardID),
                "errorType": .string(String(reflecting: type(of: error)))
            ])
        }
    } else if rules.randomEventsEnabled, let roadwarden = context.roadwarden {
        try issueRoadwardenAfterHealthSession(proofID: roadwarden.proofID, enduranceBaseXP: roadwarden.enduranceBaseXP,
                                              occurredAt: context.occurredAt, receivedAt: context.receivedAt,
                                              rules: rules.randomEventRules, in: db, for: user)
    }
    try applyWhetstones(sessionID: context.awardID, occurredAt: context.occurredAt, at: context.receivedAt, in: db, for: user)
    if context.opensOutcome {
        // Decision B: the same result, congratulations and pushes as a
        // workout, in this same transaction; a retry above never reaches here.
        try openAndFinishHealthOutcome(
            awardID: context.awardID, title: context.title,
            occurredAt: context.occurredAt, receivedAt: context.receivedAt, beforeTotals: context.beforeTotals,
            eventID: context.eventID, finalizer: finalizer, in: db, for: user
        )
    }
}

/// `readTotals(in:for:)` cannot omit a skill — it maps `Skill.allCases`
/// unconditionally — so this is defensive rather than expected, and throws
/// (a 503 to the caller) rather than trapping the process on a single
/// request.
enum SQLiteDerivedAwardStoreError: Error, Equatable {
    case missingSkillTotals(Skill)
}

/// `readTotals(in:for:)` already returns every skill; this just picks the one
/// the caller wants.
private func totals(for skill: Skill, in db: Database, for user: UserID) throws -> SkillTotals {
    guard let match = try readTotals(in: db, for: user).first(where: { $0.skill == skill }) else {
        throw SQLiteDerivedAwardStoreError.missingSkillTotals(skill)
    }
    return match
}
