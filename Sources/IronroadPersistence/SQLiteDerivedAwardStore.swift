import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Records a HealthKit-derived award exactly the way a scored Hevy workout
/// is recorded — an `xp_award` marker, a `workout_log` row and one `earned`
/// `xp_event` row, in one write transaction — so every existing projection
/// (`/skills` totals, the Adventure Log, Atrophy's grace, muscle memory) is
/// already correct for it with no new query of its own (the plan's Decision
/// 1). The one genuinely new state is `derived_award` (migration
/// `v15-derived-awards`), which exists solely to answer the idempotency
/// question a retried `POST /awards/derived` asks: same body, or a changed
/// one under the same id. Decision B (stage 2): a new, non-duplicate post
/// also opens and finishes that award's result in the same transaction —
/// the same per-skill level-up congratulations and pushes a Hevy workout
/// gets, under the same preference switches (`openAndFinishHealthOutcome`).
public struct SQLiteDerivedAwardStore: DerivedAwardStore {
    private let database: IronroadDatabase
    private let randomEventsEnabled: Bool
    private let randomEventRules: RandomEventRules
    private let bodyMassResolver: ProjectionBodyMassResolver
    /// The muscle-memory rule an earned append pays under, exactly as
    /// `SQLiteSkillXPStore` and `SQLiteWorkoutScoreStore` take it.
    private let muscleMemoryRules: MuscleMemory.Rules
    private let outcomeFinalizer: SQLiteWorkoutOutcomeFinalizer
    private let eventIDGenerator: @Sendable () -> String

    public init(
        database: IronroadDatabase,
        bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil },
        muscleMemoryRules: MuscleMemory.Rules = .default,
        randomEventsEnabled: Bool = false,
        randomEventRules: RandomEventRules = .default,
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false
    ) {
        self.init(
            database: database, bodyMassResolver: bodyMassResolver, muscleMemoryRules: muscleMemoryRules,
            randomEventsEnabled: randomEventsEnabled, randomEventRules: randomEventRules,
            content: content, deliveryCreationEnabled: deliveryCreationEnabled,
            eventIDGenerator: makeWorkoutOutcomeEventID
        )
    }

    init(
        database: IronroadDatabase,
        bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil },
        muscleMemoryRules: MuscleMemory.Rules = .default,
        randomEventsEnabled: Bool = false,
        randomEventRules: RandomEventRules = .default,
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false,
        eventIDGenerator: @escaping @Sendable () -> String,
        deliveryIDGenerator: @escaping @Sendable () -> String = {
            "delivery_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        },
        apnsIDGenerator: @escaping @Sendable () -> UUID = UUID.init,
        terminalOutcomeFailpoint: SQLiteTerminalOutcomeFailpoint = .none
    ) {
        self.database = database
        self.randomEventsEnabled = randomEventsEnabled
        self.randomEventRules = randomEventRules
        self.bodyMassResolver = bodyMassResolver
        self.muscleMemoryRules = muscleMemoryRules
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
        _ request: DerivedAwardRequest,
        source: DerivedAwardSource,
        receivedAt: Date,
        scoringVersion: Int,
        for user: UserID
    ) async throws -> DerivedAwardRecordResult {
        try validate(occurredAt: request.occurredAt)
        guard let version = ScoringVersion.supported(id: scoringVersion) else {
            throw Projection.Error.unsupportedScoringVersion(scoringVersion)
        }
        try validateXPForAppend([request.skill: request.xp])
        guard receivedAt.timeIntervalSince1970.isFinite else {
            throw SQLiteStoreValidationError.invalidOccurrenceDate
        }

        return try await database.writer.write { db in
            if let existing = try Row.fetchOne(
                db,
                sql: """
                    SELECT source, skill, xp, occurred_at, formula_version
                    FROM derived_award
                    WHERE user_id = ? AND award_id = ?
                    """,
                arguments: [user.rawValue, request.awardID]
            ) {
                let sameBody = (existing["source"] as String) == source.id
                    && (existing["skill"] as String) == request.skill.rawValue
                    && (existing["xp"] as Double) == request.xp
                    && (existing["occurred_at"] as Double)
                        == request.occurredAt.timeIntervalSince1970
                    && (existing["formula_version"] as Int) == request.formulaVersion
                guard sameBody else { return .conflict }
                return .duplicate(try totals(for: request.skill, in: db, for: user))
            }
            let beforeTotals = try readTotals(in: db, for: user)

            let entry = ProjectionEntry.derivedAward(DerivedAwardEntry(id: request.awardID,
                occurredAt: request.occurredAt, scoringVersion: scoringVersion,
                xpBySkill: [request.skill: request.xp], source: source.id))
            let prefix = try projectionState(before: entry, at: request.occurredAt, in: db, for: user,
                                             bodyMassResolver: bodyMassResolver)
            let graded = try WorkoutScoring.grade(baseXPBySkill: [request.skill: request.xp],
                                                   version: version, totalsBefore: prefix.totals)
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
            try writeAward(
                xpBySkill: graded.progressionBeforeEnergy,
                workoutID: request.awardID,
                kind: .earned,
                occurredAt: request.occurredAt,
                muscleMemoryRules: muscleMemoryRules,
                rawBonusBySkill: graded.rawMuscleMemoryBonus,
                to: db,
                for: user
            )
            try db.execute(
                sql: """
                    INSERT INTO derived_award
                        (user_id, award_id, source, skill, xp, occurred_at,
                         formula_version, received_at, scoring_version)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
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
                    scoringVersion
                ]
            )
            try performReplay(anchor: request.occurredAt, reason: .derivedAward, now: receivedAt,
                              in: db, for: user, bodyMassResolver: bodyMassResolver)
            try forgeKinetics(workoutID: request.awardID,
                xp: kineticsEligibleXP(workoutID: request.awardID, in: db, for: user),
                occurredAt: request.occurredAt, in: db, for: user)
            if randomEventsEnabled {
                try issueRoadwardenAfterDerivedAward(request, receivedAt: receivedAt,
                    rules: randomEventRules, in: db, for: user)
            }
            // Decision B: the same result, congratulations and pushes as a
            // workout, in this same transaction; a retry above never reaches here.
            try openAndFinishHealthOutcome(
                awardID: request.awardID, title: DerivedAwards.sessionTitle(for: source),
                occurredAt: request.occurredAt, receivedAt: receivedAt, beforeTotals: beforeTotals,
                eventID: eventIDGenerator(), finalizer: outcomeFinalizer, in: db, for: user
            )
            return .recorded(try totals(for: request.skill, in: db, for: user))
        }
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
