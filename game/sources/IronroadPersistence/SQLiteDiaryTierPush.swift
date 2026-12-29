import Foundation
import GRDB
import IronroadCore
import IronroadServer

func migrateDiaryTierPush(in db: Database) throws {
    let dateLowerBound = -62_135_596_800.0
    let dateUpperBound = 253_402_300_799.999
    try db.execute(sql: """
        CREATE TABLE diary_tier_notice (
            user_id TEXT NOT NULL,
            event_id TEXT NOT NULL CHECK (
                length(CAST(event_id AS BLOB)) = 36 AND substr(event_id, 1, 4) = 'evt_'
                AND substr(event_id, 5) = lower(substr(event_id, 5))
                AND substr(event_id, 5) NOT GLOB '*[^0-9a-f]*'
            ),
            diary_id TEXT NOT NULL,
            tier TEXT NOT NULL CHECK (tier IN ('easy', 'medium', 'hard', 'elite')),
            diary_complete INTEGER NOT NULL CHECK (diary_complete IN (0, 1)),
            finalized_at DOUBLE NOT NULL CHECK (finalized_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            presentation_json TEXT NOT NULL,
            PRIMARY KEY (user_id, diary_id, tier),
            UNIQUE (user_id, event_id)
        )
        """)
    try db.execute(sql: """
        CREATE TABLE diary_tier_push_delivery (
            user_id TEXT NOT NULL,
            delivery_id TEXT PRIMARY KEY NOT NULL
                CHECK (length(CAST(delivery_id AS BLOB)) BETWEEN 1 AND 64),
            event_id TEXT NOT NULL,
            installation_id TEXT NOT NULL,
            platform TEXT NOT NULL CHECK (platform IN ('ios', 'watchos')),
            registration_revision INTEGER NOT NULL CHECK (registration_revision >= 1),
            apns_id TEXT NOT NULL UNIQUE CHECK (length(apns_id) = 36 AND apns_id = lower(apns_id)),
            collapse_id TEXT NOT NULL CHECK (length(CAST(collapse_id AS BLOB)) BETWEEN 1 AND 64),
            state TEXT NOT NULL CHECK (state IN ('pending', 'leased', 'retry_wait', 'accepted', 'dead_letter', 'cancelled')),
            attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
            created_at DOUBLE NOT NULL CHECK (created_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            due_at DOUBLE NOT NULL CHECK (due_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            expires_at DOUBLE NOT NULL CHECK (
                expires_at BETWEEN \(dateLowerBound) AND \(dateUpperBound) AND expires_at >= created_at
            ),
            lease_id TEXT,
            lease_expires_at DOUBLE CHECK (lease_expires_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            completed_at DOUBLE CHECK (completed_at BETWEEN \(dateLowerBound) AND \(dateUpperBound)),
            provider_status INTEGER,
            failure_kind TEXT CHECK (failure_kind IN ('transient', 'rate_limited', 'invalid_token', 'permanent', 'expired')),
            failure_reason TEXT CHECK (failure_reason IS NULL OR length(CAST(failure_reason AS BLOB)) BETWEEN 1 AND 256),
            silent_sent INTEGER NOT NULL DEFAULT 0,
            FOREIGN KEY (user_id, event_id) REFERENCES diary_tier_notice (user_id, event_id)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            FOREIGN KEY (installation_id, platform) REFERENCES device_push_registration (installation_id, platform)
                ON UPDATE RESTRICT ON DELETE RESTRICT,
            UNIQUE (event_id, installation_id, platform, registration_revision),
            CHECK ((state = 'leased' AND lease_id IS NOT NULL AND lease_expires_at IS NOT NULL)
                OR (state <> 'leased' AND lease_id IS NULL AND lease_expires_at IS NULL))
        )
        """)
    try db.execute(sql: "CREATE INDEX idx_diary_tier_push_delivery_due ON diary_tier_push_delivery (state, due_at, expires_at)")
    // Re-review (PR #240): v63 has never applied in production, so it is
    // still safe to extend rather than adding a v64. Deploying with
    // `DIARY_PUSH_ENABLED=true` from the very first boot would otherwise
    // flood a real account: `diary_tier_notice` starts empty, so the first
    // `materialise` would see every tier Ollie has ever finished as "newly
    // complete" with nothing yet recorded for it. One row per user marks
    // that the one-time silent backfill (`SQLiteDiaryStore.materialise`)
    // has already run, so it is never repeated and never mistaken for "this
    // user has completed nothing" — a genuinely fresh account still gets
    // this row on its first read, with zero backfilled tiers underneath it.
    try db.execute(sql: """
        CREATE TABLE diary_tier_push_baseline (
            user_id TEXT PRIMARY KEY NOT NULL,
            baselined_at DOUBLE NOT NULL CHECK (baselined_at BETWEEN \(dateLowerBound) AND \(dateUpperBound))
        )
        """)
}

