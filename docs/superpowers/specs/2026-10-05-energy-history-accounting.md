# Energy Tasks 7/10/12: immutable history accounting amendment

Architecture ruling, 5 October 2026. Inspected en-snapshots HEAD `58a28c46312934cd99b137f9331de4fc18691964`, authoritative plan/spec and continuation preflight. Binding amendment incorporating the independent review corrections and controller ruling. No implementation or tests performed. This replaces multiplier-only history and read-time repricing of check lines.

## Decision

Keep progression's current tables and replay algorithm. Add a small history sidecar with immutable source snapshots and signed adjustments. Snapshot newly cached workouts when first committed; lazily protect other sources whose amounts an Energy check changes. Capture each check's complete before/after projected amounts: later awards, muscle memory, linked activities, decay and floor grants. Ordinary replay appends separate adjustments for protected sources. Never recalculate an old check from today's workout rows.

This needs three sidecar tables, the already-planned check table, narrow replay/decay/direct-award hooks and history-reader changes. It does not replace xp_event, rebuild existing tables, change XPKind/CorrectionCause/inbox kinds, or make history progression's source of truth. Sidecar rows award no XP. Only the real level-floor grant changes progression.

A frozen multiplier, or even a frozen per-check per-skill delta alone, is insufficient. Replay recreates earned/bonus/set/base rows. Decay can change before the replay anchor. Original lines plus checks otherwise double-count or omit those changes. Existing correction_event cannot replace the sidecar: it stores level changes only and writes nothing when XP changes without crossing a level.

## Contracts retained

- Cached initial scoring is terminal inside commitScore's writer transaction, including receipt/loot and sidecar capture. Nothing waits for the phone.
- game_event, game_event_skill_award (including frozen muscle_memory_bonus_xp), and game_event_presentation already preserve initial result/notice. Reuse them; never rewrite them for checks.
- scored_status discriminates the entire original Energy shape. Original NULL tier/balance are meaningful: CASE on scored_status, never fieldwise COALESCE.
- readTotals, Projection, current decay/Kinetics and activity-aware multiplier joins remain current. Sidecar amounts never feed them.
- Migrations do no backfill. Legacy-only neutral/pending/finalization and replay behavior remains unchanged.
- A floor protects every skill's level immediately before this check, not only W's skills. This does not prevent unrelated later Hevy corrections or decay from reducing levels.

## Shared contribution vector

Add `readEnergyHistoryContributions(in:for:)`, a transaction-scoped read returning `(sourceKind, sourceID, skill, component) -> signed amount, source timestamp`. Stable keys, never xp_event.id, which replay recreates:

| Source/component | Amount matching readTotals |
|---|---|
| award / awardID / earned | earned xp_event under current activity-aware Energy |
| award / awardID / muscleMemory | muscle_memory_event under the identical projection |
| grant / awardID / granted | granted xp_event, unscaled |
| decay / canonical skill+evaluated_day / decay | negative xp_removed |
| balanceClamp / skill / clamp | max(0, -(earned+granted+muscleMemory-decayed)) |

Read every account source, including decay before the anchor. Every query/join names user_id. Missing keys mean zero; diff over the union including removed keys. No rounding to cents. Validate finite values. Reuse the same rational multiplication operation order as current totals.

balanceClamp is a presentation-only explanation of SkillTotals.total's existing zero clamp. It never grants XP. Without it, unconditional history-sum equality is false if an ordinary later replay produces negative raw totals. Normally it is zero and invisible.

Prove separately that components match earned/granted/bonus/negative-decayed and their sum with clamp equals displayed total within tight scale-aware floating-point tolerance. Equality applies to complete history, including decay and all pages. A caller omitting decay intentionally reads a partial history.

## Additive schema and migration sequencing

Create all three sidecar tables in Task 7, with initial publication capture and ordinary replay/decay/direct-award hooks. Task 10 adds the check table/behavior. Recheck migration numbers. New-table CHECKs are permitted; no ADD COLUMN CHECK. Every key/FK is user-scoped, without deletion cascades.

1. `energy_history_source`: primary key `(user_id, source_kind, source_id)`; schema_version, captured_at, occurred_at, capture_reason (`initialScore`/`beforeEnergyCheck`), optional energy_workout_id, display_json.
   - Versioned display JSON freezes title, original exercise/set coordinates and attribution trace, activity credit/parent placement, and first awarded Journey base+multiplier or Move Points. Zero-before sources have an explicit empty snapshot.
   - Exclude mutable questions/seen state/source-edit controls and raw Health evidence. Current activity questions/revision UI continues reading existing tables.
