# Energy XP multiplier switched on in production

**Status:** Design written 5 October 2026; nothing built. The switch commit (`e7d0e95d`, which sets `WORKOUT_XP_FINALIZATION_POLICY = "energyEvidence"` in `fly.toml`) is on this branch and is taken out again by Task 1 of the plan, so that the smaller releases below can merge without arming it. It comes back as the plan's last task. Production stays on `immediateNeutral` (master `fly.toml:18`) until then.

**Plan:** `docs/superpowers/plans/2026-10-05-en-multiplier-on.md`. **Roadmap node:** `en-multiplier-on` (claimed). **Draft PR:** #336.

**Binding accounting amendment:** [Energy history accounting](2026-10-05-energy-history-accounting.md) governs Tasks 7/10/12: immutable original amounts, complete signed adjustments, mutation coverage and real-time floor ordering. It supersedes the former multiplier-only history design. The controller is authorised to perform this scoped work, merges and deployments; all measured rollout gates below still apply.

## Summary

On 4 October 2026 Ollie said "Yes switch on multipler". Today production pays every workout 1.00× (`WORKOUT_XP_FINALIZATION_POLICY = immediateNeutral`, roadmap node `en-workout-only-xp`, live since September). Setting the policy to `energyEvidence` makes a workout's XP depend on the player's Energy tier: Fresh legs pays more, Exhausted pays less. Switched on as the code stands, the server would wait for the iPhone's Energy reading before scoring a Hevy workout, holding levels back for up to 24 hours. Ollie's design (5 October) removes the wait: score at once from a cached Energy reading, and reconcile in the background.

This spec turns that design into something buildable. In one paragraph: the iPhone uploads a small dated **Energy snapshot** (its balance, the moment it was true, and two bookkeeping numbers) every time it refreshes Energy. When a Hevy workout arrives, the server takes the newest snapshot from before the workout began, adds the passive recovery and subtracts the workout costs it already knows about up to the workout's start (**rolling forward**), and scores the workout at that tier straight away, in the same database transaction that scores it today. Later, when the phone next opens, it sends its exact pre-workout reading through the route it already uses; if the tier differs, the server appends an **Energy check**, a separate, dated correction that shows in XP history and never takes a skill below a level the player has already seen. Checks stop once the workout is seven days old.

## What a player would experience if the switch were deployed without this card

These come from the review of PR #318 on 5 October 2026 (`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-first-run-truth-core/review.txt`, finding I-1), which read the code.

