import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteDiaryStoreError: Error, Equatable {
    /// A `diary_reward_claim` row whose `diary_id` or `tier` no longer
    /// parses. Never silently dropped: a dropped claim would make its tier
    /// claimable again and pay its reward twice.
    case corruptClaim
}

func migrateDiaries(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE diary_outing (
            user_id TEXT NOT NULL, outing_id TEXT NOT NULL, kind TEXT NOT NULL,
            started_at REAL NOT NULL, ended_at REAL NOT NULL, duration_seconds REAL NOT NULL,
            distance_metres REAL, ascent_metres REAL,
            payload_json TEXT NOT NULL, recorded_at REAL NOT NULL,
            PRIMARY KEY (user_id, outing_id));
        CREATE TABLE diary_reward_claim (
            user_id TEXT NOT NULL, diary_id TEXT NOT NULL, tier TEXT NOT NULL,
            claimed_at REAL NOT NULL, items_json TEXT NOT NULL,
            PRIMARY KEY (user_id, diary_id, tier));
        CREATE TABLE diary_strike (
            user_id TEXT NOT NULL, task_id TEXT NOT NULL, evidence_ref TEXT NOT NULL,
            evidence_summary TEXT NOT NULL, struck_at REAL NOT NULL,
            PRIMARY KEY (user_id, task_id, evidence_ref));
        CREATE TABLE diary_notice (
            user_id TEXT NOT NULL, task_id TEXT NOT NULL, evidence_ref TEXT NOT NULL,
            linked_refs TEXT NOT NULL,
            noticed_at REAL NOT NULL, seen_at REAL,
            PRIMARY KEY (user_id, task_id));
        CREATE TABLE content_version (
            version INTEGER PRIMARY KEY, published_at REAL NOT NULL, sha256 TEXT NOT NULL, body_json TEXT NOT NULL);
        """)
}

/// The ranks a player has ever reached, one row each, and when its page was
/// seen. They decide no rank: that is read from the score, which is the sum of
/// today's ticks and may fall. They are why a rank won back has no second page,
/// and how the page knows that a rank was lost.
func migrateAchievementRanks(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE achievement_rank (
            user_id TEXT NOT NULL, rank INTEGER NOT NULL CHECK (rank >= 1), reached_at REAL NOT NULL, seen_at REAL,
            PRIMARY KEY (user_id, rank));
        """)
}

/// Diaries judge the immutable workout trace and the Health outings the
/// phone has submitted live, on every call — nothing is locked in
/// (`DiaryBook.swift`, spec §3). The four genuinely stateful tables are
/// strikes, remembered notice evidence, claims and the ranks already shown; a
/// claim, once stored, is kept forever.
public struct SQLiteDiaryStore: DiaryStore {
    private let database: IronroadDatabase
    private let bodyMass: SQLiteBodyMassProvider
    private let source: DiaryCatalogueSource
    private let enabled: Bool
    private let rules: DiaryRules
    /// `DIARY_PUSH_ENABLED` (`nt-diary-notices`), default off so the push
    /// ships dark and is switched on at release. Independent of `enabled`
    /// (`DIARIES_ENABLED`): materialisation only ever runs while diaries are
    /// enabled at all, but a push additionally needs this flag *and*
    /// `deliveryCreationEnabled` (the server-wide APNs master switch every
    /// other notification kind already gates on).
    private let pushEnabled: Bool
    private let deliveryCreationEnabled: Bool

    public init(database: IronroadDatabase, bodyMass: SQLiteBodyMassProvider, source: DiaryCatalogueSource,
                enabled: Bool = false, rules: DiaryRules = .default,
                pushEnabled: Bool = false, deliveryCreationEnabled: Bool = false) {
        self.database = database
        self.bodyMass = bodyMass
        self.source = source
        self.enabled = enabled
        self.rules = rules
        self.pushEnabled = pushEnabled
        self.deliveryCreationEnabled = deliveryCreationEnabled
    }

    public func diaries(at date: Date, for user: UserID) async throws -> DiariesPayload {
        try validate(date)
        return try await database.writer.write { db in
            let snapshot = source.current
            let evidence = try currentEvidence(in: db, for: user, at: date)
            return try materialise(in: db, for: user, at: date, snapshot: snapshot, evidence: evidence).payload
        }
    }