2. `energy_history_origin_amount`: primary key `(user_id, source_kind, source_id, skill, component)`; finite signed amount; composite FK to source. Capture all original components/skills of a protected source. Missing future components have implicit zero origin. Origins never change.
3. `energy_history_adjustment`: primary key `(user_id, operation_key, source_kind, source_id, skill, component)`; operation_kind (`energyCheck`/`projection`/`award`/`decay`), occurred_at, signed amount, finite immutable after_amount, positive per-key revision, nullable projection_run_id. Unique `(user_id, source_kind, source_id, skill, component, revision)` prevents ambiguous canonical checkpoints. Composite FKs to source and projection_run when non-null; energyCheck/projection require a run, award/legacy-decay do not invent one. Index `(user_id, skill, occurred_at, operation_key)`.
   - operation_key is `energy-check:<UUID>`, `projection:<runID>`, `award:<kind>:<awardID>` or `decay:<operationUUID>`. Allocate a decay operation UUID once per accepted evaluation transaction; unchanged retries write no residual. Persist changed canonical checkpoints as specified below, including invisible zero-residual checkpoints. Never replace-on-conflict, UPDATE or DELETE.
   - Every changing check has a replay run. recovery_energy_check stores a unique `(user_id, operation_key)` and unique `(user_id, projection_run_id)`; join children with both scoped run and operation keys. Confirmation has no adjustment and may have no run.
   - Do not add an FK referencing the not-yet-created Task 10 check table in Task 7: even NULL references can break inserts on some SQLite paths. The existing projection FK protects tenant ownership; the check writer validates its operation/run association atomically. Tests reject cross-user or mismatched operation links.

Keep planned recovery_energy_check evidence fields, and add the missing exact-evidence fingerprint plus immutable final per-skill before/after raw total, displayed total, level and floor credit (versioned JSON is sufficient). Aggregate net XP from adjustment rows, not an independent formula. Retain source/balance/tier/rational/snapshot/high-water/changed metadata. Allocate UUID before replay so the floor ID and operation key are stable without inserting an incomplete check. Insert the final complete check and children at transaction end. Integer check IDs may remain as the wire/internal identity beside this UUID.

## Task 7: exact initial capture

At commitScore's end, after initial and nested settlement replays and terminal outcome finalization, before transaction commit:

1. Only for a new cached/provisional Energy outcome, freeze its coherent scored Energy shape.
2. Freeze W's original history display/contributions and activity awards presented with W then. Preserve each activity's own source ID; its parent is display placement, not a second accounting award. Energy inheritance follows activity.energy_workout_id; display parentage follows activity_record.
3. Freeze first awarded Journey base/multiplier or Move Points: scored multiplier alone cannot freeze replayed workout_base_award.
4. Verify original earned/set trace agreement and original bonus against receipt fields where scopes match. A separately presented activity need not be part of W's immutable receipt scope.

Current result receipts contain bonus; current workout history and skill ledger omit bonus. Keep earned/set figures' meaning and show original muscle memory explicitly as a separate row/amount. Never spread it proportionally into sets.

A later new/linked activity must not rewrite W's first result. In an account with cached-history mode, the successful activity publication/settlement transaction must explicitly capture the newly visible activity once, after its final nested replay and before commit. The protected-source reconciliation hook cannot discover this new origin by itself. Reuse an existing activity origin on later linking; parent placement is display metadata, never a second award. Present the additional credit using the existing activity/projection lines. Current source-edit views can show changed input separately; frozen XP cannot be attached to a changed/deleted live set coordinate. Normal activity receipt questions/revisions remain live while its initial credit is frozen.

All existing initial-score failpoints must roll back the new snapshots too. Capture must occur after the last nested replay: an intermediate source amount is not its first committed result.

## Task 10: atomic check algorithm