/// One-time, per-user silent backfill (re-review, PR #240): records every
/// tier complete right now with no delivery, then marks the user
/// baselined, so a deployment that starts with `DIARY_PUSH_ENABLED=true`
/// (never having been off first) never floods a real account with every
/// tier it has ever finished — `diary_tier_notice` otherwise starts empty,
/// so the first `materialise` would see all of them as "newly complete".
/// Deliberately keyed on `diary_tier_push_baseline`, never on "this user
/// has no `diary_tier_notice` rows": a genuinely fresh account with
/// nothing complete yet must still be marked baselined on its first read,
/// or its first *real* completion would be silently swallowed by whatever
/// naively treated "no rows" as "needs backfill". Must run before the
/// caller's own `newlyCompleteDiaryTiers` pass, in the same write
/// transaction, so every tier this backfills is already recorded — and so
/// invisible to that pass — by the time it runs. Returns whether this call
/// performed the backfill (always at most once per user, ever).
///
/// Accepted gap (final review, PR #240): if a brand-new player's very
/// first diary read is the after-workout hook itself, and that workout
/// also completes a tier, this backfill cannot tell that apart from real
/// backlog — that tier is baselined silently, with no push.
@discardableResult
func baselineDiaryTierPushIfNeeded(
    standings: [DiaryStanding], catalogue: DiaryCatalogue, at date: Date, in db: Database, for user: UserID
) throws -> Bool {
    guard try Row.fetchOne(db, sql: """
        SELECT 1 FROM diary_tier_push_baseline WHERE user_id = ?
        """, arguments: [user.rawValue]) == nil else { return false }

    var allComplete: [DiaryTierCompletionCandidate] = []
    for definition in catalogue.diaries {
        for tier in DiaryTier.allCases
        where DiaryBook.tierIsComplete(definition.id, tier, standings: standings, catalogue: catalogue) {
            allComplete.append(DiaryTierCompletionCandidate(diary: definition.id, tier: tier))
        }
    }
    if !allComplete.isEmpty {
        // Both flags forced false, not just one: the intent — nothing
        // backfilled ever sends a delivery — must hold regardless of how
        // `enqueueDiaryTierPushes`'s own gate is written.
        try enqueueDiaryTierPushes(allComplete, diaryComplete: { diary in
            DiaryTier.allCases.allSatisfy { DiaryBook.tierIsComplete(diary, $0, standings: standings, catalogue: catalogue) }
        }, catalogue: catalogue, pushEnabled: false, deliveryCreationEnabled: false, at: date, in: db, for: user)
    }
    try db.execute(sql: """
        INSERT INTO diary_tier_push_baseline (user_id, baselined_at) VALUES (?, ?)
        ON CONFLICT (user_id) DO NOTHING
        """, arguments: [user.rawValue, date.timeIntervalSince1970])
    return true
}

/// One newly-complete tier this materialisation pass found, not yet
/// recorded in `diary_tier_notice`. `SQLiteDiaryStore.materialise` builds
/// these from the fresh `standings` on every call; `enqueueDiaryTierPushes`
/// is what turns them into at most one durable notice — and, when push is
/// enabled, at most one queued delivery per device — per diary.
struct DiaryTierCompletionCandidate {
    let diary: DiaryID
    let tier: DiaryTier
}

/// Every `(diary, tier)` that is complete right now under `standings` and
/// has no `diary_tier_notice` row yet for `user` — the set `enqueueDiaryTierPushes`
/// should be called with. Reading the existing rows first (rather than
/// handing every currently-complete tier to `enqueueDiaryTierPushes` and
/// relying only on its own `ON CONFLICT DO NOTHING`) matters for picking the
/// right "carrier" tier when a diary completes out of tier order — a tier
/// finished in an earlier call must never be mistaken for the one that just
/// finished the diary.
func newlyCompleteDiaryTiers(
    standings: [DiaryStanding], catalogue: DiaryCatalogue, in db: Database, for user: UserID
) throws -> [DiaryTierCompletionCandidate] {
    let announced = try Set(Row.fetchAll(db, sql: """
        SELECT diary_id, tier FROM diary_tier_notice WHERE user_id = ?
        """, arguments: [user.rawValue]).map { "\($0["diary_id"] as String).\($0["tier"] as String)" })
    var candidates: [DiaryTierCompletionCandidate] = []
    for definition in catalogue.diaries {
        for tier in DiaryTier.allCases {
            guard DiaryBook.tierIsComplete(definition.id, tier, standings: standings, catalogue: catalogue),
                  !announced.contains("\(definition.id.rawValue).\(tier.rawValue)") else { continue }
            candidates.append(DiaryTierCompletionCandidate(diary: definition.id, tier: tier))
        }
    }
    return candidates
}

