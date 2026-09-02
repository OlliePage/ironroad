# Completed workout notifications — Energy rebase review record

**Date:** 2026-09-02

**Status:** Historical review record. Its decisions were folded into the
canonical product design and task-by-task implementation plan on 2026-09-02.
Those documents now own the implementation contract. Repository baseline
`4aa289cb38df059ad66b30160d32e831c3012b9b` is committed, its migration tail
is verified as `v8-equipment-drops`, and the canonical plan names v9 next.

**Canonical documents:**
`2026-09-02-live-workout-outcomes-design.md` and
`2026-09-02-live-workout-notifications.md`. If this review record differs from
either, the canonical documents win.

## Problem and goal

The earlier notification plan was written against `e163c3d`. The current Energy
implementation deliberately creates a pending outcome beside immutable base XP
and finalises its effective rational multiplier later through either complete
iPhone evidence or a server-owned neutral timeout. Creating notification copy
or level transitions during initial scoring can therefore publish the wrong XP.

The goal is one stable workout-event identity created atomically with the base
score, followed by exactly one terminal user-visible outcome transaction after
Energy is known. APNs remains an asynchronous hint after that transaction.

## Current code authority

- Initial score transaction:
  `SQLiteWorkoutScoreStore.commit` in
  `Sources/IronroadPersistence/SQLiteStores.swift`.
- Complete iPhone finalisation:
  `SQLiteRecoveryEnergyXPStore.apply` in
  `Sources/IronroadPersistence/SQLiteRecoveryEnergyXPStore.swift`.
- Deadline finalisation:
  `SQLiteRecoveryEnergyXPStore.finalizeExpired` and its
  `finalizeNeutralUnavailable` helper in the same file.
- Final XP projection:
  `RecoveryEnergyXPMultiplier` and the shared persistence projection helpers;
  clients must not independently reproduce it.
- First equipment drop:
  `equipment_drop` is decided in the initial score transaction but is hidden
  from the public equipment store until the Energy outcome is terminal.

## Binding decisions

1. Initial scoring creates a stable event shell, not a final outcome. Its
   identity and source key are durable, but it has no final XP, level transition,
   notification presentation, unseen receipt, or delivery intent.
2. Both terminal paths call one shared persistence function inside their
   existing GRDB write transaction. That function finalises Energy, calculates
   effective XP and exact before/after levels, freezes the outcome payload,
   creates its unseen receipt, and creates eligible delivery intents.
3. Before/after levels use **terminalisation order**: `before` is the current
   effective terminal total excluding the target workout; `after` adds the
   target's final effective award. Pending workouts never participate. This
   gives every emitted outcome one monotonic, reproducible transition even when
   Hevy deliveries or phone evidence arrive out of chronological order.
4. One canonical `WorkoutOutcomePresentation` derives APNs, foreground-banner,
   inbox and Watch copy from the frozen terminal payload. No presentation reads
   mutable current totals.
5. Phase 1 remains `reward: null`. The Ironbound Barbell continues to become
   server-visible after terminal Energy, but Phase 1 does not announce or name
   it. A later sealed-drop/reveal work order may populate reward state without
   changing the Energy terminalisation invariant.
6. APNs network I/O never occurs in a scoring or finalisation transaction.
7. No retroactive event shells or notifications are synthesised for workouts
   predating the event migration.

## Durable write contract

| Trigger | Live state | Atomic database write | Stable idempotency/stale guard | Failure behaviour | Proof required |
|---|---|---|---|---|---|
| Hevy score commit | no award/event exists for `(workoutID, earned)` | base award, set/workout trace, rolling bests, Energy debit + pending Energy row, optional hidden equipment roll, pending event shell | existing award key plus unique event source `(hevy, workoutID, schemaVersion)`; event ID generated once and stored | any insert failure rolls the entire score back; retry creates neither a second award nor event | injected failure at event-shell insert, then exact retry succeeds once |
| Complete phone claim before deadline | Energy `pending`, exact challenge/version/current debit cursor | terminal Energy facts + frozen effective outcome + unseen receipt + eligible delivery intents | Energy compare-and-set plus stored attestation fingerprint; unique final outcome/event ID, receipt event ID, delivery `(eventID, installationID, registrationRevision)` | any outcome/receipt/delivery failure leaves Energy wholly pending; exact request bytes can retry | failpoint after each new write; exact retry and contradictory retry tests |
| Phone claim at/after deadline | Energy `pending`, server clock `>= deadline` | neutral terminal Energy facts plus the same final outcome/receipt/delivery write set | pending-to-neutral compare-and-set; late phone fingerprint cannot replace timeout | same full rollback; caller receives the stored neutral result after a successful winner | exact-boundary and phone-vs-timeout race tests |
| Timeout sweep | Energy `pending`, `deadline_at <= now` | neutral terminal Energy facts plus the same final outcome/receipt/delivery write set | pending-to-neutral compare-and-set, deterministic oldest-first bounded batch | one workout transaction failure does not fabricate a delivery; retry sees pending work | bounded batch restart test and failpoint rollback test |
| Exact terminal retry | Energy already `applied` or `neutralUnavailable` | no new state | stored terminal outcome/fingerprint and uniqueness constraints | returns the same outcome; zero duplicate receipts or deliveries | retry after database reopen |
| Stale/invalid/conflicting claim | pending or terminal | no write | existing version, challenge, cursor and fingerprint validators | explicit stale/invalid/conflict result; zero event mutation | route/store matrix tests |
| APNs worker | terminal delivery row is claimable | lease/attempt/result fields only | delivery unique key and lease compare-and-set | provider failure cannot touch XP, Energy, event payload or receipt | provider outage and restart tests |