1. In the writer recheck scope, saved policy, cached marker, openness, enabled/confirmed state and evidence fingerprint/cursor. Legacy pending keeps its existing route. Exact duplicate returns original stored result; closed/disabled/confirmed is inert as specified.
2. Read shown totals and complete contribution vector `before`, plus original display metadata needed if replay changes an unprotected source. This is before changing the multiplier. Read all decay keys, not just a causal suffix.
3. Allocate operation UUID. Update current Energy only; performReplay under energyFinalized with the check cause key. Suppress ordinary history reconciliation for this explicitly check-owned replay; the outer check owns the entire net effect.
4. For each skill whose replayed level fell, required credit is `threshold(shown.level) - (earned + granted + muscleMemory - decayed)`. Never subtract clamped total. Threshold 388 and raw -20 requires 408, not 388. Create one granted award with those positive per-skill amounts using claimAward + writeAward(kind: granted); no bonus.
5. Verify actual post-credit totals inside the transaction. If floating-point summation leaves a level below threshold, retry the candidate grant in a savepoint with a representable increment at the scale of the accumulated total (credit.nextUp alone may not move that sum). Bound retries and fail closed if the floor cannot be represented. Commit one immutable grant, not successive patched grant rows; no cents-rounding/arbitrary epsilon. Assert every skill's final level >= its shown level.
6. Read complete vector `after`. For each changed source, insert its before snapshot/origin if not already protected. New sources, including the floor grant, get zero origin; vanished sources retain their old origin. Append exact per-key `after-before` under this check, including suffix/decay/clamp/floor effects. Never rewrite existing origins.
7. Insert complete check header and adjustment rows; update confirmation/input bookkeeping. Record final post-floor metadata. Every check adjustment also stores actual final canonical after_amount and advances the scoped per-key revision; its signed amount remains the specified after-before delta. Store a zero checkpoint if canonical movement requires it, and leave unchanged keys alone. performReplay's stored receipt describes the uncapped replay: explicitly preserve that meaning and use check metadata as the capped result, rather than falsely presenting its pre-floor levels as final.
8. Verify reconciliation and floor invariants; any failure rolls back outcome, replay, floor, sidecar, check and ancillary mutations together.

Same-tier confirmation records evidence/confirmed state with no replay and no XP line. Retain changed-multiplier audit even if final net is zero; its meaningful check line remains visible when the floor offsets the change. Precision-only zero checkpoints and unchanged confirmation lines stay hidden. A floored skill absent from W gets a check row. Old floor credits stay on later upward checks; no bound of one workout's tier swing is valid with suffix effects or oscillation.

### Floor chronological stability

Use the genuine checkedAt for both grant occurred_at and decay evaluation. Add `isEnergyFloor: Bool = false` to GrantedXPEntry, resolved from user-scoped persisted floor ownership. Compare `(occurredAt, isEnergyFloor ? 1 : 0, id, existingTypeOrder)`. All legacy entries have rank zero, preserving every legacy pair's exact ordering; only authenticated floor grants move after other facts at the same instant. A prefix such as `energy-floor:` is not ownership proof. Do not manufacture a timestamp, suppress ordinary grant decay advancement, or add a second evaluation clock.

Read reconstruction joins the granted award to the check's scoped floor_award_id. Before the final complete check row exists in the same writer transaction, any nested reconstruction must receive explicit scoped pending-floor ownership in the check context; do not infer it from the ID. Prefer no nested replay after inserting the candidate credit: the outer check owns its final verification. No new ownership table is required. Once the check is inserted, normal reconstruction reads its durable ownership. Existing future-source deferral remains: if an already-scored source is after checkedAt, defer this background check until that instant; initial scoring remains immediate.

Test exact grace end, immediately before midnight, same timestamp as a workout, all legacy comparator pairs and a full no-op replay at unchanged checkedAt. Totals, canonical decay and stored history must remain unchanged. Genuinely new backdated facts later follow normal correction semantics.

## Essential mutation reconciliation hooks

After performReplay materializes all rows and gets its run ID, reconcile already protected sources only, unless explicitly owned by a check:

`delta[key] = current[key] - origin[key] - SUM(previous sidecar adjustments[key])`.

Compare current canonical amount exactly with the latest adjustment after_amount by explicit per-key revision, falling back to origin or implicit zero. If equal, append nothing. Otherwise deterministically Neumaier-sum origin and prior adjustments in revision order, calculate current minus that sum, and append the residual with after_amount=current and revision=previous+1 under that operation. Permit a zero residual only when canonical amount actually changed; it is an invisible checkpoint. Allocate revisions transactionally, reject overflow/conflicts and non-finite inputs/intermediates, and retain immutable operation/key idempotency. Never use a tolerance to suppress changes, or derive latest state from UUID, timestamp or implicit rowid. Include union of stored origin keys, prior adjustment keys and current keys; a deleted source's current amount is zero. A new skill/component on an existing protected source has zero origin. This handles later Hevy edits/deletes, weigh-ins, activity corrections, rescoring and out-of-order imports without changing old checks.