    public func recordOutings(_ submission: DiaryOutingSubmission, at date: Date,
                              for user: UserID) async throws -> DiaryOutingReceipt {
        try validate(date)
        guard submission.outings.count <= rules.maximumOutingsPerSubmission else {
            throw DiaryStoreError.invalid("too_many_outings")
        }
        for outing in submission.outings {
            if let reason = outing.validate(now: date, rules: rules) { throw DiaryStoreError.invalid(reason) }
        }
        return try await database.writer.write { db in
            let snapshot = source.current
            var recorded = 0
            var duplicates = 0
            var conflicts: [String] = []
            for outing in submission.outings {
                let session = EndedSession(kind: outing.kind.session, endedAt: outing.endedAt.timeIntervalSince1970)
                if try isLeftOut(outing.id, session: session, kind: .healthWorkouts, in: db, for: user),
                   try !isRecordedHere(outing, in: db, for: user) {
                    duplicates += 1
                    continue
                }
                let canonical = String(decoding: try APIJSONCoding.encode(outing), as: UTF8.self)
                if let existing = try Row.fetchOne(db, sql: """
                    SELECT payload_json FROM diary_outing WHERE user_id = ? AND outing_id = ?
                    """, arguments: [user.rawValue, outing.id]) {
                    let stored: String = existing["payload_json"]
                    if stored == canonical { duplicates += 1 } else { conflicts.append(outing.id) }
                    continue
                }
                guard try !isAnotherPlayers(outing.id, than: user, in: db) else {
                    conflicts.append(outing.id)
                    continue
                }
                try db.execute(sql: """
                    INSERT INTO diary_outing (user_id, outing_id, kind, started_at, ended_at, duration_seconds,
                        distance_metres, ascent_metres, payload_json, recorded_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [user.rawValue, outing.id, outing.kind.rawValue,
                                      outing.startedAt.timeIntervalSince1970, outing.endedAt.timeIntervalSince1970,
                                      outing.durationSeconds, outing.distanceMetres, outing.ascentMetres,
                                      canonical, date.timeIntervalSince1970])
                recorded += 1
            }
            let evidence = try currentEvidence(in: db, for: user, at: date)
            let materialised = try materialise(in: db, for: user, at: date, snapshot: snapshot, evidence: evidence)
            return DiaryOutingReceipt(recorded: recorded, duplicates: duplicates, conflicts: conflicts,
                                      newlyCompleted: materialised.newlyCompleted)
        }
    }

    public func acknowledge(_ request: DiaryAcknowledgement, at date: Date,
                            for user: UserID) async throws -> DiaryAcknowledgementReceipt {
        try validate(date)
        guard request.taskIDs.count <= rules.maximumAcknowledgedTasks else {
            throw DiaryStoreError.invalid("too_many_task_ids")
        }
        // SQLite accepts `IN ()`, so the guard below is purely "nothing to
        // write", not a defence against invalid SQL.
        guard !request.taskIDs.isEmpty else { return DiaryAcknowledgementReceipt(acknowledged: 0) }
        return try await database.writer.write { db in
            let placeholders = request.taskIDs.map { _ in "?" }.joined(separator: ", ")
            // `StatementArguments(arrayLiteral:)` named explicitly: a bare
            // `StatementArguments([date.timeIntervalSince1970, user.rawValue])`
            // is not an array-literal-in-parameter-position, so the compiler
            // tries to unify Double and String into one Sequence.Element and
            // fails, rather than reaching for the heterogeneous initialiser.
            let arguments = StatementArguments(arrayLiteral: date.timeIntervalSince1970, user.rawValue)
                + StatementArguments(request.taskIDs)
            try db.execute(sql: """
                UPDATE diary_notice SET seen_at = ?
                WHERE user_id = ? AND seen_at IS NULL AND task_id IN (\(placeholders))
                """, arguments: arguments)
            var acknowledged = db.changesCount
            // Only the highest new rank has a page, so it answers for those below it.
            if let rank = request.taskIDs.compactMap(AchievementScore.rank(noticeID:)).max() {
                try db.execute(sql: "UPDATE achievement_rank SET seen_at = ? WHERE user_id = ? AND seen_at IS NULL AND rank <= ?",
                               arguments: [date.timeIntervalSince1970, user.rawValue, rank])
                acknowledged += db.changesCount
            }
            return DiaryAcknowledgementReceipt(acknowledged: acknowledged)
        }
    }

    public func claimReward(diary: DiaryID, tier: DiaryTier, at date: Date,
                            for user: UserID) async throws -> DiaryRewardClaimReceipt {
        try validate(date)
        return try await database.writer.write { db in
            let snapshot = source.current
            if let existing = try Row.fetchOne(db, sql: """
                SELECT claimed_at, items_json FROM diary_reward_claim WHERE user_id = ? AND diary_id = ? AND tier = ?
                """, arguments: [user.rawValue, diary.rawValue, tier.rawValue]) {
                let claimedAt: Double = existing["claimed_at"]
                let itemsJSON: String = existing["items_json"]
                let items = try APIJSONCoding.decode([DiaryRewardItemPayload].self, from: Data(itemsJSON.utf8))
                return DiaryRewardClaimReceipt(diary: diary, tier: tier, items: items,
                    claimedAt: Date(timeIntervalSince1970: claimedAt), duplicate: true)
            }
            // A well-formed but unknown diary (or a tier the catalogue has no
            // tasks for) throws here rather than falling into
            // `tierIsComplete`, which answers false — never true — for an
            // empty task list: that would surface `diary_tier_incomplete`
            // for a diary that does not exist rather than `diary_not_found`.
            guard !snapshot.catalogue.tasks(in: diary, tier: tier).isEmpty else {
                throw DiaryStoreError.notFound
            }
            let evidence = try currentEvidence(in: db, for: user, at: date)
            let materialised = try materialise(in: db, for: user, at: date, snapshot: snapshot, evidence: evidence)
            guard DiaryBook.tierIsComplete(diary, tier, standings: materialised.standings, catalogue: snapshot.catalogue)
            else {
                throw DiaryStoreError.tierIncomplete
            }
            let lines = snapshot.catalogue.rewards(diary: diary, tier: tier)
            let items = lines.map { line in
                DiaryRewardItemPayload(itemID: line.itemID.rawValue,
                                       name: ItemCatalog.item(line.itemID)?.name ?? line.itemID.rawValue,
                                       quantity: line.quantity)
            }
            let itemsJSON = String(decoding: try APIJSONCoding.encode(items), as: UTF8.self)
            try db.execute(sql: """
                INSERT INTO diary_reward_claim (user_id, diary_id, tier, claimed_at, items_json)
                VALUES (?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, diary.rawValue, tier.rawValue, date.timeIntervalSince1970, itemsJSON])
            for item in items {
                try bagAdjust(db, item: ItemID(rawValue: item.itemID), by: item.quantity, at: date, for: user)
            }
            return DiaryRewardClaimReceipt(diary: diary, tier: tier, items: items, claimedAt: date, duplicate: false)
        }
    }

    public func strike(taskID: String, at date: Date, for user: UserID) async throws -> DiariesPayload {
        try validate(date)
        return try await database.writer.write { db in
            let snapshot = source.current
            guard snapshot.catalogue.task(taskID) != nil else { throw DiaryStoreError.notFound }
            let evidence = try currentEvidence(in: db, for: user, at: date)
            let existingStrikes = try readStrikes(in: db, for: user)
            let beforeStandings = DiaryJudge.evaluate(evidence, tasks: snapshot.catalogue.tasks,
                strikes: DiaryBook.strikeMap(existingStrikes), rules: rules)
            guard let completion = beforeStandings.first(where: { $0.taskID == taskID })?.completion else {
                throw DiaryStoreError.taskNotDone
            }
            // One row per id in the tick's whole duplicate cluster, all at
            // the same instant: a plain INSERT, because the judge guarantees
            // a ticked task's cluster holds no already-struck id, so a key
            // clash here is a bug that must fail loudly rather than being
            // swallowed by `OR IGNORE`.
            for ref in completion.linkedRefs {
                try db.execute(sql: """
                    INSERT INTO diary_strike (user_id, task_id, evidence_ref, evidence_summary, struck_at)
                    VALUES (?, ?, ?, ?, ?)
                    """, arguments: [user.rawValue, taskID, ref, completion.summary, date.timeIntervalSince1970])
            }
            return try materialise(in: db, for: user, at: date, snapshot: snapshot, evidence: evidence,
                                   forcedSeenTaskID: taskID).payload
        }
    }

    public func restore(taskID: String, at date: Date, for user: UserID) async throws -> DiariesPayload {
        try validate(date)
        return try await database.writer.write { db in
            let snapshot = source.current
            guard snapshot.catalogue.task(taskID) != nil else { throw DiaryStoreError.notFound }
            guard let latestStruckAt = try Double.fetchOne(db, sql: """
                SELECT MAX(struck_at) FROM diary_strike WHERE user_id = ? AND task_id = ?
                """, arguments: [user.rawValue, taskID]) else {
                throw DiaryStoreError.taskNotStruck
            }
            // Every row of the task's latest `struck_at`, whatever evidence
            // it names: `strike` may have written several (one per linked
            // id), and a row can outlive the evidence it names entirely
            // (the workout it points at soft-deleted since), which is
            // harmless here — this delete only keys on the task and the
            // instant, never on whether that evidence still exists.
            try db.execute(sql: """
                DELETE FROM diary_strike WHERE user_id = ? AND task_id = ? AND struck_at = ?
                """, arguments: [user.rawValue, taskID, latestStruckAt])
            let evidence = try currentEvidence(in: db, for: user, at: date)
            return try materialise(in: db, for: user, at: date, snapshot: snapshot, evidence: evidence,
                                   forcedSeenTaskID: taskID).payload
        }
    }

    private func validate(_ date: Date) throws {
        guard enabled else { throw DiaryStoreError.unavailable }
        guard date.timeIntervalSince1970.isFinite else { throw DiaryStoreError.invalid("invalid_date") }
    }

    // MARK: - Materialisation

    /// Judges `evidence` against `snapshot.catalogue` with the strikes on
    /// record right now, upserts every task's notice state
    /// (`DiaryBook.noticeUpdates`) and builds the payload from the updated
    /// rows — never from the judge's standings directly, so `forcedSeenTaskID`
    /// (a person's own strike or restore) can override what the general pass
    /// would otherwise have announced for that one task.
    ///
    /// `forcedSeenTaskID`, when given, is excluded from the general upsert
    /// pass; if the judge now ticks it, its notice state is instead written
    /// with the tick's own evidence, `noticedAt` and `seenAt` both `date` —
    /// seen the instant it is written, so a person's own swipe never raises
    /// a "Well done!" for that task. If the task is not ticked, nothing is
    /// written for it at all: an unticked task's state is always left
    /// exactly as it was.
    private func materialise(
        in db: Database, for user: UserID, at date: Date, snapshot: DiaryCatalogueSource.Snapshot,
        evidence: DiaryEvidence, forcedSeenTaskID: String? = nil
    ) throws -> Materialised {
        let strikes = try readStrikes(in: db, for: user)
        let standings = DiaryJudge.evaluate(evidence, tasks: snapshot.catalogue.tasks,
            strikes: DiaryBook.strikeMap(strikes), rules: rules)

        let existingStates = try readNoticeStates(in: db, for: user)
        let updates = DiaryBook.noticeUpdates(standings: standings, states: existingStates, at: date)
        for update in updates where update.taskID != forcedSeenTaskID {
            try upsertNoticeState(db, update, for: user)
        }
        if let forcedSeenTaskID, let completion = standings.first(where: { $0.taskID == forcedSeenTaskID })?.completion {
            try upsertNoticeState(db, DiaryBook.NoticeState(
                taskID: forcedSeenTaskID, evidenceRef: completion.evidenceRef, linkedRefs: completion.linkedRefs,
                noticedAt: date, seenAt: date
            ), for: user)
        }

        // `nt-diary-notices`: a tier or whole-diary lock-screen push, never a
        // single task. The announced-at row is recorded whenever `materialise`
        // runs at all — which is only while `enabled` (`DIARIES_ENABLED`) is
        // true — regardless of `pushEnabled`: recording is what makes the
        // dedupe durable, and it must happen even with push off, or
        // switching `DIARY_PUSH_ENABLED` on later would find every tier
        // Ollie has already finished looking "newly complete" and queue a
        // push for each of them (review, PR #240, blocker). Only the actual
        // delivery is gated on `pushEnabled` (`enqueueDiaryTierPushes` reads
        // it internally). Every call site shares this one path (`GET
        // /diaries`, `POST /diaries/outings`, a strike, a restore, a claim,
        // and the post-score-commit hook), so a tier's completion is
        // announced from whichever of them next observes it, exactly once.
        //
        // The one-time per-user baseline (re-review, PR #240) runs first,
        // in this same write: it silently records every tier already
        // complete the first time this user is ever materialised, so a
        // deployment that starts with `DIARY_PUSH_ENABLED=true` — never
        // having been off — cannot flood a real account with its entire
        // history. After it runs, everything it just backfilled is already
        // recorded, so the ordinary pass below finds nothing new for it.
        try baselineDiaryTierPushIfNeeded(standings: standings, catalogue: snapshot.catalogue, at: date, in: db, for: user)
        let diaryTierCandidates = try newlyCompleteDiaryTiers(standings: standings, catalogue: snapshot.catalogue, in: db, for: user)
        if !diaryTierCandidates.isEmpty {
            try enqueueDiaryTierPushes(diaryTierCandidates, diaryComplete: { diary in
                DiaryTier.allCases.allSatisfy {
                    DiaryBook.tierIsComplete(diary, $0, standings: standings, catalogue: snapshot.catalogue)
                }
            }, catalogue: snapshot.catalogue, pushEnabled: pushEnabled, deliveryCreationEnabled: deliveryCreationEnabled,
                at: date, in: db, for: user)
        }

        let refreshedStates = try readNoticeStates(in: db, for: user)
        let claims = try readStoredClaims(in: db, for: user)
        let evidenceSince = try readEvidenceSince(in: db, for: user)
        let library = try readLibraryTemplates(in: db, for: user)
        let payload = DiaryBook.payload(catalogue: snapshot.catalogue, catalogueVersion: snapshot.version,
            standings: standings, strikes: strikes, noticeStates: refreshedStates, claims: claims,
            evidenceSince: evidenceSince, library: library,
            guides: DiaryGuides.guides(tasks: snapshot.catalogue.tasks, standings: standings, evidence: evidence,
                                       library: library, rules: rules))
        let score = try achievementScore(of: payload.diaries, in: db, for: user, at: date)
        // Catalogue order for free: `standings` follows `snapshot.catalogue
        // .tasks`, and `noticeUpdates` maps over `standings` preserving
        // order, so `updates` already is catalogue order.
        let newlyCompleted = updates
            .filter { $0.noticedAt == date && $0.taskID != forcedSeenTaskID }
            .map(\.taskID)
        return Materialised(payload: payload.scoring(score), standings: standings, newlyCompleted: newlyCompleted)
    }

    /// The points of today's ticks, and the rank they reach.
    private func achievementScore(of diaries: [DiaryPayload], in db: Database, for user: UserID,
                                  at date: Date) throws -> AchievementScorePayload {
        let points = AchievementScore.points(in: diaries)
        let earned = AchievementScore.rank(at: points)
        let stored = try Row.fetchOne(db, sql: """
            SELECT rank, seen_at FROM achievement_rank WHERE user_id = ? ORDER BY rank DESC LIMIT 1
            """, arguments: [user.rawValue])
        var reached: Int = stored?["rank"] ?? 0
        var isNew = stored.map { ($0["seen_at"] as Double?) == nil } ?? false
        while reached < earned {
            reached += 1
            isNew = true
            try db.execute(sql: "INSERT INTO achievement_rank (user_id, rank, reached_at) VALUES (?, ?, ?)",
                           arguments: [user.rawValue, reached, date.timeIntervalSince1970])
        }
        return AchievementScore.payload(points: points, reached: reached, isNew: isNew)
    }

    /// The immutable Hevy trace, the Health outings the phone has submitted
    /// and the mindful sittings it was paid Prayer for, resolved into one
    /// `DiaryEvidence` the judge reads.
    private func currentEvidence(in db: Database, for user: UserID, at date: Date) throws -> DiaryEvidence {
        let sets = try readSets(in: db, for: user)
        let healthOutings = try readStoredOutings(in: db, for: user) + readMindfulSittings(in: db, for: user)
        let pauses = try readPauses(in: db, for: user, now: date)
        // `readingResolver` needs the open `Database` and cannot be captured
        // inside `DiaryEvidence`'s `@Sendable` closure, so every distinct set
        // date is resolved up front, inside this same transaction, and the
        // judge is handed a plain cache lookup instead. `date` itself is for
        // the guides, which say what would tick a task now.
        let resolveBodyMass = bodyMass.readingResolver
        var resolving: [Date: BodyMassReading] = [:]
        for occurredAt in Set(sets.map(\.occurredAt) + [date]) {
            resolving[occurredAt] = try resolveBodyMass(db, occurredAt, user)
        }
        // Rebound as a `let` so the `@Sendable` closure below captures an
        // immutable snapshot rather than the loop's mutable box.
        let massByDate = resolving
        return DiaryEvidence(sets: sets, healthOutings: healthOutings,
            bodyMass: { massByDate[$0] }, pauses: pauses, now: date)
    }
}

/// What a player's achievements come to at one moment.
struct AchievementsStanding: Equatable, Sendable {
    struct Tier: Hashable, Sendable {
        let diary: DiaryID
        let tier: DiaryTier
    }

