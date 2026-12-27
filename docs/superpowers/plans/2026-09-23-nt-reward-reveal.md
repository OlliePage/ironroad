# Sealed reward in the workout outcome

> **For agentic workers:** steps use checkbox (`- [ ]`) syntax for tracking.

**Roadmap node:** `nt-reward-reveal` ("Sealed reward in the outcome", size M).

**Goal:** When a finished workout leaves a drop waiting to be opened, its
result says so. The push (when no level-up wins the headline) reads "Loot
found" or, when the workout completed a clue scroll, "Clue scroll complete".
The phone's result screen ends with the sealed casket; the player taps it,
the phone opens the drop on the server (the same idempotent
`POST /drops/{workoutID}/open` the log row uses) and the items appear in
place. The Watch shows the sealed casket and sends the player to the iPhone to
open it. Nothing is ever rerolled, and results finalised before this change
keep exactly what they said.

This is the dispatchable Phase 2 plan the outcomes design asks for
(`docs/superpowers/plans/2026-09-02-live-workout-outcomes-design.md`,
"Phase 2 — Sealed reward notification and reveal").

## Design lines implemented

- Binding decision 2: the server decides the drop in the workout's own
  transaction before any notification exists; opening changes only
  ownership state and returns the stored result. Already true of
  `session_drop` and `POST /drops/{workoutID}/open`; this plan only points the
  outcome at it.
- Binding decision 3: the headline ladder is unchanged. Level-up beats
  "sealed loot ready", which beats the XP summary. `lootReady` gates the loot
  headline, as it already does in `WorkoutOutcomePresenter`.
- Binding decision 11: a new catalogue, `EnglishWorkoutOutcomeContentV3`,
  is frozen into new outcomes only.
- Shared wire contract: an unopened outcome exposes only
  `{"state":"sealed","dropID":"…"}`; the clue variant adds
  `"clueCasket":true`. No item, quantity, rarity or roll.
- Reveal sequence: the fourth beat, "a sealed box, only when
  `reward.state == sealed`".
- Safety invariants `testSealedOutcomeCannotLeakRewardIdentity` and
  `testOpenRetryReturnsStoredDropWithoutReroll`.

## What the code already has (verified 2026-09-23)

- `WorkoutOutcomeReward.sealed(dropID:)`, the `.sealedReward` content key,
  the `rewardReady` category and `OPEN_LOOT` action, both apps' notification
  categories, and the `lootReady` preference exist.
- `SQLiteWorkoutOutcomeFinalizer` always writes `reward: nil` and refuses
  any category other than summary or level-up; `readStoredWorkoutOutcome`
  always reads `reward: nil`.
- `EnglishWorkoutOutcomeContentV2` is the live catalogue for every schema-2
  outcome (every live finalisation path passes `beforeTotals`). Its
  `.sealedReward` falls through to V1's wording ("+497 XP from …"), which no
  longer matches V2's "497 XP earned from …". So the new wording is content
  **version 3**, not 2 as the node summary says.
- A workout's drop is its `session_drop` bundle, keyed by workout id and
  opened all at once. A completed clue scroll's reward is credited into the
  completing workout's bundle (`judgeClueScrolls`), so "the clue casket" and
  "the session drop" are one bundle with one open.
- Both rows exist before the finaliser runs on every path: the Hevy score
  commit writes them before its immediate finalisation, the Energy paths
  finalise later, and the Health path writes them before
  `openAndFinishHealthOutcome`. The open route answers 409 while Energy is
  pending, so a bundle is always unopened at finalisation.
- The Watch never holds the app-write key (binding decision 7), and the open
  route requires it.

## Decisions this plan binds

1. **The sealed reward is the session drop bundle.** `dropID` is the
   workout id the open route already takes. The outcome carries a reference,
   frozen at finalisation, never the contents.
