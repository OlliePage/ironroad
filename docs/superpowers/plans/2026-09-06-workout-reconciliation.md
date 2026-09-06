# Workout Reconciliation — Implementation Plan

> **For agentic workers:** one implementer builds this on the current branch, proved by
> `./scripts/test.sh` inside the running Swift 6.2.4 container
> (`docker exec ironroad-swift ./scripts/test.sh -j 3`; see HANDOVER.md, *Running it*, "The
> Linux gate with no toolchain on the host"). A second, independent reviewer reads the result
> adversarially before it is committed. Steps use checkbox syntax; tick them in the commit that
> completes them. Nothing here touches `Apps/`.

**Date:** 2026-09-06
**Roadmap node:** `in-reconcile` (claimed on `claude/fight-screen-xcode-gates-b45tnt`).
**Spec:** `ironroad-app-spec.md`, *Architecture*: "edits made to a workout after completion may
not re-fire the webhook — with append-only XP that leaves the original figure standing.
`/v1/workout-events` exposes update and delete events, so a periodic reconciliation pass against
it is the fallback if editing turns out to matter." Also the runbook's §9 policy that a silent
Hevy failure is the one failure the spec forbids. Depends on `in-webhook` (live).
`HevyClient.workoutEvents(since:page:pageSize:)` and `HevyWorkoutEvent` already exist.
**Architect:** this document is the design. Decisions Ollie may want to overturn are marked
**Assumption** and must be repeated in the commit message.

## Goal

The server periodically reads Hevy's workout-events feed and records, append-only, every
workout that was edited or deleted after Ironroad scored it, and every workout Hevy reports
that Ironroad never scored at all (a missed webhook). It surfaces them on a read route so the
drift is visible instead of silent. **It changes no XP.** The spec's rule that the original
figure stands is kept; what to do about an edit (append a correction, ignore, ask) is a product
decision for Ollie, and this plan turns "we cannot know if it matters" into a list he can read.

## Decisions

1. **Detection, not correction.** No row in `xp_award`, `xp_event`, `workout_log` or any
   projection is written or read differently. The only new writes are to
   `workout_revision` and `reconciliation_cursor` (Decision 4).
2. **Three kinds of drift.** For each event on the feed:
   - `.updated(workout)` for a workout with an `xp_award` row: if the event's `updated_at` is
     later than the workout's scoring time (`ingest.since` for that id, the moment the claim
     was taken; fall back to `xp_award.occurred_at` if the ingest row is missing) record kind
     `edited`. An `updated_at` at or before scoring is the update that fired the webhook; skip
     it (`skipped_prior_edit` in the tick's log summary).
   - `.updated(workout)` for a workout with no `xp_award` row and no `ingest` row at all:
     record kind `unscored` — Hevy has a workout Ironroad never heard of. A workout with an
     `ingest` row in `failed` or `pending` state is the retry service's business; skip it.
   - `.deleted(id:)` for a workout with an `xp_award` row: record kind `deleted`. A deletion
     of an unknown id is skipped.
   - `.unknown(type:)`: count it in the log, record nothing.
3. **The pass is a service in the retry service's shape.** `WorkoutReconciliationService:
   Service` with injected `now`, `sleep`, an interval, and a `fetchEvents: (Date, Int) async
   throws -> HevyPage<HevyWorkoutEvent>` closure; one pass at start-up, then every
   `ServerSettings.workoutReconciliationInterval` (env `IRONROAD_RECONCILE_INTERVAL_SECONDS`,
   default **21,600**, six hours; minimum 300; `0` disables the service — **Assumption** on the
   default: the feed is a fallback, not a heartbeat, and six hours keeps a fortnight's silence
   from going unnoticed). The QA server passes no closure and gets no service. A pass pages
   through the feed (`pageSize` 10, Hevy's cap) until `page >= pageCount` or
   `ReconciliationConstants.maximumPagesPerPass` (**20**) is reached, in which case the cursor
   still advances only as far as read, and the next pass continues. A Hevy error ends the pass
   without moving the cursor and is logged at warning; it never stops the service.
4. **Persistence, migration `v19-workout-reconciliation`** (renumber to the next free version
   if the two parallel plans have taken v17 and v18 by the time this lands):
   `workout_revision (id, user_id, workout_id, kind CHECK (kind IN ('edited','deleted',
   'unscored')), hevy_updated_at DOUBLE NULL, scored_at DOUBLE NULL, observed_at, UNIQUE
   (user_id, workout_id, kind, hevy_updated_at))` so one edit is one row however many passes
   see it; `reconciliation_cursor (user_id PRIMARY KEY, since DOUBLE NOT NULL, last_pass_at
   DOUBLE NOT NULL)`. The first pass with no cursor uses `now − ReconciliationConstants
   .initialLookbackSeconds` (**30 days**, **Assumption**). After a full pass the cursor is set
   to the latest `updated_at`/`deleted_at` seen, or `now` if the page was empty, minus
   `ReconciliationConstants.cursorOverlapSeconds` (**60**) so a clock skew cannot lose an event;
   the UNIQUE constraint absorbs the overlap.
5. **Surfacing.** `GET /reconciliation` (read key) → `{lastPassAt?, since?, revisions:
   [{workoutID, kind, hevyUpdatedAt?, scoredAt?, observedAt, title?, standingXP}]}` newest
   first, bounded by `ReconciliationConstants.maximumRevisionsListed` (**200**), where `title`
   and `standingXP` (the sum of that workout's `earned` `xp_event` rows, the figure that still
   stands) come from the existing tables and are `null`/`0` for `unscored`. `GET /workouts/{id}`
   is unchanged in this plan.
6. **Multi-user seams.** `user_id` on both tables from the single-owner resolver, as the decay
   service does; the service is scoped to the one resolved user at composition time.

## Tasks

### Task 1 — Core and server: the pass as a pure fold, the service
- [x] `Sources/IronroadServer/WorkoutReconciliation.swift`: `ReconciliationConstants`;
      `WorkoutRevision {workoutID, kind, hevyUpdatedAt?, scoredAt?}`; `ReconciliationStore` protocol
      (`cursor(for:)`, `scoringFacts(for workoutIDs:) -> [String: ScoringFact]` where `ScoringFact`
      is `.scored(at:)`, `.inFlight`, `.unknown`; `record(_ revisions:observedAt:for:)`,
      `advanceCursor(to:lastPassAt:for:)`, `list(for:)`); `ReconciliationPass.classify(events:
      facts:) -> (revisions: [WorkoutRevision], skipped: [String: Int])` as a pure function per
      Decision 2; `WorkoutReconciliationService` per Decision 3.
- [x] `ServerSettings.workoutReconciliationInterval` from the env var with the bounds in Decision 3;
      `ServerComposition.build` gains `fetchWorkoutEvents: ((Date, Int) async throws ->
      HevyPage<HevyWorkoutEvent>)? = nil` and appends the service when non-nil and the interval is
      positive; `ironroad-server/main.swift` passes `client.workoutEvents`.
- [x] Tests (`WorkoutReconciliationTests`): every branch of Decision 2 with hand-built events; paging
      stops at `pageCount` and at the page cap; a thrown fetch leaves the cursor alone and the
      service alive; the cursor overlap; the env var bounds and the `0` disable.

### Task 2 — Persistence
- [x] Migration per Decision 4; pin in `MigrationLedgerTests`/`DatabaseTests`; runbook ledger.
- [x] `SQLiteReconciliationStore: ReconciliationStore`; wire into `SQLiteStoreSet` and `ServerStores`
      (an optional slot, like `derivedAwards`).
- [x] Tests (`SQLiteReconciliationStoreTests`): facts for scored, in-flight and unknown ids; the
      UNIQUE absorbs a repeat; cursor round trip; list order, bound, `standingXP` from `xp_event`,
      other user invisible.

### Task 3 — Route, docs
- [x] `GET /reconciliation` per Decision 5 (`503` when the store is nil, `401`, `200`);
      `ReconciliationRouteTests`.
- [x] README route paragraph; HANDOVER *Ingest* paragraph ("Reconciliation") stating plainly that
      XP is untouched and that the correction policy is Ollie's; runbook §9 gains the one line that
      `GET /reconciliation` is where a silent failure now shows.

## Verification

`./scripts/test.sh -j 3` green; nothing in `Tests/IronroadCoreTests` changes; the migration
ledger pinned through the version this lands as.