Call the same helper after evaluateProjectedDecay, which bypasses performReplay. Also call it before SQLiteSkillDecayStore.evaluate's fallback return after its legacy per-skill writes: absence of recoverable input does not prove absence of protected clamp/decay history. Give that mutation operation_kind=decay and a stable operation UUID, with no fabricated projection run. A cheap no-sidecar guard keeps legacy-only accounts unchanged.

At the common writeAward boundary, after both earned/granted and bonus rows are complete, reconcile affected protected award/grant components and the account-wide clamp. Direct lamps, XP append and non-replay score paths can change protected clamp without calling either replay hook. Use operation_kind=award and the stable scoped award marker identity; pass the actual operation time from the caller. Add a narrow explicit check-owned suppression context so floor writes belong only to the check. Ordinary direct writes followed by nested replay may record separate telescoping deltas. An idempotent rejected/duplicate award never reaches another adjustment write. Cover private direct callers, including SQLiteLampStore, SQLiteXPStore, score overloads and derived awards; no progression algorithm changes.

Keep every hook inside its owning writer transaction, after complete mutations; never reconcile on read routes. No-op replay or decay evaluation produces no adjustment. Nested runs can record their own real intermediate deltas: those telescope and commit/roll back together. Initial origins are captured only after final initial-score state, preventing double counting.

Ordinary replay need not capture unprotected legacy sources: their history stays live as today. If a check later affects one, capture its then-current pre-check display marked beforeEnergyCheck, not a false claim that this reconstructs its first-ever score. The immutable game_event remains its original notice.

## Task 12: readers

Protected source: frozen origin + separate signed adjustments. Unprotected source: current existing row. Suppress live protected rows, hidden floor grants and zero checkpoint rows before grouping and LIMIT/count/hasMore. Also suppress zero-net ordinary adjustment groups before pagination/counting; precision metadata must never create visible history entries. Preserve a genuine changed Energy-check entry when its level-floor offset makes net XP zero, using the immutable changed-check header rather than precision checkpoints to identify it. Unchanged confirmations have no visible line; per-skill check entries are limited to affected skills. Never inner-join historical origins/checks to existing live rows: deletion must not erase evidence.

- Skill history includes original exercise rows, explicit original bonus row, granted rows, decay, aggregate energy_check per check/skill and projection_adjustment per replay/skill; direct-award and fallback-decay adjustments name their actual operation, without fabricated projection runs. New kind strings do not expand XPKind/CorrectionCause. Format signed XP correctly.
- Complete-history mode includes bonus for unprotected sources too. Activate it for accounts with new cached-history evidence; legacy-only output stays unchanged. If implemented as an explicit capability instead, ship the phone requesting it and state that the sum guarantee applies only to that mode.
- Floor grant has zero origin and appears only through its owning check delta, never again as a grant. Hide using scoped ownership references, not merely an arbitrary ID prefix.
- Adventure Log original XP/sets/activity credit stay frozen. Its check xpChange is sum of all net check adjustments, including downstream/decay/floor effects. Describe that it includes later progression when applicable. One owner W shows the net; affected workouts do not each repeat the same full net.
- Ordinary projection changes get separate dated lines; the existing correction inbox stays unchanged. On deletion, skill history retains origin and compensating adjustment, with removed-source/tombstone navigation. Main Adventure Log can continue hiding deleted workouts.
- Move Points use protected first-awarded values and existing deletion eligibility. Energy cannot reprice already-awarded points; changing deletion policy is outside this work.
- Merge/paginate logical groups (award, check, replay, decay), then expand exercises. Use stable time/type/operation/source ordering and one extra group for hasMore. Negative/floor-only groups count normally.

Proof: every protected key maintains `origin + all adjustments = current`; unprotected keys already read current. Summing every key with clamp yields SkillTotals.total. This telescopes after any number of checks and normal replays, without repricing stored checks. Allow only machine-scale sum error, never hide unexplained residuals behind display rounding.

## Required proof tests