/// Diaries have no discrete "event" of their own the way a Hevy workout or
/// an equipment discovery does — completion is judged live from evidence,
/// never stored. `diary_tier_notice` is therefore both the announced-at
/// receipt *and* the "event" a delivery row's `event_id` foreign key
/// targets, keyed durably by `(user_id, diary_id, tier)` so a replay,
/// restart, re-judge, or an untick-then-retick can never announce the same
/// tier twice (spec: "store the announced-at").
///
/// Called at the end of every `materialise` pass — `GET /diaries`,
/// `POST /diaries/outings`, a strike/restore, a claim, and the new
/// post-score-commit hook all share this one path, so it never matters
/// which call site happened to observe the completion first. A tier newly
/// complete in `candidates` that has no row yet is recorded exactly once,
/// and one pass sends each diary at most one push: the highest tier it
/// newly completed carries it, and any sibling tiers that completed in the
/// very same pass are recorded with no delivery of their own. That is what
/// keeps a newly published diary to a single notice when it is first judged
/// against a whole history (the baseline above is per player, not per
/// diary). When every tier is complete after this pass (whether newly or
/// from an earlier call), that one push speaks for the whole diary instead.
func enqueueDiaryTierPushes(
    _ candidates: [DiaryTierCompletionCandidate],
    diaryComplete: (DiaryID) -> Bool,
    catalogue: DiaryCatalogue,
    pushEnabled: Bool,
    deliveryCreationEnabled: Bool,
    at date: Date,
    in db: Database,
    for user: UserID
) throws {
    guard !candidates.isEmpty else { return }

    // Group by diary so "one push for the diary, not one per tier" is
    // decided per diary, never across diaries that both happen to complete
    // a tier in the same pass.
    var byDiary: [DiaryID: [DiaryTier]] = [:]
    for candidate in candidates {
        byDiary[candidate.diary, default: []].append(candidate.tier)
    }

    // In the order the book has them, which the outbox sends them in too.
    for definition in catalogue.diaries {
        let diary = definition.id
        guard let tiers = byDiary[diary] else { continue }
        // Catalogue order, not insertion order, so the chosen "carrier" tier
        // below is deterministic (elite last, matching "usually Elite is
        // last" in practice) rather than dependent on `standings` order.
        let orderedTiers = DiaryTier.allCases.filter { tiers.contains($0) }
        let isDiaryComplete = diaryComplete(diary)
        // Only the last newly-completed tier carries a delivery: the others
        // are still recorded (so they are never re-detected as "newly
        // complete" on a later call, and their rewards are as claimable as
        // ever) but queue no push of their own.
        //
        // Accepted gap (review, PR #240, non-blocking): a tier that unticks
        // after being announced (a strike) keeps its `diary_tier_notice`
        // row — unticking is never itself a reason to touch it, the same
        // rule `DiaryBook.noticeUpdates` already applies to task notices.
        // If it later re-completes, it is not a member of `candidates` here
        // (it already has a row), so it can never become — or contribute to
        // — a `carrierTier` on that later pass. A diary that only becomes
        // fully complete because of that re-completion, with every other
        // tier already announced, then has no candidate at all this pass:
        // `enqueueDiaryTierPushes` is never called for it, and the
        // whole-diary push is lost. No behaviour change here for now.
        let carrierTier = orderedTiers.last
        for tier in orderedTiers {
            // `diaryComplete` marks the *stored event*, not merely "was the
            // diary complete at this instant": only the carrier's row is the
            // diary-completion event (the only one that ever gets the
            // diary-complete copy). A sibling tier that happened to complete
            // in the very same pass is still an ordinary tier completion —
            // recorded so it is never re-detected later, but never mistaken
            // for the diary event itself.
            let isCarrier = tier == carrierTier
            try recordDiaryTierNotice(
                diary: diary, definition: definition, tier: tier, diaryComplete: isDiaryComplete && isCarrier,
                sendsPush: isCarrier, catalogue: catalogue, pushEnabled: pushEnabled,
                deliveryCreationEnabled: deliveryCreationEnabled, at: date, in: db, for: user
            )
        }
    }
}