- The iPhone sends its Energy reading only when Ironroad is opened or brought back to the front, on pull-to-refresh in Energy detail, or when a new Apple Health sleep sample wakes it (if sleep recovery is on). Nothing sends it in the background, and the 15-second workout poll doesn't trigger it (`RecoveryEnergyStore.swift:691`, `:886`; `RecoveryEnergyRefreshOrchestration.swift:198-204`; `PhoneWorkoutRefreshCoordinator.swift:115-140`).
- So a workout that arrives while the app is already open stays pending until the app is left and reopened.
- If the app isn't opened, or if sleep recovery is on and no sleep ended in the 20 hours before the workout, the workout waits the full 24 hours and is then paid at 1.00×. A player can dodge the 0.75× and 0.25× penalties by not opening the app for a day. **[27 December 2026: partly true again, on purpose. With Sleep recovery on, a workout more than three days after the last reading is paid 1.00×; see [Rolling a snapshot forward](#rolling-a-snapshot-forward).]**
- Ollie's iPhone has no push registration on the server, so there is no lock-screen alert either way.
- On the day of the switch, the Home Energy card follows the policy saved on the newest workout, and every workout so far was saved under the old policy. So a player on 8 Energy sees "FULL XP" and "Energy bonuses are switched off", then gets 0.25× (finding I-3; on master since #318 the card reads `EnergyExplainer.newestSavedPolicy`, `Apps/Shared/RecoveryEnergyPresentation.swift:318-320`, called from `Apps/iOS/PhoneHomeScreen.swift:324-326`). A rollback shows the reverse.

## Ollie's decisions

- 4 October 2026: "Yes switch on multipler" (answer to #283's decision 1).
- 4 October 2026: "Pass" on the missing iPhone push registration.
- **5 October 2026, the design (Ollie):** "We should get an idea of the energy before the workout on a given day and store it as a cache and then apply the levels and XP immediately. Only in the background do you do the reconciliation with the server to confirm that the cached logic holds up." And on the 24-hour deadline: "we can design a solution where we don't need to have this constraint, as we can have it immediately with the energy levels, by smart buffering and caching and doing that server update in the background." Levels never wait for the phone, and the 24-hour timeout goes away.

### Rules already decided in this brief

These were settled in the first version of this brief and are kept as they were. Two are marked as assumptions the brief itself ruled, which Ollie can overrule.

1. Score immediately from a cached pre-workout Energy reading, rolled forward from known workout costs and passive recovery.
2. Reconcile in the background, as appended "Energy check" corrections. The original is never rewritten.
3. No 24-hour deadline and no 1.00× fallback for waiting; a workout is never held back. **[27 December 2026: still never held back, but one whose newest reading is over 72 hours old is now paid 1.00×.]**
4. [ASSUMPTION, ruled in this brief, overrule if wrong] Corrections apply in both directions, but a correction never takes a skill below a level the player has already been shown. If it would, the loss is capped at the level boundary.
5. [ASSUMPTION, ruled in this brief, overrule if wrong] Reconciliation stops once the workout is seven days old.
6. With no reading at all (a brand-new player, say), score at 1.00× and mark the tier "provisional".
7. The Energy card reads the server's live policy, falling back to today's behaviour when the field is absent.

## How it works today (read from the code)

### The server's two scoring paths

A Hevy workout is scored by `SQLiteWorkoutScoreStore.commitScore` in one GRDB write transaction (`Sources/IronroadPersistence/SQLiteStores.swift:643-943`). Inside it, `writeRecoveryEnergyWorkoutDebit` inserts the workout's **Energy debit** (the cost it takes off the phone's Energy, `8 + minutes/5` clamped to 8–35, `Sources/IronroadCore/RecoveryEnergy.swift:391-419`) and a `recovery_energy_xp_outcome` row in status `pending` with a random `challenge` string and a deadline (`Sources/IronroadPersistence/SQLiteRecoveryEnergyWorkoutDebitStore.swift:167-213`). The policy is saved on that row (`finalization_policy`, migration `v33-workout-xp-policy`, `Sources/IronroadPersistence/Database.swift:1543-1548`).

- **`immediateNeutral`** (production today): the deadline is the commit time (`SQLiteStores.swift:702-705`) and, still inside the transaction, `finalizeNeutralUnavailable` turns the row into `neutralUnavailable` at 1/1 (`SQLiteStores.swift:804-808` before the causal-suffix replay, and `:925-941` for the receipt). The workout's result, level-ups and loot exist when the webhook returns.
- **`energyEvidence`** (the code default, `Sources/IronroadCore/RecoveryEnergyXP.swift:504-509`, and what the dev server runs because `fly.dev.toml` does not set the variable): the deadline is commit time plus `ENERGY_XP_GRACE_PERIOD_SECONDS`, default 86,400 (`Sources/IronroadServer/ServerConfiguration.swift:72`, `:716-727`). The row stays `pending`. While pending, the workout's XP counts as zero towards levels (`recoveryEnergyXPProgressionProjectionSQL`, `Sources/IronroadPersistence/SQLiteRecoveryEnergyXPStore.swift:637-642`), its loot box cannot be opened (`Sources/IronroadServer/WebhookRouter.swift:731-734`), and no result or level-up exists. It ends one of two ways: the phone sends a **pre-workout attestation** (its derived balance just before the workout began) through `PUT /energy/workouts/:workoutID/xp-finalisation` (`WebhookRouter.swift:1406-1481`, handled by `SQLiteRecoveryEnergyXPStore.apply`, `SQLiteRecoveryEnergyXPStore.swift:139-331`), or the timeout sweep (`Sources/IronroadServer/RecoveryEnergyXPTimeoutService.swift`, every five minutes, `Sources/IronroadServer/Stores.swift:277-305`) finalises it neutral at the deadline (`SQLiteRecoveryEnergyXPStore.swift:333-409`).

XP is stored **before** Energy. `xp_event` and `muscle_memory_event` rows hold pre-Energy amounts; every read multiplies by the multiplier on the outcome row through three shared SQL fragments (`SQLiteRecoveryEnergyXPStore.swift:618-642`). The v5 migration comment says this was deliberate: the outcome row "records the one finalized projection multiplier instead of manufacturing negative correction events for tired workouts" (`Database.swift:247-249`). When a workout's Energy becomes final, `replayAfterEnergyFinalization` re-runs scoring for every later workout (the **causal suffix**), because later workouts' muscle-memory bonus and progression depend on the totals before them (`Sources/IronroadPersistence/SQLiteProjectionStore.swift:125-147`, `:149-269`). The replay reads each workout's multiplier through `terminalEnergy` (`SQLiteProjectionStore.swift:454-462`).

Fifteen read sites use the outcome multiplier; they are listed in the "Which reads follow which multiplier" table below.

### What the iPhone works out and sends

The iPhone owns the Energy ledger. `RecoveryEnergyStore.performRefresh` (`Apps/iOS/RecoveryEnergyStore.swift:182-222`) materialises **passive recovery** (one point per complete three hours since the ledger's `activationAt`, `RecoveryEnergy.swift:459-494`, applied at `RecoveryEnergyStore.swift:336-360`), drains the server's debit feed `GET /energy/workout-debits` into its ledger (`:362-403`; route at `WebhookRouter.swift:1296-1357`), reads Apple Health sleep if sleep recovery is on (`:405-526`), and only when all of those succeeded calls `finalizePendingWorkoutXP` (`:530-756`). That reads `GET /energy/xp-challenges` (`WebhookRouter.swift:1359-1404`; store `SQLiteRecoveryEnergyXPStore.swift:79-137`, which lists only `pending` rows) and, for each challenge, `makeXPAttestation` replays the ledger strictly before the workout's start (`:849-910`, using `RecoveryEnergyLedger.replayImmediatelyBeforeWorkout`, `RecoveryEnergyXP.swift:611-633`). It refuses to attest when sleep recovery is on and no sleep night ended within 20 hours before the start (`Apps/Shared/Orchestration/RecoveryEnergyRefreshOrchestration.swift:12`, `:180-233`) or passive recovery is not materialised through the start (`:235-260`). The attestation needs the separate app-write key (`RecoveryEnergyRefreshOrchestration.swift:99-123`); without it the claim is left for the server's deadline.

What the phone sends is only the attestation body (`RecoveryEnergyXPAttestationPayload`, `RecoveryEnergyXP.swift:330-498`): balance, rule versions, its ledger identity (`storeInstanceID`, `ledgerRevision`), the debit cursor it drained (`workoutCursor`) and `computedAt`. Raw sleep never leaves the phone (product invariant 10, `docs/product/2026-09-02-energy-and-sleep-recovery.md`). **The server does not receive sleep restoration in any form.** The first version of this brief said it did ("it ... receives sleep restoration, `en-sleep`"); that was wrong, and it shapes the roll-forward below: the server knows workout costs and can compute passive recovery, but cannot see sleep.

Refresh runs at launch and on each return to the front (master `Apps/iOS/PhoneRootScreen.swift:648`, `:684`), on pull-to-refresh in Energy detail, and when HealthKit's observer wakes the app for a new sleep sample (`RecoveryEnergyStore.swift:912-918`). The 15-second workout poll (`Apps/iOS/PhoneWorkoutRefreshCoordinator.swift:84-140`) reads skills, history and `GET /sync` but never Energy.

### The ledger and its existing corrections

The ledger is append-only by convention, with two kinds of exception that matter here. Decay and muscle memory are their own append-only tables beside `xp_event` (`Database.swift:1037-1070`, `:1093-1124`). A Hevy edit, delete, weigh-in or rescore re-runs the causal suffix and, when a level changes, records a `correction_event` that the inbox shows as "Stats updated" (`Sources/IronroadCore/CorrectionOutcome.swift:3-8`, `:180-194`; `Sources/IronroadPersistence/SQLiteCorrectionStore.swift:17-64`; table `Sources/IronroadPersistence/CorrectionOutcomeMigration.swift:9-37`). Its `cause` column is a closed `CHECK` list and the iPhone decodes the inbox strictly (`Apps/Shared/WorkoutOutcomeClient.swift:71-110`), so a new cause value would break the inbox on any app build that predates it. The skill XP history is more forgiving: `SkillLedgerEntryPayload.kind` is a deliberately free string, and a decay night already appears as a row with negative `xp` (`Sources/IronroadCore/SkillLedgerPayload.swift:34-72`; phone labels at master `Apps/iOS/PhoneSkillDetailScreen.swift:833-870`).

### Level-ups, drops and the Watch

The congratulations receipt and its level-up notification are frozen when the outcome is finalised (`SQLiteWorkoutOutcomeFinalizer.finalizeWorkoutOutcome`), using the Energy status, tier and rational only (`Sources/IronroadCore/WorkoutOutcome.swift:8-33`); the notification text names no tier. Loot is priced on pre-Energy base XP and only waits for the outcome to stop being `pending` (`SQLiteProjectionStore.swift:238-256`; `SQLiteSessionDropStore.swift:54`), so Energy never changes loot. An activity founded by a Hevy workout settles its loot only once that workout's outcome is terminal (`SQLiteActivitySettlement.swift:73`).

The Watch holds a privacy-bounded copy of the phone's Energy (balance, band, at most twenty history rows, sleep state; `Sources/IronroadCore/RecoveryEnergyDeviceSnapshot.swift:22-60`), shown on `Apps/watchOS/WatchEnergyDetailScreen.swift`. It never holds the app-write key, shows no XP forecast, and needs no change in this card.

## What to build

The design is Ollie's from 5 October 2026: score immediately from a cached Energy reading, and reconcile in the background. The numbered steps of the first brief are kept and expanded below.

1. **Keep a cached Energy reading on the server.** The iPhone uploads a snapshot at the end of every Energy refresh. The server keeps a short timeline per player. (Sections "Energy snapshots" and "The upload contract".)
2. **Score straight away.** Under `energyEvidence`, the score transaction rolls the newest snapshot from before the workout's start forward to that start and scores at that tier, or provisionally at 1.00× with no snapshot. (Sections "Rolling a snapshot forward" and "The scoring change".)
3. **Reconcile in the background.** The phone's existing pre-workout attestation becomes the authoritative check; a server sweep re-estimates when its own inputs change. A different tier appends an Energy check, capped at the level boundary. (Section "Reconciliation: Energy checks".)
4. **No deadline.** New rows never wait; the timeout sweep is kept only for rows already pending (section "Workouts already pending under the old policy").
5. **The Energy card follows the server's live policy.** (Section "The live-policy field".)
6. **Rehearse what ships.** `scripts/snapshot_rehearsal.py` forces `immediateNeutral` for its rehearsal container (master `scripts/snapshot_rehearsal.py:1837`). It will read the policy from `fly.toml` instead, so the rehearsal always runs what is about to ship.
7. **Deploy deliberately.** In small releases, with the switch last (section "Release and deploy sequence"). Each server deploy is `python3 scripts/snapshot_rehearsal.py all --preapprove-rehearsal`, then the `fly deploy -a ironroad --image … --only-machines …` it prints, run from the repo root. The controller is authorised to run it after all measured release gates pass.
8. **Release log.** Add "Your Energy now raises or lowers the XP each workout earns, straight away." (73 characters) to the entry dated on the deploy day of the switch.

### Energy snapshots: the data model

A **snapshot** is one statement from the phone: "at instant `asOf`, my Energy was `balance`, counting every workout debit up to sequence `workoutCursor` and every passive point up to `asOf`." It carries no sleep fact.

New table, migration `v69-energy-snapshots` (the next free identifier after master's `v68-operator-item-grant`, `Database.swift:2399`; recheck at the branch cut):

```sql
CREATE TABLE recovery_energy_snapshot (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    snapshot_id TEXT NOT NULL CHECK (length(snapshot_id) = 36 AND snapshot_id = lower(snapshot_id)),
    schema_version INTEGER NOT NULL CHECK (schema_version = 1),
    store_instance_id TEXT NOT NULL CHECK (length(CAST(store_instance_id AS BLOB)) BETWEEN 1 AND 256),
    ledger_revision INTEGER NOT NULL CHECK (ledger_revision >= 0),
    energy_rules_version INTEGER NOT NULL CHECK (energy_rules_version > 0),
    balance INTEGER NOT NULL CHECK (balance BETWEEN 0 AND 100),
    as_of DOUBLE NOT NULL,
    workout_cursor INTEGER NOT NULL CHECK (workout_cursor >= 0),
    passive_anchor DOUBLE NOT NULL,
    received_at DOUBLE NOT NULL,
    body_sha256 TEXT NOT NULL CHECK (length(body_sha256) = 64),
    UNIQUE (user_id, snapshot_id),
    CHECK (passive_anchor <= as_of)
);
CREATE INDEX idx_recovery_energy_snapshot_user_as_of
    ON recovery_energy_snapshot (user_id, as_of DESC, id DESC);
```

The `CHECK`s live inside `CREATE TABLE`, which production's Jammy SQLite accepts; the forbidden construct is `ALTER TABLE … ADD COLUMN … CHECK` (`Database.swift:455-468`, enforced by `MigrationPortabilityTests`).

Migration `v70-energy-cached-scoring` adds plain columns to `recovery_energy_xp_outcome`, each its own `ADD COLUMN` with no `CHECK`, validated in Swift as v7 and v33 already do:

| Column | Meaning |
|---|---|
| `evidence_source TEXT` | `NULL` for every existing row (legacy: phone attestation or timeout). New rows under `energyEvidence`: `cachedSnapshot` or `none` (provisional). |
| `energy_snapshot_row INTEGER` | `recovery_energy_snapshot.id` the estimate used; `NULL` when provisional. |
| `estimate_debit_high_water INTEGER` | The largest debit `sequence` for the player when the estimate was made, so the sweep can tell whether a late debit arrived. |
| `check_closes_at DOUBLE` | Workout start + 7 × 86,400 s. `NULL` when the workout has no start time (such a workout is never checked). |
| `check_confirmed_at DOUBLE` | Set when the phone's attestation has been applied as the authoritative check. |
| `scored_status`, `scored_tier`, `scored_balance`, `scored_multiplier_numerator`, `scored_multiplier_denominator` | The coherent original Energy shape, captured once at initial cached/provisional score. `scored_status` selects the whole shape; original NULL tier/balance stay NULL. Existing legacy rows remain NULL. Frozen XP amounts and set/activity attribution live in the history sidecar, not these multiplier columns. |

The existing columns (`status`, `pre_workout_balance`, `tier`, `multiplier_*`, evidence fields) keep their meaning: the one multiplier that progression uses. That keeps every progression read site and every older server image consistent without change. An Energy check updates only the current shape; the initial `scored_*` shape and history origins remain unchanged. The same v70 migration creates `energy_history_source`, `energy_history_origin_amount` and `energy_history_adjustment`, with replay, direct-award and both decay-path coverage as specified in the binding amendment.

Migration `v71-energy-checks` adds the append-only check log:

```sql
CREATE TABLE recovery_energy_check (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    workout_id TEXT NOT NULL,
    operation_key TEXT NOT NULL,
    evidence_sha256 TEXT NOT NULL CHECK (length(evidence_sha256) = 64),
    final_totals_json TEXT NOT NULL,
    source TEXT NOT NULL CHECK (source IN ('phoneAttestation', 'serverReestimate')),
    changed INTEGER NOT NULL CHECK (changed IN (0, 1)),
    from_status TEXT NOT NULL CHECK (from_status IN ('applied', 'neutralUnavailable')),
    from_tier TEXT CHECK (from_tier IN ('freshLegs', 'normal', 'lowEnergy', 'exhausted')),
    from_balance INTEGER CHECK (from_balance BETWEEN 0 AND 100),
    from_multiplier_numerator INTEGER NOT NULL CHECK (from_multiplier_numerator >= 0),
    from_multiplier_denominator INTEGER NOT NULL CHECK (from_multiplier_denominator > 0),
    to_tier TEXT NOT NULL CHECK (to_tier IN ('freshLegs', 'normal', 'lowEnergy', 'exhausted')),
    to_balance INTEGER NOT NULL CHECK (to_balance BETWEEN 0 AND 100),
    to_multiplier_numerator INTEGER NOT NULL CHECK (to_multiplier_numerator >= 0),
    to_multiplier_denominator INTEGER NOT NULL CHECK (to_multiplier_denominator > 0),
    snapshot_row INTEGER,
    challenge TEXT,
    store_instance_id TEXT,
    ledger_revision INTEGER,
    workout_cursor INTEGER,
    computed_at DOUBLE,
    projection_run_id INTEGER,
    floor_award_id TEXT,
    checked_at DOUBLE NOT NULL,
    UNIQUE (user_id, operation_key),
    UNIQUE (user_id, projection_run_id),
    FOREIGN KEY (user_id, workout_id)
        REFERENCES recovery_energy_xp_outcome (user_id, workout_id)
        ON UPDATE RESTRICT ON DELETE RESTRICT,
    FOREIGN KEY (user_id, projection_run_id) REFERENCES projection_run (user_id, id),
    CHECK (source <> 'phoneAttestation' OR (challenge IS NOT NULL AND store_instance_id IS NOT NULL
        AND ledger_revision IS NOT NULL AND workout_cursor IS NOT NULL AND computed_at IS NOT NULL)),
    CHECK (source <> 'serverReestimate' OR snapshot_row IS NOT NULL)
);
CREATE INDEX idx_recovery_energy_check_workout ON recovery_energy_check (user_id, workout_id, id);
```

A row with `changed = 0` records confirmation without XP adjustments. Insert the complete check once, after the final floor calculation. The scoped floor reference also authenticates `GrantedXPEntry.isEnergyFloor`; it is never inferred from an ID prefix. See the amendment for operation association, exact evidence fingerprinting, final per-skill metadata and append-only adjustments.

**Retention.** Snapshots are a cache, not history. On every insert the server deletes, for that player, snapshots older than 14 days, except the newest one and any row named by an outcome or check row. A player who stays away for a month still has one snapshot to roll forward from. **[27 December 2026: replaced by [the Watch without the iPhone](2026-12-26-watch-first-release-design.md). The snapshot is still kept, but one taken more than 72 hours before the workout began counts as none, and the workout is scored provisionally at 1.00×. Snapshots from a phone with Sleep recovery off still count at any age, because the server adds a standard night for each morning.]**

### The upload contract

`PUT /energy/snapshots/:snapshotID`

- **Auth:** the app-write key (`appAuthenticator.verify(scope: .appWrite, …)`, the same scope as the attestation route, `WebhookRouter.swift:1407-1415`). The Watch never holds this key, so only the iPhone can upload. `503` when the server has no app-write key configured, `401` for a wrong key.
- **Body:** at most 4 KiB, JSON, dates in RFC 3339 with milliseconds through `APIJSONCoding` (`Sources/IronroadCore/APIJSONCoding.swift:7-30`; new routes use it explicitly).
- **Idempotency:** the client names the resource. A repeat `PUT` with byte-identical body (compared by `body_sha256`) answers `200` with `disposition: duplicate` and writes nothing; the same ID with a different body answers `409`. Snapshots are not queued on the phone: a failed upload is simply superseded by the next refresh's snapshot. After authentication and structural validation, resolve the scoped existing ID before relative freshness: identical original bytes return the original receipt even after an hour, with no prune/write; different bytes return 409 even when stale. Only a new ID undergoes clock-freshness validation.
- **Validation (`400`):** path ID equals body `snapshotID`; supported `schemaVersion` and `energyRulesVersion` (`RecoveryEnergyRules.supported`, `RecoveryEnergy.swift:114-119`); balance 0–100; `passiveAnchor <= asOf`; `asOf` no more than 5 minutes after the server clock and no more than 1 hour before it (for a new snapshot only; resolve an existing ID by original-body comparison before relative clock freshness); `workoutCursor` not above the player's current debit high-water (the same rule the attestation applies, `SQLiteRecoveryEnergyXPStore.swift:252-258`).

The payload, in Swift Codable terms (in `Sources/IronroadCore/RecoveryEnergySnapshot.swift`, shared by server and app):

```swift
/// One dated statement of the iPhone's Energy. Derived values only: there is
/// no field for sleep duration, stages, sources, sample IDs or HealthKit
/// anchors, and none may be added.
public struct RecoveryEnergySnapshotUploadPayload: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1
    public let schemaVersion: Int        // == 1
    public let snapshotID: String        // lowercase UUID, also the path component
    public let storeInstanceID: String   // the phone ledger's identity, 1...256 UTF-8 bytes
    public let ledgerRevision: Int64     // >= 0, the ledger document revision replayed
    public let energyRulesVersion: Int   // RecoveryEnergyRules.schemaVersion used
    public let balance: Int              // 0...100, replay of every event in the ledger
    public let asOf: Date                // the refresh clock passive recovery was materialised through
    public let workoutCursor: Int64      // highest debit sequence drained into this balance
    public let passiveAnchor: Date       // the ledger's activationAt; ticks fall at anchor + k × 3 h
    @discardableResult public func validated() throws -> Self
}

public struct RecoveryEnergySnapshotReceiptPayload: Codable, Sendable, Equatable {
    public enum Disposition: String, Codable, Sendable { case stored, duplicate }
    public let snapshotID: String
    public let disposition: Disposition
    public let receivedAt: Date
}
```

`passiveAnchor` and `asOf` are needed because passive points fall on a fixed three-hour grid from the ledger's activation (`RecoveryEnergy.swift:480-492`); with them the server reproduces the phone's ticks exactly.

**When the phone uploads.** At the end of `performRefresh`, after `publishCurrentDocument`, if passive recovery was durably materialised in that pass, a write configuration exists for the same server, and either the ledger's `(storeInstanceID, revision)` differs from the last uploaded pair or the last upload is more than an hour old. The last uploaded pair and time are a new optional field on `RecoveryEnergyLocalDocument` (`Apps/iOS/RecoveryEnergyPersistence.swift:4-35`), so older documents still decode. A `404` or `503` answer means the server predates this route or has no write key; the phone records nothing and tries again at the next refresh.

**New refresh trigger.** When the workout poll's history read shows a workout ID it has not seen before, the coordinator asks `RecoveryEnergyStore.refresh()` once for that ID. That uploads a fresh snapshot and lets the phone attest the new workout within seconds while the app is open, which is what the brief's 30-second acceptance asks for.

### Rolling a snapshot forward

Given workout W with start `S` (the debit's `started_at`), the server estimates the balance immediately before `S`:

1. **Pick the snapshot:** the player's snapshot with the largest `as_of` such that `as_of < S` (ties: largest `id`). Snapshots taken at or after `S` are never used for the estimate; a later reading cannot be wound backwards through clamping at 0 and 100. With none, the workout is provisional.
2. **Collect what the snapshot does not include:**
   - every debit for this player with `sequence > workout_cursor`, `workout_id <> W`, `occurred_at >= passive_anchor` (the phone ignores debits from before its ledger began, `RecoveryEnergyStore.swift:380`) and `occurred_at < S`. A debit's effective time is the workout's **end** (`RecoveryEnergy.swift:176-186`). A debit whose end is before `as_of` but which the snapshot did not include (it was scored after the snapshot) is placed at `as_of`.
   - every passive tick at `passive_anchor + k × 3 h` with `as_of < tick < S`, worth +1 each.
3. **Replay** those events in time order (ties by event ID, as `RecoveryEnergyLedger.sorted` does, `RecoveryEnergy.swift:660-669`) from a starting balance of the snapshot's `balance`, clamping to 0–100 at every step. This needs one small addition to `IronroadCore`: `RecoveryEnergyLedger.replay(_:rules:startingBalance:)`, defaulting to `rules.initialBalance` so every existing caller is unchanged.
4. **Tier** from the result with `RecoveryEnergyXPCalculator.tier` (`RecoveryEnergyXP.swift:586-608`).

The only thing missing is sleep, and sleep only ever adds Energy. Because each replay step (add, then clamp) never lowers a later balance when an earlier one is higher, leaving sleep out can only make the estimate lower than the truth, never higher. The estimate is therefore a **lower bound** on the phone's own answer, as long as the snapshot itself was right and every debit was already known. It is too high only when the phone later revises a night downwards (HealthKit corrections), the phone's ledger restarts, or a workout's debit reaches the server after a later workout was scored. [ASSUMPTION: the lower-bound property is argued here, not proven; Task 4 pins it with a property test over random ledgers.]

This also closes the dodge in finding I-1: staying out of the app means no new sleep is counted, which makes the estimate lower, not higher. **[27 December 2026: true only for the first 72 hours. The same rule cut honest players to 0.25× when their iPhone stayed at home, so after that the workout is paid 1.00×. A tired player who stays out of the app for three days is paid 1.00× too, and keeps it unless the iPhone checks in within seven days of the workout.]**

**Worked examples.** Passive ticks fall at 00:10, 03:10, 06:10, 09:10 … (anchor 20 September 06:10, three-hourly). Times are London local.

| # | Snapshot | Debits after the cursor | Workout W starts | Roll-forward | Scored | Phone's later reading | Energy check |
|---|---|---|---|---|---|---|---|
| 1 | 41 at 21:40 | none | 07:30 | +1 (00:10) +1 (03:10) +1 (06:10) = **44** | Normal 1.00× | 44 + sleep +22 at 06:55 = 66, Normal | Confirmation, no change |
| 2 | 88 at 22:15 | none | 07:00 | 00:10, 03:10, 06:10 → **91** | Normal 1.00× | 91 + sleep +24 at 06:40 = 100 (clamped), Fresh legs | +10%: bench fixture 452.33 base → **+45.23 XP** |
| 3 | 18 at 21:00 | none | 06:30 | 21:10, 00:10, 03:10, 06:10 → **22** | Low Energy 0.75× | 22 + sleep +26 = 48, Normal | +25%: **+113.08 XP** |
| 4 | 62 at 12:00, cursor 120 | A, sequence 121, 17:00–18:10 (70 min, cost 8 + 14 = 22), effective 18:10 | 19:30 | 12:10 +1 = 63, 15:10 +1 = 64, 18:10 tick +1 = 65 (`passive:…` sorts before `workout:…`), A −22 = **43** | Normal 1.00× | same 43 if no sleep fell in between | Confirmation |
| 5 | none ever | — | any | — | Provisional 1.00× | 7 | Exhausted 0.25×, see the floor example |

### The scoring change

Under `energyEvidence`, `commitScore` (`SQLiteStores.swift:643-943`) changes in three places and nowhere else:

1. **No deadline.** `deadlineAt` becomes the commit time for both policies (`:702-705`); `check_closes_at` is set to start + 7 days.
2. **Finalise from the cache inside the transaction**, at the two points where `immediateNeutral` finalises today (`:804-808` before the causal-suffix replay, so the replay sees a terminal multiplier, and `:925-941` for the frozen receipt). A new `finalizeFromCachedEnergy(workoutID:startedAt:finalizedAt:for:in:)` beside `finalizeNeutralUnavailable` (`SQLiteRecoveryEnergyXPStore.swift:486-529`):
   - with a start time and a snapshot: run the roll-forward in the same transaction; set `status = 'applied'`, `pre_workout_balance`, `tier`, `multiplier_*`, and the evidence fields from the snapshot (`store_instance_id`, `ledger_revision`, `workout_cursor`, `computed_at = as_of`, `energy_rules_version`, `evidence_status = 'complete'`), plus `evidence_source = 'cachedSnapshot'`, `energy_snapshot_row`, `estimate_debit_high_water`. These satisfy the existing `applied` row `CHECK` (`Database.swift:380-390`) without change.
   - otherwise: the existing neutral transition, plus `evidence_source = 'none'`. This is the **provisional** tier.
3. **Shadow estimate under `immediateNeutral`.** The transaction computes the same estimate but does not apply it, and logs it (see Observability). This lets the release before the switch show how often a usable snapshot existed, with no effect on XP.

`WorkoutXPFinalizationPolicy` keeps its two raw values. `energyEvidence` changes meaning on the server (score now from the cache, check later) but not on the wire, so app builds already in players' hands decode every payload as before. A new raw value would make older builds fail to decode workout history, because the enum is decoded strictly (`RecoveryEnergyXP.swift:504-509`, `:511-541`).

The outcome payload gains two optional fields, ignored by older builds: `evidenceSource: String?` (`cachedSnapshot`, `none`, or absent for legacy) and `energyChecks: [RecoveryEnergyCheckPayload]?`. Receipt and history wording (in `RecoveryEnergyPresentation.swift`, master `:95-148`):

| State | Headline | Explanation |
|---|---|---|
| Cached, applied | unchanged, e.g. "LOW ENERGY · 0.75× XP" | "Started at about 22/100 Energy · 452 → 339 XP. Checked next time you open Ironroad." |
| Provisional | "FULL XP FOR NOW" | "No Energy reading yet, so this workout earned full XP. Ironroad checks it next time you open the app." |
| After a phone confirmation | as scored | "Started at 44/100 Energy · checked." |

### Reconciliation: Energy checks

**Which workouts are open.** A workout is open for checks while all of these hold: saved policy `energyEvidence`; `evidence_source` is `cachedSnapshot` or `none`; `check_confirmed_at` is null; now is before `check_closes_at`; `ENERGY_CHECKS_ENABLED` is not `false`. Rows scored under `immediateNeutral`, and legacy rows, are never open.

**Trigger 1: the phone's attestation (authoritative).** `pendingChallenges` (`SQLiteRecoveryEnergyXPStore.swift:79-137`) lists open workouts as well as the legacy `pending` rows, with `deadlineAt = check_closes_at` and the challenge string issued at scoring. The phone's existing loop attests them unchanged (`RecoveryEnergyStore.swift:530-756`), including builds already installed. `apply` gains a branch for open rows; everything else in `apply` stays:

- version and cursor checks as today (`stale` → `412`, ahead → `400`);
- `recoveryUnavailable` evidence: answer the current outcome, keep the row open;
- complete evidence with the same tier as applied: append a `changed = 0` check, set `check_confirmed_at`;
- a different tier: run the check algorithm below with `source = 'phoneAttestation'`, then set `check_confirmed_at`;
- an exact repeat of the attestation that confirmed the row (fingerprint stored on the check row): `duplicate`; any other attestation for a confirmed or closed row: `duplicate` with the current outcome, which the phone treats as terminal and removes from its queue (`RecoveryEnergyStore.swift:809-813`).

**Trigger 2: the server re-estimate sweep.** A new `RecoveryEnergyCheckService`, built like `RecoveryEnergyXPTimeoutService` (first pass at process start, then every `ENERGY_CHECK_INTERVAL_SECONDS`, default 300; `0` disables it; batches of 100; one write transaction per workout). For each open, unconfirmed workout, it re-estimates only when an input changed: a different snapshot is now the newest strictly before the start, or a debit with `sequence > estimate_debit_high_water` ended before the start. If the re-estimated tier differs, it runs the check algorithm with `source = 'serverReestimate'`; either way it records the new inputs. Phone confirmation ends re-estimates for that workout.

**Trigger 3: the phone refreshes.** No new background mechanism. The phone attests at launch, on return to the front, on pull-to-refresh, on a HealthKit sleep wake (unproven on a physical iPhone, roadmap node `en-sleep`), and after the new workout-poll trigger. "Background" in Ollie's words means the player never waits; it does not mean an iOS background task.

**The check algorithm, with the level floor.** The binding amendment defines the complete transaction and failure rules; this is its outline:

```text
applyEnergyCheck(W, newBalance, evidence, source, now):
    recheck account, cached marker, policy, openness, confirmation and evidence
    if same tier: insert complete confirmation evidence; return
    shown = readTotals()
    before = readEnergyHistoryContributions() and pre-mutation display snapshots
    operation = allocateUUID()
    update current Energy shape only
    run = performReplay(reason: energyFinalized, owner: energyCheck(operation))
    credit = threshold(shown.level) - replayed RAW total for each lowered skill
    write one scoped floor grant at genuine now, with floor-only tie rank
        retry bounded savepoint candidates at summed-total precision if needed
    after = readEnergyHistoryContributions()
    preserve initial origins; capture previously unprotected affected sources from before
    insert complete immutable check and per-source/component after-minus-before deltas
    assert every final level >= shown level and complete history equals current totals
```


Notes on the algorithm:

- "A level already shown" means the level the player sees at the moment of the check, read in the same transaction. The floor covers the check's own effect and its knock-on effect on later workouts.
- The floor is a **granted** XP award (`kind = 'granted'`, the same kind lamps use). Granted awards already flow into totals and the projection stream (`SQLiteProjectionStore.swift:340-351`). A narrow persisted-ownership flag orders floor grants after other entries at the same genuine timestamp; all legacy ordering stays unchanged. Hide the separate floor row and account for it once in its check. Granted XP pays no muscle-memory bonus (`SQLiteStores.swift:1152-1155`), which is right for a credit.
- The replay reuses the `energy_finalized` projection reason. Adding a new reason would mean rebuilding `projection_run`, whose `CHECK` list has broken production's SQLite before (`Database.swift:2228-2259`). The check row names the run instead.
- No `correction_event` is written: `energy_finalized` is not a correction cause (`SQLiteProjectionStore.swift:159`), and a new cause would break the inbox on older builds. An upward check that crosses a level shows as the new level and an XP-history line, without a notice. See open question 4.
- If a later check on the same workout moves it back up, the earlier floor credit is not taken back. Repeated checks and causal suffix changes can accumulate credits beyond one workout's tier swing; measure them without asserting that bound.

**Worked example: the level floor.** The pinned bench fixture (`SQLiteWorkoutOutcomeFinalizerTests`): Chest 340.10 base XP, Triceps 112.23. Before the workout Chest has 1,000 XP (level 9; level 10 starts at 1,154) and Triceps 300 (level 4; level 5 starts at 388). No muscle-memory bonus applies.

| | Chest | Triceps |
|---|---|---|
| Scored provisionally at 1.00× | 1,340.10, level 10 ("Chest 9 → 10" shown) | 412.23, level 5 ("Triceps 4 → 5" shown) |
| Phone later attests 7 → Exhausted 0.25× | would be 1,085.02, level 9 | would be 328.06, level 4 |
| Asked-for change | −255.07 | −84.17 |
| Floor credit (granted) | +68.98 | +59.94 |
| Applied change | **−186.10**, ends at 1,154.00, level 10 | **−24.23**, ends at 388.00, level 5 |

**What the player sees.** The original result screen, notice and Adventure Log entry stay as first shown. Underneath the workout's XP in the Adventure Log detail, and in each skill's XP history, a new line:

- "Energy check · started at 48, not about 22 · +113 XP" (upward);
- "Energy check · started at 7, not about 44 · −186 XP · level kept" (capped).

Numeric prior cached balances are estimates in either direction, with or without a floor. A server re-estimate also says "started at about 7"; only phone evidence uses "started at 7". `fromProvisional` retains its status meaning (an original neutral-unavailable score), not numeric uncertainty. Historical original receipts use an original-estimate label and past-tense explanation, without promising another phone check or treating server-check history as confirmation.

In skill history, one `energy_check` row per skill/check aggregates stored immutable adjustments across every affected source, including later workout XP, muscle memory, activity credit, decay, zero-clamp effects and floor credit. Later ordinary mutations append their own adjustments; they never reprice a previous check. The floor's granted row is folded into that line rather than shown separately. An app build that predates this shows the row as "ENERGY CHECK" with a plus sign even when negative (master `PhoneSkillDetailScreen.swift:846-860`); cosmetic, and fixed by updating.

**Which reads use current progression or immutable history.**

| Read site | Follows | Why |
|---|---|---|
| `readTotals` (`SQLiteStores.swift:1053-1150`), skill decay (`SQLiteSkillDecayStore.swift:122`), decay digest (`SQLiteDecayDigestStore.swift:145-153`), `terminalEnergy` for replay (`SQLiteProjectionStore.swift:454`), activity awards (`SQLiteActivityAwards.swift:179`), Kinetics (`SQLiteKineticsStore.swift:69`) | current multiplier, unchanged code | Levels, decay and replays must agree with each other. |
| Workout history list, detail and set XP (`SQLiteWorkoutHistoryStore.swift:575`, `:627`, `:705`), skill history workout rows (`SQLiteSkillLedgerStore.swift:311`, `:357`), activity receipts (`SQLiteActivityReceipts.swift:41`), Journey Move Points (`SQLiteJourneyStore.swift:444`) | frozen original amounts/attribution and awarded Move Points for protected sources, plus stored signed adjustments; unchanged current reads for unprotected legacy sources | Checks preserve original amounts and awarded Move Points. Existing source-deletion eligibility remains unchanged. The amendment defines capture, bonus rows, operation ownership and pagination. |
| Drop, pet, equipment and settlement gates | status only, unchanged | They only ask "pending or not". |

### The live-policy field

`GET /sync` (`WebhookRouter.swift:217-236`), which the 15-second poll already reads (`PhoneWorkoutRefreshCoordinator.swift:119`), gains one optional field on `WorkoutSyncPayload` (`Sources/IronroadCore/WorkoutSync.swift:5-63`): `workoutXPFinalizationPolicy: String?`, the server's configured policy, set by the route for every answer, including the not-configured one. It is a plain string so a future policy value cannot break decoding on older builds; the app parses it with `WorkoutXPFinalizationPolicy(rawValue:)` and treats an unknown value as absent. No schema-version bump.

The card (master `Apps/iOS/PhoneEnergyCard.swift:6`, `:46`) and Energy detail (master `Apps/iOS/PhoneEnergyDetailScreen.swift:78`, `:164`) take their policy from one function: the live field from the sync view model's latest or cached payload (`Apps/iOS/PhoneWorkoutSyncStatusViewModel.swift:23`, `:84`, `:119`), else `EnergyExplainer.newestSavedPolicy` as today. Under `energyEvidence` with no write key on the phone (no snapshots, no checks), the card says "FULL XP FOR NOW · connect fully to use Energy" instead of a tier it cannot honour.

### Workouts already pending under the old policy

- **Production:** every workout since 9 September was scored under `immediateNeutral` and is terminal, so there should be none pending. [ASSUMPTION: confirm before the switch with `/health/report`'s `overdueEnergy` signal and a read-only count in the rehearsal, `SELECT COUNT(*) FROM recovery_energy_xp_outcome WHERE status = 'pending'`.] Workouts scored under `immediateNeutral` are never reconciled.
- **Any row still `pending`** (the dev server, or production if the count is not zero) keeps exactly its old path: its challenge, deadline and saved policy, the phone's first attestation, and the timeout sweep at the deadline. Nothing converts it at boot, as W1 ruled (`docs/superpowers/plans/2026-09-08-immediate-workout-outcomes.md`, contract item 6). `evidence_source` stays `NULL`, so it never enters the check window.
- The timeout service stays. A follow-up can remove it after `overdueEnergy` and the pending count have read zero for seven days after the switch.

### Rollback

Three levers, smallest first. None needs a database restore.

1. **New workouts back to 1.00×:** set `WORKOUT_XP_FINALIZATION_POLICY = "immediateNeutral"` in `fly.toml` and deploy. New workouts score neutral at once. The card follows within one poll because it reads the live field, so the reverse of finding I-3 does not happen. Workouts scored from the cache keep their tier.
2. **Stop corrections:** set `ENERGY_CHECKS_ENABLED = "false"` and deploy. The sweep stops; open workouts drop out of the challenge list and any attestation for them is answered with the current outcome. Checks already applied stay; they are never reversed.
3. **Image rollback:** all three migrations are additive. An image from before slice 2 ignores the snapshot table. An image from before slice 4 reads the current multiplier (so levels stay consistent) but shows no check lines, and a floor credit appears as a plain granted row. An image from before slice 3 would treat `energyEvidence` as the old waiting path, so roll the image back only together with lever 1. The existing forward-only boundaries in the runbook (`docs/operations/production-runbook.md:887-912`) are unchanged.

### Observability

Logs (Swift `Logger`, no balances beyond tiers, never `storeInstanceID`):

| Event | Level | Fields |
|---|---|---|
| Snapshot stored / duplicate | info | disposition, age of `asOf` in seconds, cursor gap to high-water |
| Snapshot rejected | warning | fixed reason (clock skew, cursor ahead, version, size) |
| Workout scored from cached Energy | info | tier, snapshot age in minutes, ticks and debits rolled |
| Workout scored provisionally | warning | reason: no snapshot, no start time; since 27 December 2026 also reading too old, with its age |
| Shadow estimate (under `immediateNeutral`) | info | would-be tier or "none", snapshot age |
| Energy check applied | info | source, from → to tier, skills floored, total floor credit |
| Energy check sweep failed | error | error type |

Add "Could not run Energy checks" to the runbook's immediate log alerts (`production-runbook.md:1060-1062`). Add two signals to `GET /health/report` (`Sources/IronroadServer/Monitoring.swift:8-18`), which the external monitor already polls every five minutes:

- `energySnapshotStale`: warn when a workout was scored in the last 72 hours and the newest snapshot is older than 72 hours; critical at 7 days. [ASSUMPTION: thresholds.] **[27 December 2026: critical at 14 days. A critical report sends an email, and a week away from the iPhone is not a fault.]**
- `energyProvisionalScores`: workouts scored provisionally in the last 7 days; warn at 1, critical at 5. **[27 December 2026: five are critical only with no snapshot at all, or none in 14 days.]**

### Test plan

Tests are written first in each task (see the plan). The ones that guard the design:

- **Core:** `replay(startingBalance:)` equals the full replay when the start is the initial balance; roll-forward reproduces worked examples 1–4 exactly; boundary tiers at 100, 99, 30, 29, 10, 9, 0; tick placement strictly between `asOf` and the start; debits before the anchor ignored; the target workout excluded; a property test that the estimate never exceeds the phone's `replayImmediatelyBeforeWorkout` for random ledgers that add sleep events; the payload has no field that could carry sleep facts (a key-list pin).
- **Persistence:** `v69`–`v71` from a populated v68 database, including pending, applied, neutral and `immediateNeutral` rows, with nothing rewritten; snapshot idempotency, conflict, validation, retention; scoring from cache inside the transaction with every existing initial-score failpoint rolling everything back (the W1 suite, `SQLiteImmediateWorkoutOutcomeTests`); provisional scoring; the shadow estimate writes nothing; every check transition (confirm, up, down, capped, closed, disabled, duplicate, conflict, stale, wrong user); the floor example above to the cent; ledger rows summing to totals after a capped check; legacy pending rows finishing on the old path; user scoping on every new query.
- **Server:** route auth (read key refused, write key accepted), `400`, `409`, `413`, `503`; `/sync` carries the policy in both configurations; sweep cadence, batching and the disable switch with injected clocks, as `RecoveryEnergyXPTimeoutServiceTests` does; monitoring thresholds.
- **iPhone:** upload decision (changed revision, hour elapsed, no write key, 404); the body built from a document has exactly the nine fields; the poll trigger fires once per new workout; card and explainer for live field present-on, present-off, absent, unknown value, and no write key; history and skill lines for up, down, capped and confirmation.
- **QA rig and rehearsal:** with the app open on the simulator against the QA server under `energyEvidence`, a workout sent with `ironroad-qa send` shows its tier in the receipt within 30 seconds, and the phone's confirmation appears in the next poll; the rehearsal boots under the policy in `fly.toml`.
- **Production canary after the switch:** the first real workout's receipt shows a tier, `fly logs` shows "scored from cached Energy", and the card agrees.

### Release and deploy sequence

Each slice is its own pull request off master, merged and released on its own (`make update` for TestFlight; the rehearsal and `fly deploy` for the server, performed by the authorised controller). Production stays on `immediateNeutral` until slice 5, so slices 1–4 change nothing a player can feel in production; the dev server runs `energyEvidence` and exercises each slice end to end.

| Slice | Server | iPhone | Effect in production | Gate to the next slice |
|---|---|---|---|---|
| 0 | — | — | Switch commit removed from this branch; spec and plan merged | — |
| 1. Live policy | `/sync` field | card and explainer read it | none visible (card already says full XP) | card shows the live policy on dev |
| 2. Snapshots | `v69`, route, retention | uploads on refresh; poll trigger | snapshots start arriving | server deployed before the app build; snapshots arriving from Ollie's phone |
| 3. Cached scoring | `v70`, `energyEvidence` scores now, shadow log; rehearsal reads `fly.toml` | receipt wording for estimated and provisional | shadow log lines only | five real workouts in shadow, a snapshot under 24 h old for at least four [ASSUMPTION: threshold] |
| 4. Energy checks | `v71`, check path, floor, sweep, kill switch, monitoring | XP-history and Adventure Log check lines | none (no open rows under `immediateNeutral`) | full check cycle proven on dev, including a capped check |
| 5. Switch on | `fly.toml` policy, runbook, release-log line | — | multiplier live | first real receipt shows a tier |

Slice 2's server must be deployed before its app build reaches a phone, though the phone tolerates either order. Slice 5's iPhone build is the slice 4 build: it must be on Ollie's phone at least a day before the switch, so a snapshot timeline exists.

### Open risks

1. **Unseen sleep makes morning estimates low.** A workout before the app is opened that morning is estimated without last night's sleep. Example 3: scored Low Energy 0.75×, corrected upward later. Usually fixed within the hour if the HealthKit sleep wake works on a physical iPhone, which is unproven (`en-sleep`). See open question 1.
2. **Downward checks** happen only after a HealthKit revision, a ledger restart ("Energy restarted at 100", `RecoveryEnergyStore.swift:245-249`), or a late debit. All capped by the floor.
3. **Late or out-of-order webhooks** leave a later workout over-estimated until the next sweep (at most five minutes).
4. **Write load.** Each changed check replays the causal suffix in the single SQLite writer. One player and at most a handful of checks a day; the sweep is batched and one transaction per workout.
5. **Older app builds** attest checks correctly (same protocol) but show negative check lines with a plus sign.
6. **Phone clock skew** beyond the validation window drops snapshots; the `energySnapshotStale` signal shows it.
7. **Two iPhones on one account** would upload two ledgers; the newest snapshot before the start wins. Not supported, not prevented.
8. **No app-write key on the phone** means no snapshots and no checks, so every workout is provisional. The card says so.
9. **Privacy.** A timeline of balances lets the server infer roughly how much each night restored, which the 2 September design avoided ("the server ... never receives sleep duration"). See open question 3.
10. **Retained floor credits** can accumulate across repeated checks and causal suffix changes; there is no proven one-workout tier-swing bound.
11. **The product doc's neutral rules are superseded** for this path: "after the grace window the server finalises that workout at the neutral 1.00x fallback" and "a late claim cannot reduce an already finalised neutral award" (`docs/product/2026-09-02-energy-and-sleep-recovery.md`, Missing sleep data and Offline sections). The plan amends them in slice 4, subject to open question 2.

## Out of scope

The Energy screens' wording beyond the card's policy line (that is #333, `sh-energy-truth`). The iPhone push registration, which Ollie passed on. An iOS background refresh task. Removing the timeout service (follow-up after the switch).

## Depends on and blocks

- Depended on #318 (`sh-first-run-truth-core`), which makes the Energy forecast follow the server's policy. **Merged 5 October 2026 (`faaaaa00`)**; this branch is behind master and is rebased by Task 1.
- Blocks the truthful version of #333's Energy story, since its receipts only show tiers once the multiplier is on.

## References

- Review of #318: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-first-run-truth-core/review.txt`, findings I-1, I-2 and I-3.
- Current policy node `en-workout-only-xp`: `docs/operations/2026-09-09-workout-slice-release.md`, `docs/superpowers/plans/2026-09-08-immediate-workout-outcomes.md`, PR #55.
- Energy product design: `docs/product/2026-09-02-energy-and-sleep-recovery.md` (nodes `en-ledger`, `en-debits`, `en-finalisation`, `en-sleep`, `en-watch`).
- Finalisation by tier: roadmap node `en-finalisation`.
- The commit on this branch that flips `fly.toml` and adds the runbook note (`e7d0e95d`, cherry-picked from #318's f164bac2).

## Acceptance and proof

- With the app open, a new Hevy workout in the QA rig shows its Energy tier in the receipt within 30 seconds of arrival, and a test proves the workout poll triggers an Energy refresh for a new workout.
- Under `energyEvidence`, a workout's result, level-ups and loot exist when the webhook returns, with no `pending` row created.
- A capped downward check leaves every skill at the level shown before it, matching the floor example to the cent.
- The Energy card shows the server's live policy on the day of the switch, with a test across "policy field present and on", "present and off" and "absent".
- The rehearsal runs under the policy in `fly.toml`.
- After the deploy, the first real workout's receipt shows its tier, and the card agrees.

## Open questions for Ollie

The brief's rules settle the mechanism. These four are product calls they do not settle; each has a default the plan builds to unless Ollie says otherwise.

1. **Morning workouts before opening the app.** They will usually be scored without last night's sleep, so they read lower (example 3: Low Energy, then "+113 XP" later). Default: accept that, since it can't be dodged and corrects itself. Alternative: never score below Normal when the reading is from before the player's last night, at the cost of letting a tired player's first morning session pay full XP until checked. **[27 December 2026: the default stands for a reading up to 72 hours old. An older one now counts as none.]**
2. **Lowering a provisional workout.** With no reading, a workout pays 1.00×; a later reading of 7 would take it to 0.25× (capped at the level shown). The 2 September product design said a late reading can never reduce a neutral award. Default: the brief's both-ways rule wins, and the product doc is amended.
3. **Privacy of the snapshot timeline.** Balances taken before and after a night let the server work out roughly how much sleep restored. Default: accept, since it is Ollie's own server and the timeline keeps 14 days. Alternative: keep only the newest snapshot, which narrows but does not remove the inference.
4. **A level gained by an upward check.** Default: no notice, only the new level and the history line, because a new notice type would stop the notifications list loading on older app builds. Alternative: a "Stats updated" notice once every tester is on the new build.

## Checklist

- [ ] Take the switch commit off this branch until the last slice (plan Task 1).
- [ ] Live policy field on `/sync`; the card reads it, with fallback and tests (Tasks 2–3).
- [ ] Energy snapshot upload from the iPhone and a per-player snapshot timeline on the server, with tests (Tasks 4–6).
- [ ] Roll the latest snapshot forward to the workout's start from known debits and passive recovery, with tests (Task 4).
- [ ] Score immediately at the cached tier; provisional 1.00× when there is no snapshot; remove the 24-hour wait for new workouts (Tasks 7–8).
- [ ] The rehearsal exercises the policy in `fly.toml` (Task 9).
- [ ] Background reconciliation as appended "Energy check" corrections, with the level-floor and seven-day rules and tests (Tasks 10–12).
- [ ] Logs, health-report signals and runbook (Task 13).
- [ ] Release-log line on the deploy day; the authorised controller runs the deploy after the required gates; confirm with `fly config show` and the first receipt (Task 14).
- [ ] Roadmap node `en-multiplier-on` released to live.