1. Populated legacy migration unchanged; new tables empty/columns NULL; neutral and pending paths unchanged.
2. Cached/provisional initial score with real bonus and Hevy activity; immutable receipt/sets/activity credit/Move Points; complete failpoint rollback; NULL initial tier/balance survive checks.
3. Bench floor to displayed cents, raw -20 floor, fractional thresholds, maximum-level skill; stored amounts unrounded and final level floors checked.
4. Two later workouts with bonus and P drift, skill W never trains, changed/deleted decay prefix day: capture all components, not W alone.
5. Hevy-founded vs Health-founded activity linked to Hevy: founding Energy owner differs from display parent; XP/bonus counted once.
6. Alternating down/up/down checks then phone confirmation: old origin/check/adjustment bytes fixed, measured cumulative credits, no invented tier-swing bound.
7. After checks: Hevy edit changing sets/skill, deletion, activity separation, backdated weigh-in, old import, full rescore. Original/check bytes fixed; ordinary adjustments reconcile all skills. Retry delete no-op.
8. Projected and fallback nightly decay plus negative raw replay: history equals displayed total via clamp explanation. Protected raw -20/clamp +20 followed by +10 lamp and direct grant still sums to zero, old checks unchanged; no synthetic grant or projection run.
9. Floor at grace end, midnight boundary and tied workout timestamp; same-instant full replay leaves totals/decay/history fixed. Legacy comparator pairs unchanged. Test scoped floor ownership, multiple floors and future-source deferral.
10. Colliding IDs across two users, invalid cross-user run/reference, simultaneous phone/sweep: isolation and serialized authoritative confirmation.
11. Small-page mixed signed history, exercise expansion, hidden grants, bonus, floor-only skill, deleted source: no dropped/duplicated groups, hasMore correct; drain all pages then reconcile.
12. Failure after replay, grant, check header and every sidecar append rolls back everything; duplicate evidence returns original net after later replay. A check floor has no separate award adjustment; direct award plus nested replay telescopes once. New activity publication, then edit/check/separation retains initial credit exactly once. Pre-v71 award/decay adjustments insert without missing-table FK errors.

## Scope and tradeoff

Task 7 ships all sidecar tables, initial activity/workout publication capture and replay/decay/direct-award hooks. Task 10 ships check capture/floor. Task 12 switches readers/UI. Do not enable until all three qualify. Current wire fields can remain optional; new checks/history kinds are strings so older clients can decode.

Cost: snapshot per cached/check-affected source and deltas per changed component, with full account vector reads during rare checks. No entire-account migration backfill or replacement scoring engine. A bare per-skill check total saves schema today only by requiring fabricated residual history or counterfactual replays indefinitely; reject it.

Source anchors: SQLiteProjectionStore.swift:152-280; SQLiteProjectedDecay.swift:9-92; SQLiteStores.swift:716-943,1053-1150; SQLiteSkillLedgerStore.swift:44-230,300-385; SQLiteWorkoutHistoryStore.swift:568-749; SQLiteActivityAwards.swift:41-55,153-190; SQLiteActivityReceipts.swift:12-57; SQLiteWorkoutReingestion.swift:51-114; SQLiteCorrectionStore.swift:23-49; SQLiteJourneyStore.swift:420-490; SkillTotals.swift:40-58; Projection.swift:180-205; Database.swift:v52-muscle-memory-bonus-award.

Storage receipt: this report and its three scoped repository documents only, <25 KB for this amendment, externally written. No copied inputs, builds/tests, code edits, or internal temporary output. This revision is also copied into the repository as a binding spec; only its parent spec/plan are updated alongside it. SSD UUID verified 74D12A56-7E2E-3D69-8DC7-16D8FA0AA851, writable, 389 GiB available. Internal 22 GiB (below 30 GiB warning threshold). Findings derive from inspected current source.

### Numerical checkpoint acceptance (5 October 2026)

Pin hundreds of fractional transitions followed by unchanged replay and reopened-store retries; exact cancellation followed by tiny genuine changes; zero-residual canonical movement and silent retry; out-of-order IDs/backdated times; cross-user/key revision isolation; rollback; and check-then-ordinary no-op. Canonical after_amount is immutable evidence only and never feeds progression. Compensated sums permit only machine-scale accounting error; checkpoints distinguish actual canonical changes from residual rounding without arbitrary epsilon.