2. **Frozen, not live.** Migration `v55-outcome-sealed-reward` adds
   `game_event_reward`, an insert-only child of a terminal `game_event`
   (`drop_id`, `clue_casket`), written only by the finaliser. A new table
   rather than new `game_event` columns, so every existing row stays
   byte-for-byte and the constraints live in `CREATE TABLE` (an added column
   cannot carry a CHECK on the container's SQLite). Outcomes finalised
   earlier have no row and read `reward: null` for ever, even though their
   workouts have bundles, because their frozen copy never mentioned one.
   The same migration rebuilds `game_event_presentation`, whose v10 CHECKs
   admit only the summary and level-up headlines; the rebuild widens exactly
   three clauses for `rewardReady` and keeps every row and trigger.
3. **Opening stays where it is.** The outcome never records "opened": that
   would add a reward state old clients reject. The phone opens through
   `openDrop`, which answers a repeat with `duplicate: true` and the same
   items, so the casket in the result and the casket on the log row are two
   doors onto one bundle.
4. **Content version 3.** V3 = V2 plus sealed-reward wording in V2's grammar.
   Every new schema-2 outcome is stamped 3; stored V1/V2 rows are read
   verbatim and never re-rendered.
5. **Watch hands opening to the phone.** It shows the sealed casket with
   "Open it on your iPhone." Giving the Watch the app-write key would break
   binding decision 7. **[26 December 2026: the Watch opens it, with a narrow
   [key of its own](../specs/2026-12-26-watch-key-design.md). It still never has
   the app-write key.]**
6. **Bag and lamps.** Opening credits `bag_item` stacks exactly as the log's
   open does. Lamps stack per item id and never merge across tiers (PR #139).
   No item instance is created.

## [ASSUMPTION]s

1. **Full bag.** The server enforces no bag capacity on any grant, drop or
   purchase today (`ironroad-app-spec.md`, "Freedom to combine" and "Bag").
   The reveal keeps that: opening always credits, and nothing is forfeited.
   Ollie's open question (design follow-up 4: does a full bag forfeit the
   roll or block it?) stays open.
2. **Equipment finds and pets are not sealed.** They have no open step
   today; they reach the Armoury and the pet list as soon as Energy is final.
   Sealing them would hide items players already see. The reveal therefore
   covers the session drop and clue casket only; folding equipment finds and
   pets into it waits for the "you found something" design and its art.
   Pets would be named by skill only until names and art exist.
3. **A completed clue scroll rides the loot rung of the ladder** and the
   `lootReady` preference, rather than getting a new preference or rung
   (preferences must not change). With a level-up it appears in the reveal,
   not the push.
4. **The casket beat appears with the final reveal phase** (phase 3, before
   the workout facts), so the whole sequence stays inside the four-second
   limit and Reduce Motion still shows everything at once.
5. **Watch art.** The casket art is 2.3 MB, too heavy for the Watch, so the
   Watch uses the existing bag and quests icons.

## Files

- `Sources/IronroadCore/WorkoutOutcome.swift`: `sealed(dropID:clueCasket:)`
  and its codec.
- `Sources/IronroadCore/WorkoutOutcomeContent.swift`: `reward` in content
  arguments; `EnglishWorkoutOutcomeContentV3`.
- `Sources/IronroadCore/DisplayCopyRegistry.swift`: new `outcomeContentV3`
  context (additive, for the diaries branch overlap).
- `Sources/IronroadPersistence/Database.swift`,
  `Sources/IronroadPersistence/SealedRewardOutcomeMigration.swift`:
  `v55-outcome-sealed-reward`.
- `Sources/IronroadPersistence/SQLiteWorkoutOutcomeFinalizer.swift`: read
  the bundle, freeze the reference, accept `rewardReady`, use V3, read it
  back.
- `Apps/Shared/Orchestration/SealedRewardReveal.swift`: the reveal's state
  and copy.
- `Apps/iOS/PhoneWorkoutOutcomeScreen.swift`, `Apps/iOS/PhoneSealedRewardView.swift`,
  `Apps/iOS/PhoneRootScreen.swift`, `Apps/iOS/PhoneAdventureLogScreen.swift`,
  `Apps/iOS/PhoneAdventureLogViewModel.swift`: the phone beat.
- `Apps/watchOS/WatchWorkoutOutcomeScreen.swift`: the Watch sealed row.
- Tests listed below; `MigrationLedgerTests` and the `contentVersion == 2`
  expectations for newly finalised outcomes move to the new truth.

## Tests (each able to fail for a real bug)

- Core: the sealed reward encodes exactly `state` and `dropID` (plus
  `clueCasket` only when true) and decodes the older form; an outcome with a
  sealed reward encodes no item, quantity, rarity or roll
  (`testSealedOutcomeCannotLeakRewardIdentity`); V3's loot, clue and zero-XP
  wording; V3 matches V2 for every other key; the presenter puts a sealed
  reward on the loot rung below level-ups; `outcomeContentV3` is registered
  and clean.
- Persistence: a scored workout with a drop finalises `sealed(dropID:)` with
  "Loot found"; one without a drop stays `nil`; a level-up keeps the
  level-up headline but still carries the reward; a completing clue scroll
  gives "Clue scroll complete"; the Energy path stays pending until applied;
  opening twice returns the same items and leaves the stored outcome
  byte-identical; a pre-migration outcome keeps `reward: nil` and its V2
  copy; a loot headline creates the push delivery exactly as a summary did.
- Migration: v55 run over real-shaped rows of every kind the presentation
  table holds (V1 and V2 copy, every key, both sources and schema
  versions, Kinetics suffix, a 128-byte non-ASCII title, a second account)
  keeps each column's storage class and bytes; the rebuilt table's SQL is
  v10's apart from the three reward clauses; every v10 constraint still
  refuses what it refused; the SQL uses nothing production's SQLite 3.37
  rejects.
- Orchestration: the reveal state refuses a second open while one is in
  flight, rejects a response for another workout, treats `duplicate` as
  already opened, and its copy passes the speech rule.

## Steps

- [x] Claim, plan, draft PR.
- [x] Core wire and content: failing tests, then implementation.
- [x] Migration, finaliser and reader: failing tests, then implementation.
- [x] Reveal state in the orchestration target: failing tests, then implementation.
- [x] Phone beat and Watch row; regenerate the project if the file list changed.
- [x] Targeted suites, full Swift suite, iOS and Watch compile gates.
- [x] PR ready for review (claim stays active).