private func recordDiaryTierNotice(
    diary: DiaryID, definition: DiaryDefinition, tier: DiaryTier, diaryComplete: Bool,
    sendsPush: Bool, catalogue: DiaryCatalogue, pushEnabled: Bool, deliveryCreationEnabled: Bool,
    at date: Date, in db: Database, for user: UserID
) throws {
    let eventID = "evt_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    let title = diaryComplete ? DiaryCopy.pushDiaryCompleteTitle(definition) : DiaryCopy.pushTierTitle(definition, tier)
    let body: String
    if diaryComplete {
        body = DiaryCopy.pushDiaryCompleteBody(definition)
    } else {
        // The live catalogue, never `DiaryCatalogue.builtIn`: a QA or test
        // catalogue's own reward lines must be what the copy names.
        let rewardNames = catalogue.rewards(diary: diary, tier: tier)
            .map { ItemCatalog.item($0.itemID)?.name ?? $0.itemID.rawValue }
        body = DiaryCopy.pushTierBody(definition, tier, rewardNames: rewardNames)
    }
    let presentation = try WorkoutOutcomePresentationPayload(
        contentVersion: 1, category: .diaryTier, categoryIdentifier: .diaryTier,
        title: title, body: body, iconToken: .adventureLog, actionIdentifier: .viewDiary,
        actionTitle: "View diary", route: .diaryTier).validated()
    let presentationJSON = String(decoding: try APIJSONCoding.encode(presentation), as: UTF8.self)

    try db.execute(sql: """
        INSERT INTO diary_tier_notice (user_id, event_id, diary_id, tier, diary_complete, finalized_at, presentation_json)
        VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT (user_id, diary_id, tier) DO NOTHING
        """, arguments: [user.rawValue, eventID, diary.rawValue, tier.rawValue, diaryComplete,
            date.timeIntervalSince1970, presentationJSON])
    // Someone else already recorded this tier (a concurrent materialise):
    // never enqueue a second delivery for a row this call did not itself
    // insert.
    guard db.changesCount == 1, sendsPush, deliveryCreationEnabled, pushEnabled else { return }

    // `nt-diary-notices` review (PR #240): no diary-specific opt-out exists
    // yet and the phone is being edited in parallel, so a finished tier
    // rides the existing level-ups preference — the same "check the switch
    // only when queueing" treatment `queueEquipmentDiscoveryPush` gives
    // `loot_ready`. `SQLiteNotificationEventKind.diaryTier.optOutPreferenceColumn`
    // (`"level_ups"`) is the belt-and-braces half: it cancels an
    // already-queued delivery if the preference flips off before it sends.
    let levelUpsPreference = try Bool.fetchOne(db,
        sql: "SELECT level_ups FROM notification_preference WHERE user_id = ? AND singleton_id = 1",
        arguments: [user.rawValue]) ?? NotificationPreferenceSet.defaults.levelUps
    guard levelUpsPreference else { return }

    let registrations = try Row.fetchAll(db, sql: """
        SELECT installation_id, platform, revision FROM device_push_registration
        WHERE user_id = ? AND enabled = 1 ORDER BY installation_id, platform
        """, arguments: [user.rawValue])
    for registration in registrations {
        try db.execute(sql: """
            INSERT INTO diary_tier_push_delivery
                (user_id, delivery_id, event_id, installation_id, platform, registration_revision,
                 apns_id, collapse_id, state, created_at, due_at, expires_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?, ?)
            """, arguments: [user.rawValue, UUID().uuidString.lowercased(), eventID,
                registration["installation_id"] as String, registration["platform"] as String,
                registration["revision"] as Int, UUID().uuidString.lowercased(), eventID,
                date.timeIntervalSince1970, date.timeIntervalSince1970,
                date.addingTimeInterval(86_400).timeIntervalSince1970])
    }
}

/// Reads back what `recordDiaryTierNotice` stored for one delivery's
/// `event_id`: the frozen presentation (title/body/etc.) and the
/// `"ironroad"` custom payload the phone's `DiaryTierPushPayload` decodes.
func readStoredDiaryTierNotice(eventID: String, for user: UserID,
                               from db: Database) throws -> (presentation: WorkoutOutcomePresentationPayload, payload: DiaryTierPushPayload)? {
    guard let row = try Row.fetchOne(db, sql: """
        SELECT diary_id, tier, diary_complete, presentation_json FROM diary_tier_notice
        WHERE user_id = ? AND event_id = ?
        """, arguments: [user.rawValue, eventID]) else { return nil }
    guard let diary = DiaryID(rawValue: row["diary_id"]), let tier = DiaryTier(rawValue: row["tier"]) else {
        throw WorkoutOutcomeStoreError.corruption
    }
    let diaryComplete: Bool = row["diary_complete"]
    let json: String = row["presentation_json"]
    do {
        let presentation = try APIJSONCoding.decode(WorkoutOutcomePresentationPayload.self, from: Data(json.utf8)).validated()
        return (presentation, DiaryTierPushPayload(diary: diary, tier: tier, diaryComplete: diaryComplete))
    } catch { throw WorkoutOutcomeStoreError.corruption }
}