## Energy state and presentation matrix

| Energy state | User-visible workout outcome | Receipt/delivery rows | Notification XP |
|---|---|---|---|
| `pending` | none | none | none |
| `applied/freshLegs` (`11/10`) | one frozen terminal outcome | one unseen receipt; zero or more eligible deliveries | final effective XP |
| `applied/normal` (`1/1`) | one frozen terminal outcome | same | final effective XP |
| `applied/lowEnergy` (`3/4`) | one frozen terminal outcome | same | final effective XP |
| `applied/exhausted` (`1/4`) | one frozen terminal outcome | same | final effective XP |
| `neutralUnavailable` (`1/1`) | one frozen terminal outcome labelled neutral-unavailable in detail | same | final effective XP; notification need not expose the Energy diagnostic |
| exact retry of any terminal row | existing frozen outcome | unchanged | unchanged |
| stale, invalid or conflicting claim | none if still pending; existing outcome if already terminal | unchanged | none newly generated |

## Worked fixture

The existing realistic bench fixture has immutable base awards:

- Chest: `340.09717950828417`
- Triceps: `112.23206923773378`
- Base total: `452.3292487460179`

The terminal payload and whole-XP notification must use the same rational
projection:

| Terminal tier | Chest | Triceps | Outcome total | Whole notification XP |
|---|---:|---:|---:|---:|
| Fresh legs `11/10` | `374.10689745911264` | `123.45527616150717` | `497.5621736206198` | `497` |
| Normal/neutral `1/1` | `340.09717950828417` | `112.23206923773378` | `452.3292487460179` | `452` |
| Low Energy `3/4` | `255.07288463121313` | `84.17405192830034` | `339.2469365595134` | `339` |
| Exhausted `1/4` | `85.02429487707104` | `28.058017309433446` | `113.08231218650448` | `113` |

`WorkoutHistoryConstants` tolerance validates the fractional reconciliation;
whole notification XP is `floor(outcome.totalXP)`. Tests must use this fixture,
not live-account totals.

## Implementation-plan rewrite audit

Before a notification builder starts, revise the companion plan so it:

- [x] names committed baseline
  `4aa289cb38df059ad66b30160d32e831c3012b9b` rather than `e163c3d`, and
  verifies `v9-workout-outcomes-and-push` is next;
- [x] adds the pending event-shell migration and initial-score failpoint test;
- [x] extracts one shared terminalisation writer called by both `apply` and
  `finalizeExpired`;
- [x] gives every matrix row above a named store/integration test;
- [x] computes before/after totals in the terminal transaction from one
  persistence source of truth;
- [x] keeps `reward: null` throughout Phase 1 despite the first equipment item;
- [x] updates the server route, APNs, iPhone and Watch tasks to consume only
  terminal outcomes;
- [x] includes a deployment runbook delta: migrate with push disabled, deploy
  compatible reads/writes, verify terminal event creation, then enable APNs;
- [x] names these exact gates; the implementation records their results:

```sh
swift test
xcodegen generate
git diff --exit-code -- Ironroad.xcodeproj
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
swift build -c release --product ironroad-server
git diff --check
```

## Operator-facing change

Yes. APNs keys/topics, new migrations, push enablement and rollback are operator
work. The rewritten implementation plan must include an explicit runbook-delta
checkbox and physical iPhone/paired-Watch sandbox proof. These are `OPERATOR
TODO` items, not permission for an implementation agent to mutate production.

## Readiness verdict

**Superseded review complete.** The Energy invariant, state matrices, worked
arithmetic, swappable content boundary, and task call sites are in the
canonical documents. The former repository-state blocker is resolved by
`4aa289cb38df059ad66b30160d32e831c3012b9b`; dispatch readiness is now owned
by the canonical implementation plan.