    let ticked: Set<String>
    /// The number of the highest rank its points reach. 0 for none.
    let rank: Int
    /// The tiers with every task ticked, whose reward can be claimed.
    let whole: Set<Tier>

    var rankName: String? { rank > 0 ? AchievementScore.ranks[rank - 1].name : nil }
}

extension SQLiteDiaryStore {
    /// Judged as `diaries` does, and nothing is written: no notice, no rank, no
    /// push. Nil while there are no diaries.
    func achievements(in db: Database, at date: Date, for user: UserID) throws -> AchievementsStanding? {
        guard enabled else { return nil }
        let catalogue = source.current.catalogue
        let standings = DiaryJudge.evaluate(try currentEvidence(in: db, for: user, at: date), tasks: catalogue.tasks,
                                            strikes: DiaryBook.strikeMap(try readStrikes(in: db, for: user)), rules: rules)
        let ticked = Set(standings.filter { $0.completion != nil }.map(\.taskID))
        let points = catalogue.tasks.filter { ticked.contains($0.id) }.reduce(0) { $0 + AchievementScore.points(for: $1) }
        let whole = catalogue.diaries.flatMap { diary in
            DiaryTier.allCases.filter { DiaryBook.tierIsComplete(diary.id, $0, standings: standings, catalogue: catalogue) }
                .map { AchievementsStanding.Tier(diary: diary.id, tier: $0) }
        }
        return AchievementsStanding(ticked: ticked, rank: AchievementScore.rank(at: points), whole: Set(whole))
    }
}

private struct Materialised {
    let payload: DiariesPayload
    let standings: [DiaryStanding]
    /// Task ids this call's notice updates newly announced (`noticedAt ==
    /// date`), in catalogue order — a re-point keeps its earlier date and
    /// never appears here.
    let newlyCompleted: [String]
}

// MARK: - Reads

/// The immutable Hevy trace, scoped to this user at every join so a shared
/// workout id could never pull in another account's exercises or sets (the
/// house form: `SQLiteStrengthStandardsStore.swift`'s `readObservations`). A
/// soft-deleted workout drops out here, and stays out on every later
/// read — nothing stores a tick, so there is nothing left to reconcile.
private func readSets(in db: Database, for user: UserID) throws -> [DiarySetEvidence] {
    try Row.fetchAll(db, sql: """
        SELECT wl.workout_id, wl.started_at, wl.ended_at, we.exercise_index, ws.set_index,
               we.template_id, COALESCE(et.title, we.title) AS title, et.type, et.primary_muscle_group,
               COALESCE(et.is_custom, 0) AS is_custom, ws.set_type, ws.weight_kg, ws.repetitions,
               ws.duration_seconds, ws.distance_metres
        FROM workout_set ws
        JOIN workout_exercise we ON we.workout_id = ws.workout_id AND we.exercise_index = ws.exercise_index
        JOIN workout_log wl ON wl.workout_id = ws.workout_id AND we.user_id = wl.user_id AND ws.user_id = wl.user_id
        LEFT JOIN exercise_template et ON et.id = we.template_id
        WHERE wl.user_id = ? AND wl.deleted_at IS NULL
        ORDER BY wl.ended_at, wl.workout_id, we.exercise_index, ws.set_index
        """, arguments: [user.rawValue]).map { row in
        let startedAt: Double? = row["started_at"]
        let endedAt: Double = row["ended_at"]
        return DiarySetEvidence(
            workoutID: row["workout_id"],
            startedAt: startedAt.map(Date.init(timeIntervalSince1970:)),
            occurredAt: Date(timeIntervalSince1970: endedAt),
            exerciseIndex: row["exercise_index"],
            setIndex: row["set_index"],
            templateID: row["template_id"],
            title: row["title"],
            templateType: row["type"],
            primaryMuscleGroup: row["primary_muscle_group"],
            isCustom: row["is_custom"],
            setType: row["set_type"],
            weightKilograms: row["weight_kg"],
            repetitions: row["repetitions"],
            durationSeconds: row["duration_seconds"],
            distanceMetres: row["distance_metres"]
        )
    }
}

/// The whole cached Hevy exercise library, for `DiaryAdvancement`'s "counts
/// towards" rule — every template ever cached, not only the ones a set has
/// used (the same house form `SQLiteLiftRecordsStore.readTemplates` reads),
/// so an untrained variant of an already-trained lift can still be matched.
/// Never one that somebody else made up.
private func readLibraryTemplates(in db: Database, for user: UserID) throws -> [DiaryLibraryTemplate] {
    try Row.fetchAll(db, sql: """
        SELECT id, title, type, primary_muscle_group, COALESCE(is_custom, 0) AS is_custom
        FROM exercise_template WHERE \(SQLiteLiftRecordsStore.isVisibleTemplate) ORDER BY id
        """, arguments: SQLiteLiftRecordsStore.visibleTemplateArguments(for: user)).map { row in
        DiaryLibraryTemplate(
            id: row["id"], title: row["title"] ?? row["id"], type: row["type"],
            primaryMuscleGroup: row["primary_muscle_group"], isCustom: row["is_custom"])
    }
}

/// Whether an outing is another player's. One phone can sign in as two people,
/// and reads the same Health for both. An outing belongs to the player who was
/// paid for it, and one that nobody was paid for to the first who sent it.
private func isAnotherPlayers(_ outingID: String, than user: UserID, in db: Database) throws -> Bool {
    if try anotherPlayerSent(healthSample: outingID, than: user, in: db) { return true }
    return try Bool.fetchOne(db, sql: """
        SELECT EXISTS (SELECT 1 FROM diary_outing WHERE outing_id = ? AND user_id <> ?)
            AND NOT EXISTS (SELECT 1 FROM activity_record WHERE user_id = ? AND record_id = ?)
            AND NOT EXISTS (SELECT 1 FROM derived_award WHERE user_id = ? AND award_id = ?)
        """, arguments: [outingID, user.rawValue, user.rawValue, ActivityAwards.healthRecordID(workoutUUID: outingID),
                         user.rawValue, DerivedAwardConstants.awardIDPrefix + outingID]) ?? false
}

/// Every outing the phone has ever submitted, read from its typed columns
/// straight into evidence (never through `payload_json`, which stays the
/// canonical form `recordOutings` compares for duplicate/conflict detection
/// only). A row whose `kind` no longer parses is skipped rather than
/// thrown — the judge's own rule (bad data is skipped, never thrown) applied
/// to stored evidence too, so one odd row cannot hide every other tick. The
/// judge groups duplicate outings itself (`DiaryOutings.groups`). The phone
/// sends each Health workout for its XP too, so one whose Log entry was deleted
/// counts for nothing here either, and nor does another device's copy of it.
///
/// Outings from before the player's first workout are kept to race and rank
/// (`wantsOlderOutings`), and tick nothing: a tick can pay a reward. The phone
/// always sent the last 30 days when there was no workout yet, so an outing
/// that was recent when it arrived still counts. Deleted workouts hold the
/// line where it was, or deleting the first one would take ticks away.
///
/// Nor does one from before the day its player joined. One that came before that
/// rule did still counts, because it may have ticked something already.
private func readStoredOutings(in db: Database, for user: UserID) throws -> [DiaryOutingEvidence] {
    /// 30 December 2026.
    let joiningDayRuleBegan = 1_798_588_800.0
    let countsFrom = try trainingCountsFrom(in: db, for: user)?.timeIntervalSince1970 ?? 0
    // The copy carries an ID of its own, so it is known by its times. A
    // recording of the same run that still stands in the Log keeps the tick.
    let deleted = try healthActivityTimes(deleted: true, in: db, for: user)
    let standing = deleted.isEmpty ? [] : try healthActivityTimes(deleted: false, in: db, for: user)
    func holds(_ times: [(start: Double, end: Double)], _ start: Double, _ end: Double) -> Bool {
        times.contains { abs($0.start - start) <= sameOutingSeconds && abs($0.end - end) <= sameOutingSeconds }
    }
    return try Row.fetchAll(db, sql: """
        SELECT outing_id, kind, started_at, ended_at, duration_seconds, distance_metres, ascent_metres
        FROM diary_outing outing WHERE user_id = ?
          AND (ended_at >= recorded_at - 31 * 86400
               -- A minute, because the phone's copy of a time drops the fraction.
               OR ended_at >= (SELECT MIN(log.ended_at) FROM workout_log log WHERE log.user_id = outing.user_id) - 60)
          AND (ended_at >= ? OR recorded_at < ?)
          AND NOT EXISTS (SELECT 1 FROM activity_record record
                          WHERE record.user_id = outing.user_id
                            AND record.record_id = '\(ActivityAwards.healthRecordID(workoutUUID: ""))' || outing.outing_id
                            AND \(activityIsDeletedSQL("record")))
          AND NOT EXISTS (SELECT 1 FROM workout_log award
                          WHERE award.user_id = outing.user_id AND award.deleted_at IS NOT NULL
                            AND award.workout_id = '\(DerivedAwardConstants.awardIDPrefix)' || outing.outing_id)
        """, arguments: [user.rawValue, countsFrom, joiningDayRuleBegan]).compactMap { row in
        guard let kind = DiaryOutingKind(rawValue: row["kind"]) else { return nil }
        let startedAt: Double = row["started_at"]
        let endedAt: Double = row["ended_at"]
        guard !holds(deleted, startedAt, endedAt) || holds(standing, startedAt, endedAt) else { return nil }
        return DiaryOutingEvidence(
            id: row["outing_id"], source: .health, kind: kind,
            startedAt: Date(timeIntervalSince1970: startedAt), endedAt: Date(timeIntervalSince1970: endedAt),
            durationSeconds: row["duration_seconds"], distanceMetres: row["distance_metres"],
            ascentMetres: row["ascent_metres"])
    }
}

/// When each recorded Health activity began and ended, for those deleted from
/// the Log or for those still in it.
private func healthActivityTimes(deleted: Bool, in db: Database, for user: UserID) throws -> [(start: Double, end: Double)] {
    try Row.fetchAll(db, sql: """
        SELECT record.window_start, record.window_end FROM activity_record record
        WHERE record.user_id = ? AND record.source = 'health' AND \(deleted ? "" : "NOT ")\(activityIsDeletedSQL("record"))
        """, arguments: [user.rawValue]).map { ($0["window_start"], $0["window_end"]) }
}

/// Every mindful sitting the phone has been paid Prayer for. The server
/// already holds each as a `derived_award`, so the phone sends the diaries
/// nothing more: one award is one sitting (`DiaryOutings.mindfulSitting`).
/// Divided by `formula_version`, what the phone priced `xp` with, and never
/// `scoring_version`, which a rescore rewrites. A row that cannot be read as
/// a sitting is skipped, the same rule stored outings follow, and one whose
/// history entry was deleted drops out as a deleted workout does.
private func readMindfulSittings(in db: Database, for user: UserID) throws -> [DiaryOutingEvidence] {
    try Row.fetchAll(db, sql: """
        SELECT award.award_id, award.xp, award.occurred_at, award.formula_version
        FROM derived_award award
        WHERE award.user_id = ? AND award.source = 'healthkit.mindful-minutes'
          AND NOT EXISTS (
              SELECT 1 FROM workout_log wl
              WHERE wl.user_id = award.user_id AND wl.workout_id = award.award_id AND wl.deleted_at IS NOT NULL
          )
        """, arguments: [user.rawValue]).compactMap { row in
        let endedAt: Double = row["occurred_at"]
        return DiaryOutings.mindfulSitting(
            awardID: row["award_id"], xp: row["xp"], endedAt: Date(timeIntervalSince1970: endedAt),
            formulaVersion: row["formula_version"])
    }
}

/// Raw, untruncated pause intervals, reusing `rawPauseIntervals`
/// (`SQLiteSkillDecayStore.swift`) rather than repeating its query and row
/// decoding, converted to `DateInterval`, which the judge takes directly. An
/// open pause (`ended_at IS NULL`) is still open at `date`; a row whose end
/// somehow precedes its start is dropped rather than handed to
/// `DateInterval`, which traps on that.
private func readPauses(in db: Database, for user: UserID, now date: Date) throws -> [DateInterval] {
    try rawPauseIntervals(in: db, for: user).compactMap { interval in
        let end = interval.end ?? date
        guard end >= interval.start else { return nil }
        return DateInterval(start: interval.start, end: end)
    }
}

private func readStrikes(in db: Database, for user: UserID) throws -> [DiaryBook.Strike] {
    try Row.fetchAll(db, sql: """
        SELECT task_id, evidence_ref, evidence_summary, struck_at FROM diary_strike WHERE user_id = ?
        """, arguments: [user.rawValue]).map { row in
        let struckAt: Double = row["struck_at"]
        return DiaryBook.Strike(taskID: row["task_id"], evidenceRef: row["evidence_ref"],
            evidenceSummary: row["evidence_summary"], struckAt: Date(timeIntervalSince1970: struckAt))
    }
}

/// A row whose `linked_refs` JSON fails to decode is skipped rather than
/// thrown — the same "bad data is skipped, never thrown" rule stored outings
/// follow: a notice is advisory, never something a dropped row could make
/// pay out or unlock twice, unlike a claim.
private func readNoticeStates(in db: Database, for user: UserID) throws -> [DiaryBook.NoticeState] {
    try Row.fetchAll(db, sql: """
        SELECT task_id, evidence_ref, linked_refs, noticed_at, seen_at FROM diary_notice WHERE user_id = ?
        """, arguments: [user.rawValue]).compactMap { row in
        let linkedRefsJSON: String = row["linked_refs"]
        guard let refs = try? APIJSONCoding.decode([String].self, from: Data(linkedRefsJSON.utf8)) else { return nil }
        let noticedAt: Double = row["noticed_at"]
        let seenAt: Double? = row["seen_at"]
        return DiaryBook.NoticeState(
            taskID: row["task_id"], evidenceRef: row["evidence_ref"], linkedRefs: Set(refs),
            noticedAt: Date(timeIntervalSince1970: noticedAt), seenAt: seenAt.map(Date.init(timeIntervalSince1970:)))
    }
}

private func upsertNoticeState(_ db: Database, _ state: DiaryBook.NoticeState, for user: UserID) throws {
    let linkedRefsJSON = String(decoding: try APIJSONCoding.encode(state.linkedRefs.sorted()), as: UTF8.self)
    try db.execute(sql: """
        INSERT INTO diary_notice (user_id, task_id, evidence_ref, linked_refs, noticed_at, seen_at)
        VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT (user_id, task_id) DO UPDATE SET
            evidence_ref = excluded.evidence_ref, linked_refs = excluded.linked_refs,
            noticed_at = excluded.noticed_at, seen_at = excluded.seen_at
        """, arguments: [user.rawValue, state.taskID, state.evidenceRef, linkedRefsJSON,
                          state.noticedAt.timeIntervalSince1970, state.seenAt?.timeIntervalSince1970])
}

/// Unlike a stored notice or outing row, a claim row that fails to parse is
/// thrown rather than skipped: dropping it would make its tier look
/// unclaimed again, and `claimReward` would pay it a second time.
private func readStoredClaims(in db: Database, for user: UserID) throws -> [DiaryBook.StoredClaim] {
    try Row.fetchAll(db, sql: "SELECT diary_id, tier, claimed_at FROM diary_reward_claim WHERE user_id = ?",
        arguments: [user.rawValue]).map { row in
        guard let diary = DiaryID(rawValue: row["diary_id"]), let tier = DiaryTier(rawValue: row["tier"]) else {
            throw SQLiteDiaryStoreError.corruptClaim
        }
        let claimedAt: Double = row["claimed_at"]
        return DiaryBook.StoredClaim(diary: diary, tier: tier, claimedAt: Date(timeIntervalSince1970: claimedAt))
    }
}

private func readEvidenceSince(in db: Database, for user: UserID) throws -> Date? {
    guard let row = try Row.fetchOne(db, sql: """
        SELECT MIN(ended_at) AS earliest FROM workout_log WHERE user_id = ? AND deleted_at IS NULL
        """, arguments: [user.rawValue]) else { return nil }
    let earliest: Double? = row["earliest"]
    return earliest.map(Date.init(timeIntervalSince1970:))
}
